//! Multi-line (wrapping) plain-text input. Adapted from gpui's `examples/input.rs`,
//! with `shape_text`/`WrappedLine` instead of `shape_line` so long blocks wrap.
use std::{ops::Range, rc::Rc};

use gpui::{
    App, AvailableSpace, Bounds, Hitbox, HitboxBehavior, ClipboardItem, Context, CursorStyle, ElementId, ElementInputHandler, Entity,
    EntityInputHandler, EventEmitter, FocusHandle, Focusable, GlobalElementId, Hsla, KeyBinding, LayoutId,
    MouseButton, MouseDownEvent, MouseMoveEvent, MouseUpEvent, PaintQuad, Pixels, Point, SharedString, Size,
    Style, TextAlign, TextRun, UTF16Selection, UnderlineStyle, Window, WrappedLine, actions, div, fill, point,
    prelude::*, px, relative, size,
};
use unicode_segmentation::*;

use crate::{model, theme};

actions!(
    text_input,
    [
        Backspace, Delete, Left, Right, Up, Down, SelectLeft, SelectRight, SelectAll, Home, End,
        ShowCharacterPalette, Paste, Cut, Copy, Enter, Tab, ShiftTab, Escape, WordLeft, WordRight,
        SelectWordLeft, SelectWordRight, SelectUp, SelectDown, DeleteWordLeft,
    ]
);

pub fn bind_keys(cx: &mut App) {
    let c = Some("TextInput");
    cx.bind_keys([
        KeyBinding::new("backspace", Backspace, c),
        KeyBinding::new("alt-backspace", DeleteWordLeft, c),
        KeyBinding::new("delete", Delete, c),
        KeyBinding::new("left", Left, c),
        KeyBinding::new("right", Right, c),
        KeyBinding::new("up", Up, c),
        KeyBinding::new("down", Down, c),
        KeyBinding::new("shift-left", SelectLeft, c),
        KeyBinding::new("shift-right", SelectRight, c),
        KeyBinding::new("shift-up", SelectUp, c),
        KeyBinding::new("shift-down", SelectDown, c),
        KeyBinding::new("alt-left", WordLeft, c),
        KeyBinding::new("alt-right", WordRight, c),
        KeyBinding::new("alt-shift-left", SelectWordLeft, c),
        KeyBinding::new("alt-shift-right", SelectWordRight, c),
        KeyBinding::new("cmd-a", SelectAll, c),
        KeyBinding::new("cmd-v", Paste, c),
        KeyBinding::new("cmd-c", Copy, c),
        KeyBinding::new("cmd-x", Cut, c),
        KeyBinding::new("home", Home, c),
        KeyBinding::new("cmd-left", Home, c),
        KeyBinding::new("end", End, c),
        KeyBinding::new("cmd-right", End, c),
        KeyBinding::new("ctrl-cmd-space", ShowCharacterPalette, c),
        KeyBinding::new("enter", Enter, c),
        KeyBinding::new("tab", Tab, c),
        KeyBinding::new("shift-tab", ShiftTab, c),
        KeyBinding::new("escape", Escape, c),
    ]);
}

/// Keys the editor handles; Up/Down are emitted only on the first/last visual line.
#[derive(Debug, Clone, PartialEq)]
pub enum InputEvent {
    Changed,
    Enter,
    BackspaceAtStart,
    Up,
    Down,
    Tab,
    ShiftTab,
    Escape,
    /// Paste (selection already deleted), split into lines; the editor turns them into blocks.
    Paste(Vec<String>),
    /// ⌘+click on an inline link to this note id.
    Open(String),
}

/// An inline link: its `[[#id]]` token in the content, its title label in the display text, and its
/// "(caption)" in display coordinates (plain text, only painted differently).
#[derive(Debug, PartialEq)]
struct Link {
    content: Range<usize>,
    shown: Range<usize>,
    caption: Option<Range<usize>>,
    id: String,
    found: bool,
}

/// Display text for `content` (each `[[#id]]` shown as its note's title) and where every link went.
fn layout_links(content: &str, titles: &[(String, SharedString)]) -> (String, Vec<Link>) {
    let mut text = String::new();
    let mut out = vec![];
    let mut last = 0;
    for l in model::links(content) {
        text.push_str(&content[last..l.token.start]);
        let title = titles.iter().find(|(i, _)| i == l.id).map(|(_, t)| t.as_ref());
        let start = text.len();
        text.push_str(title.unwrap_or("Nota eliminada"));
        // The caption follows the token, so it shifts by the same amount as the token's end.
        let shift = |ix: usize| ix - l.token.end + text.len();
        let caption = l.caption.map(|c| shift(c.start)..shift(c.end));
        out.push(Link { content: l.token.clone(), shown: start..text.len(), caption, id: l.id.to_string(), found: title.is_some() });
        last = l.token.end;
    }
    text.push_str(&content[last..]);
    (text, out)
}

/// Content offset → display offset (an offset inside a token maps to its label's end).
fn to_display(links: &[Link], ix: usize) -> usize {
    let mut delta = 0isize;
    for l in links {
        if ix <= l.content.start {
            break;
        }
        if ix < l.content.end {
            return l.shown.end;
        }
        delta = l.shown.end as isize - l.content.end as isize;
    }
    (ix as isize + delta) as usize
}

/// Display offset → content offset (inside a label: the nearer edge of its token).
fn from_display(links: &[Link], d: usize) -> usize {
    let mut delta = 0isize;
    for l in links {
        if d <= l.shown.start {
            break;
        }
        if d < l.shown.end {
            return if d - l.shown.start < l.shown.end - d { l.content.start } else { l.content.end };
        }
        delta = l.content.end as isize - l.shown.end as isize;
    }
    (d as isize + delta) as usize
}

/// Move a content offset that fell inside a token to its end (`forward`) or start.
fn snap(links: &[Link], ix: usize, forward: bool) -> usize {
    match links.iter().find(|l| l.content.start < ix && ix < l.content.end) {
        Some(l) if forward => l.content.end,
        Some(l) => l.content.start,
        None => ix,
    }
}

/// Start of the word before `off` (⌥←).
fn word_start(s: &str, off: usize) -> usize {
    s[..off].unicode_word_indices().last().map_or(0, |(i, _)| i)
}

/// End of the word after `off` (⌥→).
fn word_end(s: &str, off: usize) -> usize {
    s[off..].unicode_word_indices().next().map_or(s.len(), |(i, w)| off + i + w.len())
}

pub struct TextInput {
    focus_handle: FocusHandle,
    content: SharedString,
    pub placeholder: SharedString,
    /// Show the placeholder even when unfocused (titles, headings).
    pub always_placeholder: bool,
    /// (id, title) of the notes inline links may point to.
    pub titles: Rc<Vec<(String, SharedString)>>,
    selected_range: Range<usize>,
    selection_reversed: bool,
    marked_range: Option<Range<usize>>,
    last_layout: Option<WrappedLine>,
    last_bounds: Option<Bounds<Pixels>>,
    last_line_height: Pixels,
    is_selecting: bool,
}

impl EventEmitter<InputEvent> for TextInput {}

impl TextInput {
    pub fn new(text: String, cx: &mut Context<Self>) -> Self {
        Self {
            focus_handle: cx.focus_handle(),
            content: text.into(),
            placeholder: SharedString::default(),
            always_placeholder: false,
            titles: Rc::default(),
            selected_range: 0..0,
            selection_reversed: false,
            marked_range: None,
            last_layout: None,
            last_bounds: None,
            last_line_height: px(20.),
            is_selecting: false,
        }
    }

    pub fn text(&self) -> &str {
        &self.content
    }

    /// Replace the content programmatically (no `Changed` event) and place the cursor.
    pub fn set_text(&mut self, text: String, cursor: usize, cx: &mut Context<Self>) {
        self.content = text.into();
        let mut cursor = cursor.min(self.content.len());
        // Undo can hand back a cursor from different text: keep it on a char boundary.
        while !self.content.is_char_boundary(cursor) {
            cursor -= 1;
        }
        self.selected_range = cursor..cursor;
        self.selection_reversed = false;
        self.marked_range = None;
        cx.notify();
    }

    pub fn cursor_offset(&self) -> usize {
        if self.selection_reversed { self.selected_range.start } else { self.selected_range.end }
    }

    pub fn focus_at(&mut self, cursor: usize, window: &mut Window, cx: &mut Context<Self>) {
        window.focus(&self.focus_handle, cx);
        let cursor = cursor.min(self.content.len());
        self.move_to(cursor, window, cx);
    }

    fn left(&mut self, _: &Left, window: &mut Window, cx: &mut Context<Self>) {
        if self.selected_range.is_empty() {
            self.move_to(self.previous_boundary(self.cursor_offset()), window, cx);
        } else {
            self.move_to(self.selected_range.start, window, cx)
        }
    }

    fn right(&mut self, _: &Right, window: &mut Window, cx: &mut Context<Self>) {
        if self.selected_range.is_empty() {
            self.move_to(self.next_boundary(self.selected_range.end), window, cx);
        } else {
            self.move_to(self.selected_range.end, window, cx)
        }
    }

    fn up(&mut self, _: &Up, window: &mut Window, cx: &mut Context<Self>) {
        let lh = self.last_line_height;
        match self.cursor_position() {
            Some(p) if p.y >= lh / 2. => {
                let ix = self.index_for_local(point(p.x, p.y - lh));
                self.move_to(ix, window, cx)
            }
            _ => cx.emit(InputEvent::Up),
        }
    }

    fn down(&mut self, _: &Down, window: &mut Window, cx: &mut Context<Self>) {
        let lh = self.last_line_height;
        let rows = self.last_layout.as_ref().map_or(1, |l| l.wrap_boundaries().len() + 1);
        match self.cursor_position() {
            Some(p) if p.y + lh * 1.5 < lh * rows as f32 => {
                let ix = self.index_for_local(point(p.x, p.y + lh));
                self.move_to(ix, window, cx)
            }
            _ => cx.emit(InputEvent::Down),
        }
    }

    fn word_left(&mut self, _: &WordLeft, window: &mut Window, cx: &mut Context<Self>) {
        self.move_to(self.word_start(self.cursor_offset()), window, cx);
    }

    fn word_right(&mut self, _: &WordRight, window: &mut Window, cx: &mut Context<Self>) {
        self.move_to(self.word_end(self.cursor_offset()), window, cx);
    }

    fn select_word_left(&mut self, _: &SelectWordLeft, window: &mut Window, cx: &mut Context<Self>) {
        self.select_to(self.word_start(self.cursor_offset()), window, cx);
    }

    fn select_word_right(&mut self, _: &SelectWordRight, window: &mut Window, cx: &mut Context<Self>) {
        self.select_to(self.word_end(self.cursor_offset()), window, cx);
    }

    /// Shift+↑: extend one visual line up, or to the start from the first line.
    fn select_up(&mut self, _: &SelectUp, window: &mut Window, cx: &mut Context<Self>) {
        let lh = self.last_line_height;
        let ix = match self.cursor_position() {
            Some(p) if p.y >= lh / 2. => self.index_for_local(point(p.x, p.y - lh)),
            _ => 0,
        };
        self.select_to(ix, window, cx);
    }

    /// Shift+↓: extend one visual line down, or to the end from the last line.
    fn select_down(&mut self, _: &SelectDown, window: &mut Window, cx: &mut Context<Self>) {
        let lh = self.last_line_height;
        let rows = self.last_layout.as_ref().map_or(1, |l| l.wrap_boundaries().len() + 1);
        let ix = match self.cursor_position() {
            Some(p) if p.y + lh * 1.5 < lh * rows as f32 => self.index_for_local(point(p.x, p.y + lh)),
            _ => self.content.len(),
        };
        self.select_to(ix, window, cx);
    }

    fn select_left(&mut self, _: &SelectLeft, window: &mut Window, cx: &mut Context<Self>) {
        self.select_to(self.previous_boundary(self.cursor_offset()), window, cx);
    }

    fn select_right(&mut self, _: &SelectRight, window: &mut Window, cx: &mut Context<Self>) {
        self.select_to(self.next_boundary(self.cursor_offset()), window, cx);
    }

    fn select_all(&mut self, _: &SelectAll, window: &mut Window, cx: &mut Context<Self>) {
        self.move_to(0, window, cx);
        self.select_to(self.content.len(), window, cx)
    }

    fn home(&mut self, _: &Home, window: &mut Window, cx: &mut Context<Self>) {
        self.move_to(0, window, cx);
    }

    fn end(&mut self, _: &End, window: &mut Window, cx: &mut Context<Self>) {
        self.move_to(self.content.len(), window, cx);
    }

    fn backspace(&mut self, _: &Backspace, window: &mut Window, cx: &mut Context<Self>) {
        if self.selected_range.is_empty() {
            if self.cursor_offset() == 0 {
                cx.emit(InputEvent::BackspaceAtStart);
                return;
            }
            self.select_to(self.previous_boundary(self.cursor_offset()), window, cx)
        }
        self.replace_text_in_range(None, "", window, cx)
    }

    /// ⌥⌫: delete back to the start of the word (or the selection).
    fn delete_word_left(&mut self, _: &DeleteWordLeft, window: &mut Window, cx: &mut Context<Self>) {
        if self.selected_range.is_empty() {
            if self.cursor_offset() == 0 {
                cx.emit(InputEvent::BackspaceAtStart);
                return;
            }
            self.select_to(self.word_start(self.cursor_offset()), window, cx)
        }
        self.replace_text_in_range(None, "", window, cx)
    }

    fn delete(&mut self, _: &Delete, window: &mut Window, cx: &mut Context<Self>) {
        if self.selected_range.is_empty() {
            let next = self.next_boundary(self.cursor_offset());
            if self.cursor_offset() == next {
                return;
            }
            self.select_to(next, window, cx)
        }
        self.replace_text_in_range(None, "", window, cx)
    }

    fn on_mouse_down(&mut self, event: &MouseDownEvent, window: &mut Window, cx: &mut Context<Self>) {
        if event.modifiers.platform
            && let Some(id) = self.link_at(event.position)
        {
            return cx.emit(InputEvent::Open(id));
        }
        self.is_selecting = true;
        window.focus(&self.focus_handle, cx);
        if event.modifiers.shift {
            self.select_to(self.index_for_mouse_position(event.position), window, cx);
        } else {
            self.move_to(self.index_for_mouse_position(event.position), window, cx)
        }
    }

    fn on_mouse_up(&mut self, _: &MouseUpEvent, _window: &mut Window, _: &mut Context<Self>) {
        self.is_selecting = false;
    }

    fn on_mouse_move(&mut self, event: &MouseMoveEvent, window: &mut Window, cx: &mut Context<Self>) {
        if self.is_selecting {
            self.select_to(self.index_for_mouse_position(event.position), window, cx);
        } else if event.modifiers.platform {
            cx.notify(); // repaint so the pointing-hand cursor follows ⌘ over links
        }
    }

    fn show_character_palette(&mut self, _: &ShowCharacterPalette, window: &mut Window, _: &mut Context<Self>) {
        window.show_character_palette();
    }

    fn paste(&mut self, _: &Paste, window: &mut Window, cx: &mut Context<Self>) {
        if let Some(text) = cx.read_from_clipboard().and_then(|item| item.text()) {
            // Always via the editor, so even a single pasted markdown line can become a block.
            self.replace_text_in_range(None, "", window, cx);
            cx.emit(InputEvent::Paste(text.lines().map(str::to_string).collect()));
        }
    }

    fn copy(&mut self, _: &Copy, _: &mut Window, cx: &mut Context<Self>) {
        if !self.selected_range.is_empty() {
            cx.write_to_clipboard(ClipboardItem::new_string(self.content[self.selected_range.clone()].to_string()));
        }
    }

    fn cut(&mut self, _: &Cut, window: &mut Window, cx: &mut Context<Self>) {
        if !self.selected_range.is_empty() {
            cx.write_to_clipboard(ClipboardItem::new_string(self.content[self.selected_range.clone()].to_string()));
            self.replace_text_in_range(None, "", window, cx)
        }
    }

    fn move_to(&mut self, offset: usize, window: &Window, cx: &mut Context<Self>) {
        self.selected_range = offset..offset;
        self.selection_reversed = false;
        window.notify_text_selection_changed(&self.focus_handle);
        cx.notify()
    }

    fn cursor_position(&self) -> Option<Point<Pixels>> {
        let d = to_display(&self.shown().1, self.cursor_offset());
        self.last_layout.as_ref()?.position_for_index(d, self.last_line_height)
    }

    /// Display text and links for the current content.
    fn shown(&self) -> (String, Vec<Link>) {
        layout_links(&self.content, &self.titles)
    }

    fn word_start(&self, off: usize) -> usize {
        snap(&self.shown().1, word_start(&self.content, off), false)
    }

    fn word_end(&self, off: usize) -> usize {
        snap(&self.shown().1, word_end(&self.content, off), true)
    }

    /// Target of the link label under window position `position`, if any.
    fn link_at(&self, position: Point<Pixels>) -> Option<String> {
        let (layout, bounds) = (self.last_layout.as_ref()?, self.last_bounds?);
        let (text, links) = self.shown();
        if layout.text != text.as_str() || !bounds.contains(&position) {
            return None;
        }
        let d = layout.index_for_position(position - bounds.origin, self.last_line_height).ok()?;
        links.into_iter().find(|l| l.shown.contains(&d)).map(|l| l.id)
    }

    /// Byte index for a point relative to the text's top-left corner.
    fn index_for_local(&self, local: Point<Pixels>) -> usize {
        let Some(layout) = self.last_layout.as_ref() else { return 0 };
        let (text, links) = self.shown();
        if layout.text != text.as_str() {
            return self.content.len().min(self.cursor_offset());
        }
        if local.y < px(0.) {
            return 0;
        }
        from_display(&links, layout.closest_index_for_position(local, self.last_line_height).unwrap_or_else(|ix| ix))
    }

    fn index_for_mouse_position(&self, position: Point<Pixels>) -> usize {
        let Some(bounds) = self.last_bounds else { return 0 };
        if self.content.is_empty() {
            return 0;
        }
        if position.y > bounds.bottom() {
            return self.content.len();
        }
        self.index_for_local(position - bounds.origin)
    }

    fn select_to(&mut self, offset: usize, window: &Window, cx: &mut Context<Self>) {
        if self.selection_reversed {
            self.selected_range.start = offset
        } else {
            self.selected_range.end = offset
        };
        if self.selected_range.end < self.selected_range.start {
            self.selection_reversed = !self.selection_reversed;
            self.selected_range = self.selected_range.end..self.selected_range.start;
        }
        window.notify_text_selection_changed(&self.focus_handle);
        cx.notify()
    }

    fn offset_from_utf16(&self, offset: usize) -> usize {
        let mut utf8_offset = 0;
        let mut utf16_count = 0;
        for ch in self.content.chars() {
            if utf16_count >= offset {
                break;
            }
            utf16_count += ch.len_utf16();
            utf8_offset += ch.len_utf8();
        }
        utf8_offset
    }

    fn offset_to_utf16(&self, offset: usize) -> usize {
        let mut utf16_offset = 0;
        let mut utf8_count = 0;
        for ch in self.content.chars() {
            if utf8_count >= offset {
                break;
            }
            utf8_count += ch.len_utf8();
            utf16_offset += ch.len_utf16();
        }
        utf16_offset
    }

    fn range_to_utf16(&self, range: &Range<usize>) -> Range<usize> {
        self.offset_to_utf16(range.start)..self.offset_to_utf16(range.end)
    }

    fn range_from_utf16(&self, range_utf16: &Range<usize>) -> Range<usize> {
        self.offset_from_utf16(range_utf16.start)..self.offset_from_utf16(range_utf16.end)
    }

    // Boundaries skip whole link tokens, so arrows jump over them and ⌫/⌦ delete them whole.
    fn previous_boundary(&self, offset: usize) -> usize {
        let ix = self.content.grapheme_indices(true).rev().find_map(|(idx, _)| (idx < offset).then_some(idx)).unwrap_or(0);
        snap(&self.shown().1, ix, false)
    }

    fn next_boundary(&self, offset: usize) -> usize {
        let ix = self
            .content
            .grapheme_indices(true)
            .find_map(|(idx, _)| (idx > offset).then_some(idx))
            .unwrap_or(self.content.len());
        snap(&self.shown().1, ix, true)
    }

    /// Text to draw and its runs (placeholder or content, with the IME underline).
    fn display(&self, window: &Window) -> (SharedString, Vec<TextRun>) {
        let style = window.text_style();
        if self.content.is_empty() {
            let show = self.always_placeholder || self.focus_handle.is_focused(window);
            let text = if show { self.placeholder.clone() } else { SharedString::default() };
            let mut run = style.to_run(text.len());
            run.color = Hsla::from(theme::tertiary()).opacity(0.6);
            run.strikethrough = None;
            return (text, vec![run]);
        }
        let (text, links) = self.shown();
        let base = style.to_run(0);
        let marked = self.marked_range.as_ref().map(|m| to_display(&links, m.start)..to_display(&links, m.end));
        // Cut the text wherever a link label or the IME composition starts or ends.
        let mut cuts = vec![0, text.len()];
        cuts.extend(links.iter().flat_map(|l| [l.shown.start, l.shown.end]));
        cuts.extend(links.iter().filter_map(|l| l.caption.clone()).flat_map(|c| [c.start, c.end]));
        cuts.extend(marked.iter().flat_map(|m| [m.start, m.end]));
        cuts.sort();
        cuts.dedup();
        let runs = cuts
            .windows(2)
            .map(|w| {
                let mut run = TextRun { len: w[1] - w[0], ..base.clone() };
                if let Some(l) = links.iter().find(|l| l.shown.start <= w[0] && w[1] <= l.shown.end) {
                    run.color = if l.found { theme::accent() } else { theme::tertiary() }.into();
                    run.background_color = Some(theme::accent_soft().into());
                    run.strikethrough = None;
                } else if links.iter().any(|l| l.caption.as_ref().is_some_and(|c| c.start <= w[0] && w[1] <= c.end)) {
                    run.color = theme::secondary().into();
                }
                if marked.as_ref().is_some_and(|m| m.start <= w[0] && w[1] <= m.end) {
                    run.underline = Some(UnderlineStyle { color: Some(run.color), thickness: px(1.0), wavy: false });
                }
                run
            })
            .collect();
        (text.into(), runs)
    }
}

impl EntityInputHandler for TextInput {
    fn text_for_range(
        &mut self,
        range_utf16: Range<usize>,
        actual_range: &mut Option<Range<usize>>,
        _window: &mut Window,
        _cx: &mut Context<Self>,
    ) -> Option<String> {
        let range = self.range_from_utf16(&range_utf16);
        actual_range.replace(self.range_to_utf16(&range));
        Some(self.content[range].to_string())
    }

    fn selected_text_range(&mut self, _: bool, _: &mut Window, _: &mut Context<Self>) -> Option<UTF16Selection> {
        Some(UTF16Selection { range: self.range_to_utf16(&self.selected_range), reversed: self.selection_reversed })
    }

    fn set_selected_text_range(&mut self, range_utf16: Range<usize>, window: &mut Window, cx: &mut Context<Self>) {
        self.selected_range = self.range_from_utf16(&range_utf16);
        self.selection_reversed = false;
        window.notify_text_selection_changed(&self.focus_handle);
        cx.notify();
    }

    fn text_length_utf16(&mut self, _: &mut Window, _: &mut Context<Self>) -> Option<usize> {
        Some(self.content.encode_utf16().count())
    }

    fn marked_text_range(&self, _: &mut Window, _: &mut Context<Self>) -> Option<Range<usize>> {
        self.marked_range.as_ref().map(|range| self.range_to_utf16(range))
    }

    fn unmark_text(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        self.marked_range = None;
        window.notify_text_input_changed(&self.focus_handle);
        cx.notify();
    }

    fn replace_text_in_range(
        &mut self,
        range_utf16: Option<Range<usize>>,
        new_text: &str,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        let range = range_utf16
            .as_ref()
            .map(|r| self.range_from_utf16(r))
            .or(self.marked_range.clone())
            .unwrap_or(self.selected_range.clone());
        self.content = (self.content[0..range.start].to_owned() + new_text + &self.content[range.end..]).into();
        self.selected_range = range.start + new_text.len()..range.start + new_text.len();
        self.selection_reversed = false;
        self.marked_range.take();
        window.notify_text_input_changed(&self.focus_handle);
        cx.emit(InputEvent::Changed);
        cx.notify();
    }

    fn replace_and_mark_text_in_range(
        &mut self,
        range_utf16: Option<Range<usize>>,
        new_text: &str,
        new_selected_range_utf16: Option<Range<usize>>,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        let range = range_utf16
            .as_ref()
            .map(|r| self.range_from_utf16(r))
            .or(self.marked_range.clone())
            .unwrap_or(self.selected_range.clone());
        self.content = (self.content[0..range.start].to_owned() + new_text + &self.content[range.end..]).into();
        self.marked_range = (!new_text.is_empty()).then(|| range.start..range.start + new_text.len());
        let insertion_start_utf16 = self.offset_to_utf16(range.start);
        let inserted_length_utf16 = new_text.encode_utf16().count();
        self.selected_range = new_selected_range_utf16
            .map(|selected| {
                self.range_from_utf16(
                    &(insertion_start_utf16 + selected.start.min(inserted_length_utf16)
                        ..insertion_start_utf16 + selected.end.min(inserted_length_utf16)),
                )
            })
            .unwrap_or_else(|| range.start + new_text.len()..range.start + new_text.len());
        self.selection_reversed = false;
        window.notify_text_input_changed(&self.focus_handle);
        cx.emit(InputEvent::Changed);
        cx.notify();
    }

    fn bounds_for_range(
        &mut self,
        range_utf16: Range<usize>,
        bounds: Bounds<Pixels>,
        _: &mut Window,
        _: &mut Context<Self>,
    ) -> Option<Bounds<Pixels>> {
        let layout = self.last_layout.as_ref()?;
        let (text, links) = self.shown();
        if layout.text != text.as_str() {
            return None;
        }
        let range = self.range_from_utf16(&range_utf16);
        let lh = self.last_line_height;
        let start = layout.position_for_index(to_display(&links, range.start), lh)?;
        let end = layout.position_for_index(to_display(&links, range.end), lh).filter(|e| e.y == start.y).unwrap_or(start);
        Some(Bounds::from_corners(bounds.origin + start, bounds.origin + point(end.x, end.y + lh)))
    }

    fn character_index_for_point(
        &mut self,
        point: Point<Pixels>,
        _: &mut Window,
        _: &mut Context<Self>,
    ) -> Option<usize> {
        let local = self.last_bounds?.localize(&point)?;
        Some(self.offset_to_utf16(self.index_for_local(local)))
    }
}

struct TextElement {
    input: Entity<TextInput>,
}

struct PrepaintState {
    line: Option<WrappedLine>,
    cursor: Option<PaintQuad>,
    selection: Vec<PaintQuad>,
    hitbox: Hitbox,
}

impl Element for TextElement {
    type RequestLayoutState = ();
    type PrepaintState = PrepaintState;

    fn id(&self) -> Option<ElementId> {
        None
    }

    fn source_location(&self) -> Option<&'static core::panic::Location<'static>> {
        None
    }

    fn request_layout(
        &mut self,
        _: Option<&GlobalElementId>,
        _: Option<&gpui::InspectorElementId>,
        window: &mut Window,
        cx: &mut App,
    ) -> (LayoutId, Self::RequestLayoutState) {
        let (text, runs) = self.input.read(cx).display(window);
        let font_size = window.text_style().font_size.to_pixels(window.rem_size());
        let line_height = window.line_height();
        let mut style = Style::default();
        style.size.width = relative(1.).into();
        let id = window.request_measured_layout(style, move |known, available, window, _cx| {
            // Min-content is 0 so wrapping text never forces its ancestors wider than the column.
            let width = known.width.or(match available.width {
                AvailableSpace::Definite(w) => Some(w),
                AvailableSpace::MinContent => Some(px(0.)),
                AvailableSpace::MaxContent => None,
            });
            let lines = window.text_system().shape_text(text.clone(), font_size, &runs, width, None).unwrap_or_default();
            let height = lines.iter().map(|l| l.size(line_height).height).sum::<Pixels>().max(line_height);
            let natural = lines.iter().map(|l| l.width()).max().unwrap_or_default();
            Size { width: width.unwrap_or(natural), height }
        });
        (id, ())
    }

    fn prepaint(
        &mut self,
        _: Option<&GlobalElementId>,
        _: Option<&gpui::InspectorElementId>,
        bounds: Bounds<Pixels>,
        _: &mut Self::RequestLayoutState,
        window: &mut Window,
        cx: &mut App,
    ) -> Self::PrepaintState {
        let input = self.input.read(cx);
        let (text, runs) = input.display(window);
        let font_size = window.text_style().font_size.to_pixels(window.rem_size());
        let lh = window.line_height();
        let line = window
            .text_system()
            .shape_text(text, font_size, &runs, Some(bounds.size.width), None)
            .ok()
            .and_then(|lines| lines.into_iter().next())
            .unwrap_or_default();

        let links = input.shown().1;
        let pos = |ix: usize| {
            if input.content.is_empty() {
                return point(px(0.), px(0.));
            }
            line.position_for_index(to_display(&links, ix), lh).unwrap_or_default()
        };
        let sel = input.selected_range.clone();
        let o = bounds.origin;
        let (cursor, selection) = if sel.is_empty() {
            let p = pos(input.cursor_offset());
            (Some(fill(Bounds::new(o + p, size(px(1.5), lh)), theme::accent())), vec![])
        } else {
            let (a, b) = (pos(sel.start), pos(sel.end));
            let w = bounds.size.width;
            let rect = |x0: Pixels, y0: Pixels, x1: Pixels, y1: Pixels| {
                fill(Bounds::from_corners(o + point(x0, y0), o + point(x1, y1)), theme::accent_selection())
            };
            let quads = if a.y == b.y {
                vec![rect(a.x, a.y, b.x, a.y + lh)]
            } else {
                vec![rect(a.x, a.y, w, a.y + lh), rect(px(0.), a.y + lh, w, b.y), rect(px(0.), b.y, b.x, b.y + lh)]
            };
            (None, quads)
        };
        let hitbox = window.insert_hitbox(bounds, HitboxBehavior::Normal);
        PrepaintState { line: Some(line), cursor, selection, hitbox }
    }

    fn paint(
        &mut self,
        _: Option<&GlobalElementId>,
        _: Option<&gpui::InspectorElementId>,
        bounds: Bounds<Pixels>,
        _: &mut Self::RequestLayoutState,
        prepaint: &mut Self::PrepaintState,
        window: &mut Window,
        cx: &mut App,
    ) {
        let input = self.input.read(cx);
        let focus_handle = input.focus_handle.clone();
        if window.modifiers().platform
            && prepaint.hitbox.is_hovered(window)
            && input.link_at(window.mouse_position()).is_some()
        {
            window.set_cursor_style(CursorStyle::PointingHand, &prepaint.hitbox);
        }
        window.handle_input(&focus_handle, ElementInputHandler::new(bounds, self.input.clone()), cx);
        for quad in prepaint.selection.drain(..) {
            window.paint_quad(quad)
        }
        let line = prepaint.line.take().unwrap_or_default();
        let lh = window.line_height();
        let _ = line.paint(bounds.origin, lh, TextAlign::Left, Some(bounds), window, cx);
        if focus_handle.is_focused(window)
            && let Some(cursor) = prepaint.cursor.take()
        {
            window.paint_quad(cursor);
        }
        self.input.update(cx, |input, _| {
            input.last_layout = Some(line);
            input.last_bounds = Some(bounds);
            input.last_line_height = lh;
        });
    }
}

impl Render for TextInput {
    fn render(&mut self, _window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        div()
            .w_full()
            .key_context("TextInput")
            .track_focus(&self.focus_handle(cx))
            .cursor(CursorStyle::IBeam)
            .on_action(cx.listener(Self::backspace))
            .on_action(cx.listener(Self::delete))
            .on_action(cx.listener(Self::delete_word_left))
            .on_action(cx.listener(Self::left))
            .on_action(cx.listener(Self::right))
            .on_action(cx.listener(Self::up))
            .on_action(cx.listener(Self::down))
            .on_action(cx.listener(Self::select_left))
            .on_action(cx.listener(Self::select_right))
            .on_action(cx.listener(Self::select_up))
            .on_action(cx.listener(Self::select_down))
            .on_action(cx.listener(Self::word_left))
            .on_action(cx.listener(Self::word_right))
            .on_action(cx.listener(Self::select_word_left))
            .on_action(cx.listener(Self::select_word_right))
            .on_action(cx.listener(Self::select_all))
            .on_action(cx.listener(Self::home))
            .on_action(cx.listener(Self::end))
            .on_action(cx.listener(Self::show_character_palette))
            .on_action(cx.listener(Self::paste))
            .on_action(cx.listener(Self::cut))
            .on_action(cx.listener(Self::copy))
            .on_action(cx.listener(|_, _: &Enter, _, cx| cx.emit(InputEvent::Enter)))
            .on_action(cx.listener(|_, _: &Tab, _, cx| cx.emit(InputEvent::Tab)))
            .on_action(cx.listener(|_, _: &ShiftTab, _, cx| cx.emit(InputEvent::ShiftTab)))
            .on_action(cx.listener(|_, _: &Escape, _, cx| cx.emit(InputEvent::Escape)))
            .on_mouse_down(MouseButton::Left, cx.listener(Self::on_mouse_down))
            .on_mouse_up(MouseButton::Left, cx.listener(Self::on_mouse_up))
            .on_mouse_up_out(MouseButton::Left, cx.listener(Self::on_mouse_up))
            .on_mouse_move(cx.listener(Self::on_mouse_move))
            .child(TextElement { input: cx.entity() })
    }
}

impl Focusable for TextInput {
    fn focus_handle(&self, _: &App) -> FocusHandle {
        self.focus_handle.clone()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn link_offsets_map_both_ways_and_snap() {
        let titles = vec![("a1".to_string(), SharedString::from("Ñu"))];
        let content = "x [[#a1]](usa) y [[#zz]]";
        let (text, links) = layout_links(content, &titles);
        assert_eq!(text, "x Ñu(usa) y Nota eliminada");
        assert_eq!((links[0].found, links[1].found), (true, false));
        assert_eq!(links[0].caption.clone().map(|c| &text[c]), Some("(usa)"));
        assert_eq!(to_display(&links, 2), 2); // before the token
        assert_eq!(to_display(&links, 9), 2 + "Ñu".len()); // after it
        assert_eq!(to_display(&links, content.len()), text.len());
        assert_eq!(from_display(&links, 3), 2); // inside the label, nearer its start
        assert_eq!(from_display(&links, 4), 9); // nearer its end
        assert_eq!(from_display(&links, text.len()), content.len());
        assert_eq!((snap(&links, 4, false), snap(&links, 4, true), snap(&links, 10, true)), (2, 9, 10));
    }

    #[test]
    fn word_jumps() {
        let s = "hola, señor mundo";
        assert_eq!(word_start(s, s.len()), 13);
        assert_eq!(word_start(s, 13), 6);
        assert_eq!(word_start(s, 8), 6); // mid-word: start of the same word
        assert_eq!(word_start(s, 0), 0);
        assert_eq!(word_end(s, 0), 4);
        assert_eq!(word_end(s, 4), 12); // skips ", "
        assert_eq!(word_end(s, 13), s.len());
        assert_eq!(word_end(s, s.len()), s.len());
    }
}
