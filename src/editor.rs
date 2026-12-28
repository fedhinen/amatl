use std::{collections::HashMap, rc::Rc};

use gpui::{
    AnyElement, App, Context, CursorStyle, Entity, EntityInputHandler, EventEmitter, Focusable, FontWeight, IntoElement,
    MouseButton, Render, SharedString, ScrollHandle, Subscription, Window, actions, anchored, deferred, div, prelude::*,
    px, transparent_black,
};

use crate::model::{EnterResult, Kind, Note, markdown_prefix, now_millis};
use crate::text_input::{InputEvent, TextInput};
use crate::theme;

/// (block id, row, col). The title is block id 0; text blocks use row/col 0; table cells use their row/col.
type Key = (u64, usize, usize);
const TITLE: Key = (0, 0, 0);
const INDENT: f32 = 24.;
/// Table spacing, shared with the drag handle so it centers on the header row.
const TABLE_PY: f32 = 6.;
const CELL_PY: f32 = 5.;
const CELL_LH: f32 = 22.;

/// Slash-menu entries: label, search keywords, glyph.
const ITEMS: [(&str, &str, &str); 13] = [
    ("Texto", "texto text parrafo", "T"),
    ("Título 1", "titulo h1 heading encabezado", "H1"),
    ("Título 2", "titulo h2 heading encabezado", "H2"),
    ("Título 3", "titulo h3 heading encabezado", "H3"),
    ("Título 4", "titulo h4 heading encabezado", "H4"),
    ("Lista con viñetas", "lista vinetas bullet", "•"),
    ("Lista numerada", "lista numerada numbered", "1."),
    ("Tareas", "tareas todo checkbox pendiente", "☑"),
    ("Desplegable", "desplegable toggle", "▸"),
    ("Destacado", "destacado callout", "💡"),
    ("Cita", "cita quote", "❝"),
    ("Divisor", "divisor divider linea separador", "—"),
    ("Tabla", "tabla table", "▦"),
];

fn item_kind(i: usize) -> Kind {
    match i {
        0 => Kind::Text,
        1..=4 => Kind::Heading { level: i as u8 },
        5 => Kind::Bullet,
        6 => Kind::Numbered,
        7 => Kind::Todo { checked: false },
        8 => Kind::Toggle { open: true },
        9 => Kind::Callout,
        10 => Kind::Quote,
        11 => Kind::Divider,
        _ => Kind::new_table(),
    }
}

fn filter_items(query: &str) -> Vec<usize> {
    let q = query.to_lowercase();
    (0..ITEMS.len()).filter(|&i| ITEMS[i].0.to_lowercase().contains(&q) || ITEMS[i].1.contains(&q)).collect()
}

actions!(editor, [Undo, Redo]);

const UNDO_LIMIT: usize = 200;
/// Keystrokes in the same field closer than this are undone together.
const TYPING_GROUP_MS: u64 = 1000;

/// Dragged block: id and the text shown under the pointer.
struct DragBlock(u64, SharedString);

struct DragGhost(SharedString);

impl Render for DragGhost {
    fn render(&mut self, _: &mut Window, _: &mut Context<Self>) -> impl IntoElement {
        div()
            .max_w(px(320.))
            .px(px(10.))
            .py(px(4.))
            .rounded(px(6.))
            .bg(theme::surface())
            .border_1()
            .border_color(theme::border())
            .shadow_md()
            .opacity(0.9)
            .text_size(px(13.))
            .text_color(theme::ink())
            .child(self.0.clone())
    }
}

/// What a menu entry does: turn the block into a kind, or insert an inline link to a note.
#[derive(Clone, Debug, PartialEq)]
enum Pick {
    Block(Kind),
    Link(String),
    /// Create a note with this title and link to it.
    Create(String),
}

pub enum EditorEvent {
    Changed,
    /// Navigate to the note with this id.
    Open(String),
    /// A note made from a link to a name that didn't exist yet; the app stores it.
    Create(Note),
}

/// A name typed by hand as "[[name]]" ending at `cursor`: (start of its "[[", trimmed name).
fn typed_link(text: &str, cursor: usize) -> Option<(usize, &str)> {
    let before = text[..cursor].strip_suffix("]]")?;
    let open = before.rfind("[[")?;
    let name = before[open + 2..].trim();
    (!name.is_empty() && !name.starts_with('#') && !name.contains("]]")).then_some((open, name))
}

/// The "/" block menu, or with `at` (byte offset of the "[[") the note picker for an inline link.
struct Slash {
    id: u64,
    at: Option<usize>,
    selected: usize,
    scroll: ScrollHandle,
}

pub struct NoteEditor {
    pub note: Note,
    inputs: HashMap<Key, (Entity<TextInput>, Subscription)>,
    slash: Option<Slash>,
    /// Snapshots for undo/redo; `saved` is the note as of the last change.
    undo: Vec<Note>,
    redo: Vec<Note>,
    saved: Note,
    /// Field being typed in (set by text edits just before `changed`), and the last one with its time.
    typing: Option<Key>,
    last_typing: Option<(Key, u64)>,
    /// Set by AppView: (id, title) of every other note, and relations pointing here (source id, title, caption).
    pub titles: Rc<Vec<(String, SharedString)>>,
    pub incoming: Vec<(String, SharedString, SharedString)>,
}

impl EventEmitter<EditorEvent> for NoteEditor {}

impl NoteEditor {
    pub fn new(note: Note) -> Self {
        Self {
            saved: note.clone(),
            note,
            inputs: HashMap::new(),
            slash: None,
            undo: vec![],
            redo: vec![],
            typing: None,
            last_typing: None,
            titles: Rc::default(),
            incoming: vec![],
        }
    }

    pub fn focus_title(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        let len = self.note.title.len();
        self.focus(TITLE, len, window, cx);
    }

    fn input(&mut self, key: Key, window: &mut Window, cx: &mut Context<Self>) -> Entity<TextInput> {
        if let Some((input, _)) = self.inputs.get(&key) {
            return input.clone();
        }
        let text = self.text_for(key);
        let input = cx.new(|cx| TextInput::new(text, cx));
        let sub = cx.subscribe_in(&input, window, move |this, input, ev, window, cx| {
            this.on_input(key, input, ev.clone(), window, cx)
        });
        self.inputs.insert(key, (input.clone(), sub));
        input
    }

    /// The model's text for an input key.
    fn text_for(&self, key: Key) -> String {
        text_of(&self.note, key)
    }

    fn focus(&mut self, key: Key, cursor: usize, window: &mut Window, cx: &mut Context<Self>) {
        let input = self.input(key, window, cx);
        input.update(cx, |i, cx| i.focus_at(cursor, window, cx));
    }

    /// Push the model's text for `key` into its input (after a structural edit).
    fn sync(&mut self, key: Key, cursor: usize, window: &mut Window, cx: &mut Context<Self>) {
        let Some(i) = self.note.index_of(key.0) else { return };
        let text = self.note.blocks[i].text.clone();
        let input = self.input(key, window, cx);
        input.update(cx, |input, cx| input.set_text(text, cursor, cx));
    }

    /// Drop inputs whose block or table cell no longer exists.
    fn prune(&mut self) {
        let note = &self.note;
        self.inputs.retain(|&(id, r, c), _| {
            id == 0
                || note.index_of(id).is_some_and(|i| match &note.blocks[i].kind {
                    Kind::Table { rows } => rows.get(r).is_some_and(|row| c < row.len()),
                    _ => true,
                })
        });
    }

    fn changed(&mut self, cx: &mut Context<Self>) {
        let typing = self.typing.take();
        if self.note == self.saved {
            return cx.notify();
        }
        let now = now_millis();
        let same_burst = typing.is_some()
            && self.last_typing.is_some_and(|(k, t)| Some(k) == typing && now.saturating_sub(t) < TYPING_GROUP_MS);
        if !same_burst {
            self.undo.push(self.saved.clone());
            if self.undo.len() > UNDO_LIMIT {
                self.undo.remove(0);
            }
        }
        self.last_typing = typing.map(|k| (k, now));
        self.redo.clear();
        self.note.updated_at = now;
        self.saved = self.note.clone();
        cx.emit(EditorEvent::Changed);
        cx.notify();
    }

    fn undo(&mut self, _: &Undo, window: &mut Window, cx: &mut Context<Self>) {
        self.step(true, window, cx);
    }

    fn redo(&mut self, _: &Redo, window: &mut Window, cx: &mut Context<Self>) {
        self.step(false, window, cx);
    }

    /// Swap the note with the top of the undo (or redo) stack, push every input's text back and
    /// put the cursor where the text changed.
    fn step(&mut self, back: bool, window: &mut Window, cx: &mut Context<Self>) {
        let (from, to) = if back { (&mut self.undo, &mut self.redo) } else { (&mut self.redo, &mut self.undo) };
        let Some(prev) = from.pop() else { return };
        let caret = undo_caret(&self.note, &prev);
        to.push(std::mem::replace(&mut self.note, prev));
        self.note.updated_at = now_millis();
        self.saved = self.note.clone();
        self.last_typing = None;
        self.slash = None;
        self.prune();
        for (&key, (input, _)) in &self.inputs {
            let text = self.text_for(key);
            input.update(cx, |i, cx| {
                if i.text() != text {
                    let cursor = i.cursor_offset();
                    i.set_text(text, cursor, cx);
                }
            });
        }
        if let Some((key, cursor)) = caret {
            self.focus(key, cursor, window, cx);
        }
        cx.emit(EditorEvent::Changed);
        cx.notify();
    }

    fn move_block(&mut self, id: u64, before: Option<u64>, cx: &mut Context<Self>) {
        self.note.move_block(id, before);
        self.changed(cx);
    }

    /// Focus block `idx`: cursor at start, or at end when coming from below.
    fn focus_block(&mut self, idx: usize, from_below: bool, window: &mut Window, cx: &mut Context<Self>) {
        let b = &self.note.blocks[idx];
        let id = b.id;
        match &b.kind {
            Kind::Table { rows } => {
                let r = if from_below { rows.len() - 1 } else { 0 };
                self.focus((id, r, 0), 0, window, cx)
            }
            _ => {
                let cursor = if from_below { b.text.len() } else { 0 };
                self.focus((id, 0, 0), cursor, window, cx)
            }
        }
    }

    /// Next/previous visible block that can take focus (dividers can't).
    fn neighbor(&self, idx: usize, forward: bool) -> Option<usize> {
        let visible = self.note.visible();
        let pos = visible.iter().position(|&i| i == idx)?;
        let mut candidates: Box<dyn Iterator<Item = &usize>> =
            if forward { Box::new(visible[pos + 1..].iter()) } else { Box::new(visible[..pos].iter().rev()) };
        candidates.find(|&&i| self.note.blocks[i].kind != Kind::Divider).copied()
    }

    fn move_focus(&mut self, idx: usize, forward: bool, window: &mut Window, cx: &mut Context<Self>) {
        match self.neighbor(idx, forward) {
            Some(n) => self.focus_block(n, !forward, window, cx),
            None if !forward => self.focus_title(window, cx),
            None => {}
        }
    }

    fn on_input(&mut self, key: Key, input: &Entity<TextInput>, ev: InputEvent, window: &mut Window, cx: &mut Context<Self>) {
        if let InputEvent::Open(id) = ev {
            return cx.emit(EditorEvent::Open(id));
        }
        if key == TITLE {
            match ev {
                InputEvent::Changed => {
                    self.note.title = input.read(cx).text().to_string();
                    self.typing = Some(key);
                    self.changed(cx);
                }
                InputEvent::Paste(lines) => paste_flat(input, &lines, window, cx),
                InputEvent::Enter | InputEvent::Down => {
                    if let Some(&first) = self.note.visible().first() {
                        self.focus_block(first, false, window, cx);
                    } else {
                        self.append_text_block(window, cx);
                    }
                }
                _ => {}
            }
            return;
        }
        let Some(idx) = self.note.index_of(key.0) else { return };
        if let Kind::Table { .. } = self.note.blocks[idx].kind {
            return self.on_cell(idx, key, input, ev, window, cx);
        }
        if self.slash.as_ref().is_some_and(|s| s.id == key.0) && self.on_slash_key(idx, ev.clone(), window, cx) {
            return;
        }
        match ev {
            InputEvent::Changed => {
                let text = input.read(cx).text().to_string();
                let cursor = input.read(cx).cursor_offset();
                // "[[name]]" closed by hand: link to the note with that title, creating it if needed.
                if let Some((open, name)) = typed_link(&text, cursor) {
                    let lower = name.to_lowercase();
                    let found = self.titles.iter().find(|(_, t)| t.to_lowercase() == lower).map(|(i, _)| i.clone());
                    let target = found.unwrap_or_else(|| self.create_note(name, cx));
                    self.note.blocks[idx].text = text.clone();
                    return self.insert_link(idx, open..cursor, &target, window, cx);
                }
                let open = |s: &Slash| match s.at {
                    None => text.starts_with('/'),
                    Some(at) => cursor >= at + 2 && text.get(at..cursor).is_some_and(|q| q.starts_with("[[")),
                };
                let at_typed = text[..cursor].ends_with("[[");
                if let Some(slash) = self.slash.as_mut().filter(|s| s.id == key.0 && open(s)) {
                    slash.selected = 0;
                    slash.scroll.scroll_to_item(0);
                } else if text == "/" {
                    self.slash = Some(Slash { id: key.0, at: None, selected: 0, scroll: ScrollHandle::new() });
                } else if at_typed {
                    self.slash = Some(Slash { id: key.0, at: Some(cursor - 2), selected: 0, scroll: ScrollHandle::new() });
                } else {
                    self.slash = None;
                }
                if self.note.blocks[idx].kind == Kind::Text
                    && let Some((kind, len)) = markdown_prefix(&text)
                    && input.read(cx).cursor_offset() == len
                    && (kind != Kind::Divider || text.len() == len)
                {
                    self.note.blocks[idx].text = text;
                    return self.apply_kind(idx, kind, len, window, cx);
                }
                self.note.blocks[idx].text = text;
                self.typing = Some(key);
                self.changed(cx);
            }
            InputEvent::Paste(lines) => {
                let offset = input.read(cx).cursor_offset();
                let (last, cursor) = self.note.paste_lines(idx, offset, &lines);
                let len = self.note.blocks[idx].text.len();
                self.sync(key, len, window, cx);
                let last_id = self.note.blocks[last].id;
                self.focus((last_id, 0, 0), cursor, window, cx);
                self.changed(cx);
            }
            InputEvent::Enter => {
                let offset = input.read(cx).cursor_offset();
                let result = self.note.enter(idx, offset);
                let cur = self.note.blocks.iter().position(|b| b.id == key.0).unwrap_or(idx);
                let len = self.note.blocks[cur].text.len();
                self.sync(key, len, window, cx);
                if let EnterResult::Focus(target) = result {
                    self.focus_block(target, false, window, cx);
                }
                self.changed(cx);
            }
            InputEvent::BackspaceAtStart => {
                if let Some((target, cursor)) = self.note.backspace_at_start(idx) {
                    let target_id = self.note.blocks[target].id;
                    self.prune();
                    self.sync((target_id, 0, 0), cursor, window, cx);
                    self.focus((target_id, 0, 0), cursor, window, cx);
                }
                self.changed(cx);
            }
            InputEvent::Up => self.move_focus(idx, false, window, cx),
            InputEvent::Down => self.move_focus(idx, true, window, cx),
            InputEvent::Tab | InputEvent::ShiftTab => {
                self.note.indent(idx, ev == InputEvent::Tab);
                self.changed(cx);
            }
            InputEvent::Escape | InputEvent::Open(_) => {}
        }
    }

    /// Keys while the slash menu is open. Returns true when the key was consumed.
    fn on_slash_key(&mut self, idx: usize, ev: InputEvent, window: &mut Window, cx: &mut Context<Self>) -> bool {
        let items = self.menu(idx, cx);
        let Some(slash) = self.slash.as_mut() else { return false };
        match ev {
            InputEvent::Up | InputEvent::Down if !items.is_empty() => {
                let step = if ev == InputEvent::Up { items.len() - 1 } else { 1 };
                slash.selected = (slash.selected + step) % items.len();
                // Child 0 is the "Bloques" header.
                slash.scroll.scroll_to_item(slash.selected + 1);
            }
            InputEvent::Escape => self.slash = None,
            InputEvent::Enter if !items.is_empty() => {
                let pick = items[slash.selected.min(items.len() - 1)].2.clone();
                self.pick(idx, pick, window, cx);
                return true;
            }
            InputEvent::Changed => return false,
            _ => {
                self.slash = None;
                return false;
            }
        }
        cx.notify();
        true
    }

    /// Entries of the open menu over block `idx`, filtered by what was typed after "/" or "@".
    fn menu(&self, idx: usize, cx: &App) -> Vec<(SharedString, SharedString, Pick)> {
        let text = &self.note.blocks[idx].text;
        let Some(slash) = &self.slash else { return vec![] };
        let query = match slash.at {
            None => text.get(1..),
            Some(at) => {
                let cursor = self.inputs.get(&(slash.id, 0, 0)).map_or(text.len(), |(i, _)| i.read(cx).cursor_offset());
                text.get(at + 2..cursor)
            }
        };
        self.menu_items(slash.at.is_some(), query.unwrap_or(""))
    }

    /// Menu entries (label, icon, pick): block kinds for "/"; for "[[" other notes by title, plus
    /// "Crear «query»" when no title is exactly the query.
    fn menu_items(&self, mention: bool, query: &str) -> Vec<(SharedString, SharedString, Pick)> {
        if !mention {
            return filter_items(query).into_iter().map(|i| (ITEMS[i].0.into(), ITEMS[i].2.into(), Pick::Block(item_kind(i)))).collect();
        }
        let q = query.trim().to_lowercase();
        let mut items: Vec<_> = self
            .titles
            .iter()
            .filter(|(id, t)| *id != self.note.id && t.to_lowercase().contains(&q))
            .map(|(id, t)| (t.clone(), "→".into(), Pick::Link(id.clone())))
            .collect();
        if !q.is_empty() && !self.titles.iter().any(|(_, t)| t.to_lowercase() == q) {
            let name = query.trim().to_string();
            items.push((format!("Crear «{name}»").into(), "+".into(), Pick::Create(name)));
        }
        items
    }

    /// Apply a menu entry to block `idx`: change its kind, or replace "[[query" with a link token.
    fn pick(&mut self, idx: usize, pick: Pick, window: &mut Window, cx: &mut Context<Self>) {
        let target = match pick {
            Pick::Block(kind) => {
                let len = self.note.blocks[idx].text.len();
                return self.apply_kind(idx, kind, len, window, cx);
            }
            Pick::Link(target) => target,
            Pick::Create(name) => self.create_note(&name, cx),
        };
        let Some(at) = self.slash.as_ref().and_then(|s| s.at) else { return };
        let text = &self.note.blocks[idx].text;
        let cursor = self.inputs.get(&(self.note.blocks[idx].id, 0, 0)).map_or(text.len(), |(i, _)| i.read(cx).cursor_offset());
        let end = if cursor >= at + 2 && text.get(at..cursor).is_some() { cursor } else { (at + 2).min(text.len()) };
        self.insert_link(idx, at..end, &target, window, cx);
    }

    /// Replace `range` of block `idx` with a link token to `target` and put the cursor after it.
    fn insert_link(&mut self, idx: usize, range: std::ops::Range<usize>, target: &str, window: &mut Window, cx: &mut Context<Self>) {
        self.slash = None;
        let key = (self.note.blocks[idx].id, 0, 0);
        // No trailing space: typing "(" right away starts the caption.
        let link = format!("[[#{target}]]");
        self.note.blocks[idx].text.replace_range(range.clone(), &link);
        let cursor = range.start + link.len();
        self.sync(key, cursor, window, cx);
        self.focus(key, cursor, window, cx);
        self.typing = None;
        self.changed(cx);
    }

    /// Make a new note titled `name` (the app stores it via `EditorEvent::Create`) and return its id.
    fn create_note(&mut self, name: &str, cx: &mut Context<Self>) -> String {
        let mut note = Note::new();
        // Ids come from the clock: bump past any note made in the same millisecond.
        while note.id == self.note.id || self.titles.iter().any(|(i, _)| *i == note.id) {
            note.id = format!("{:x}", u64::from_str_radix(&note.id, 16).unwrap_or(0) + 1);
        }
        note.title = name.to_string();
        // Known right away, so the new link's label resolves before the app refreshes the titles.
        Rc::make_mut(&mut self.titles).push((note.id.clone(), name.to_string().into()));
        let id = note.id.clone();
        cx.emit(EditorEvent::Create(note));
        id
    }

    /// Convert block `idx` into `kind`, dropping its first `strip` bytes ("/query" or a markdown prefix).
    fn apply_kind(&mut self, idx: usize, kind: Kind, strip: usize, window: &mut Window, cx: &mut Context<Self>) {
        self.slash = None;
        let id = self.note.blocks[idx].id;
        let block = &mut self.note.blocks[idx];
        block.text.drain(..strip);
        block.kind = kind;
        self.prune();
        // The block's text input (if any) is reused for table cell (0,0): clear it too.
        self.sync((id, 0, 0), 0, window, cx);
        match self.note.blocks[idx].kind {
            Kind::Divider | Kind::Table { .. } => {
                let after = self.note.subtree_end(idx);
                if self.note.blocks.get(after).is_none_or(|b| !b.kind.has_text() || !b.text.is_empty()) {
                    let indent = self.note.blocks[idx].indent;
                    let new = self.note.block(Kind::Text, String::new(), indent);
                    self.note.blocks.insert(after, new);
                }
                let target = if matches!(self.note.blocks[idx].kind, Kind::Divider) { after } else { idx };
                self.focus_block(target, false, window, cx);
            }
            _ => self.focus((id, 0, 0), 0, window, cx),
        }
        self.changed(cx);
    }

    fn on_cell(&mut self, idx: usize, key: Key, input: &Entity<TextInput>, ev: InputEvent, window: &mut Window, cx: &mut Context<Self>) {
        let (id, r, c) = key;
        let Kind::Table { rows } = &mut self.note.blocks[idx].kind else { return };
        let (nrows, ncols) = (rows.len(), rows[0].len());
        match ev {
            InputEvent::Changed => {
                rows[r][c] = input.read(cx).text().to_string();
                self.typing = Some(key);
                self.changed(cx);
            }
            InputEvent::Paste(lines) => paste_flat(input, &lines, window, cx),
            InputEvent::Tab => {
                if c + 1 < ncols {
                    self.focus((id, r, c + 1), 0, window, cx);
                } else {
                    if r + 1 == nrows {
                        rows.push(vec![String::new(); ncols]);
                        self.changed(cx);
                    }
                    self.focus((id, r + 1, 0), 0, window, cx);
                }
            }
            InputEvent::ShiftTab => match (r, c) {
                (_, c) if c > 0 => self.focus((id, r, c - 1), 0, window, cx),
                (r, _) if r > 0 => self.focus((id, r - 1, ncols - 1), 0, window, cx),
                _ => {}
            },
            InputEvent::Enter | InputEvent::Down => {
                if r + 1 < nrows {
                    self.focus((id, r + 1, c), 0, window, cx)
                } else {
                    self.move_focus(idx, true, window, cx)
                }
            }
            InputEvent::Up => {
                if r > 0 {
                    self.focus((id, r - 1, c), 0, window, cx)
                } else {
                    self.move_focus(idx, false, window, cx)
                }
            }
            InputEvent::BackspaceAtStart | InputEvent::Escape | InputEvent::Open(_) => {}
        }
    }

    fn table_edit(&mut self, id: u64, edit: impl FnOnce(&mut Vec<Vec<String>>), cx: &mut Context<Self>) {
        let Some(idx) = self.note.index_of(id) else { return };
        if let Kind::Table { rows } = &mut self.note.blocks[idx].kind {
            edit(rows);
        }
        self.prune();
        self.changed(cx);
    }

    fn delete_block(&mut self, id: u64, cx: &mut Context<Self>) {
        if let Some(idx) = self.note.index_of(id) {
            self.note.blocks.remove(idx);
            self.prune();
            self.changed(cx);
        }
    }

    /// Click below the last block: focus a trailing empty paragraph, creating it if needed.
    fn append_text_block(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        let last = self.note.blocks.last();
        if last.is_none_or(|b| b.kind != Kind::Text || !b.text.is_empty() || b.indent > 0) {
            let new = self.note.block(Kind::Text, String::new(), 0);
            self.note.blocks.push(new);
            self.changed(cx);
        }
        let last = self.note.blocks.len() - 1;
        self.focus_block(last, false, window, cx);
    }

    /// A block with its hover drag handle; dropping a block on it moves that block above it.
    fn render_block(&mut self, idx: usize, window: &mut Window, cx: &mut Context<Self>) -> AnyElement {
        let block = &self.note.blocks[idx];
        // Flush with the block's left edge so the pointer never crosses a gap that hides it.
        let (id, left) = (block.id, block.indent as f32 * INDENT - 20.);
        let label: SharedString = match &block.kind {
            Kind::Table { .. } => "Tabla".into(),
            Kind::Divider => "Divisor".into(),
            _ if block.text.is_empty() => "Bloque vacío".into(),
            _ => block.text.chars().take(60).collect::<String>().into(),
        };
        let group = SharedString::from(format!("block-{id}"));
        let (body, top, line_h) = self.render_block_body(idx, window, cx);
        let handle = div()
            .id(("drag", id))
            .absolute()
            .left(px(left))
            .top(px(top))
            .w(px(20.))
            .h(px(line_h))
            .rounded(px(5.))
            .flex()
            .items_center()
            .justify_center()
            .cursor(CursorStyle::OpenHand)
            .text_size(px(12.))
            .text_color(theme::tertiary())
            .opacity(0.)
            .group_hover(group.clone(), |s| s.opacity(1.))
            // The handle sits outside the group at indent 0, so it must keep itself visible.
            .hover(|s| s.bg(theme::hover()).opacity(1.))
            .child("⋮⋮")
            .on_drag(DragBlock(id, label), |d, _, _, cx| cx.new(|_| DragGhost(d.1.clone())));
        div()
            .group(group)
            .relative()
            .w_full()
            // Transparent 2px top border (offset by the margin) that lights up as the drop marker.
            .mt(px(-2.))
            .border_t_2()
            .border_color(transparent_black())
            .drag_over::<DragBlock>(|s, _, _, _| s.border_color(theme::accent()))
            .on_drop(cx.listener(move |this, d: &DragBlock, _, cx| this.move_block(d.0, Some(id), cx)))
            .child(body)
            .child(handle)
            .into_any_element()
    }

    /// The block's body, plus the top offset and height of its first line (where the drag handle goes).
    fn render_block_body(&mut self, idx: usize, window: &mut Window, cx: &mut Context<Self>) -> (AnyElement, f32, f32) {
        let block = self.note.blocks[idx].clone();
        let id = block.id;
        let row = div().w_full().flex().items_start().pl(px(block.indent as f32 * INDENT));

        if let Kind::Table { rows } = &block.kind {
            let el = row.child(self.render_table(id, rows, window, cx)).into_any_element();
            // +1 for the grid's top border.
            return (el, TABLE_PY + 1., CELL_PY * 2. + CELL_LH);
        }
        if block.kind == Kind::Divider {
            let py = 10.;
            let el = row.py(px(py)).child(div().w_full().h(px(1.)).bg(theme::hairline())).into_any_element();
            return (el, 0., py * 2. + 1.);
        }

        let input = self.input((id, 0, 0), window, cx);
        let (size, lh, weight, pad_top, placeholder, always) = match block.kind {
            Kind::Heading { level } => {
                let (s, l, p) = [(18., 26., 14.), (16., 24., 12.), (15., 22., 8.), (14., 22., 6.)][(level as usize - 1).min(3)];
                (s, l, FontWeight::SEMIBOLD, p, format!("Título {level}"), true)
            }
            Kind::Bullet | Kind::Numbered => (14., 24., FontWeight::NORMAL, 1., "Lista".into(), false),
            Kind::Todo { .. } => (14., 24., FontWeight::NORMAL, 1., "Tarea".into(), true),
            Kind::Toggle { .. } => (14., 24., FontWeight::NORMAL, 1., "Desplegable".into(), true),
            Kind::Quote => (14., 24., FontWeight::NORMAL, 1., "Cita".into(), false),
            _ => (14., 24., FontWeight::NORMAL, 1., "Escribe '/' para ver los bloques".into(), false),
        };
        input.update(cx, |i, _| {
            i.placeholder = SharedString::from(placeholder);
            i.always_placeholder = always;
            i.titles = self.titles.clone();
        });
        let checked = block.kind == Kind::Todo { checked: true };
        let mut text = div().flex_1().min_w_0().text_size(px(size)).line_height(px(lh)).font_weight(weight);
        text = if checked { text.text_color(theme::tertiary()).line_through() } else { text.text_color(theme::ink()) };
        let text = text.child(input.clone());

        // Marker column, vertically centered on the first line.
        let marker = |content: AnyElement| div().w(px(INDENT)).h(px(lh)).flex_none().flex().items_center().justify_center().child(content);
        let glyph = |s: String| div().text_size(px(14.)).text_color(theme::secondary()).child(s).into_any_element();

        // Callout and quote boxes push the first line down by their margin (+ padding).
        let (callout_my, callout_py, quote_my) = (4., 10., 2.);
        let inset = match block.kind {
            Kind::Callout => callout_my + callout_py,
            Kind::Quote => quote_my,
            _ => 0.,
        };
        let body = match &block.kind {
            Kind::Bullet => row.child(marker(glyph(["•", "◦", "▪"][block.indent as usize % 3].into()))).child(text),
            Kind::Numbered => row.child(marker(glyph(format!("{}.", self.note.number_for(idx))))).child(text),
            Kind::Todo { checked } => {
                let checked = *checked;
                let bx = div()
                    .id(("todo", id))
                    .size(px(15.))
                    .rounded(px(4.))
                    .border_1()
                    .cursor_pointer()
                    .flex()
                    .items_center()
                    .justify_center()
                    .text_size(px(11.))
                    .text_color(theme::white())
                    .map(|d| if checked { d.bg(theme::accent()).border_color(theme::accent()).child("✓") } else { d.bg(theme::surface()).border_color(theme::border()) })
                    .on_click(cx.listener(move |this, _, _, cx| {
                        if let Some(i) = this.note.index_of(id) {
                            this.note.blocks[i].kind = Kind::Todo { checked: !checked };
                            this.changed(cx);
                        }
                    }));
                row.child(marker(bx.into_any_element())).child(text)
            }
            Kind::Toggle { open } => {
                let open = *open;
                let chevron = div()
                    .id(("toggle", id))
                    .size(px(20.))
                    .rounded(px(5.))
                    .flex()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .hover(|s| s.bg(theme::hover()))
                    .text_size(px(12.))
                    .text_color(theme::secondary())
                    .child(if open { "▾" } else { "▸" })
                    .on_click(cx.listener(move |this, _, _, cx| {
                        if let Some(i) = this.note.index_of(id) {
                            this.note.blocks[i].kind = Kind::Toggle { open: !open };
                            this.changed(cx);
                        }
                    }));
                row.child(marker(chevron.into_any_element())).child(text)
            }
            Kind::Callout => row.child(
                div()
                    .w_full()
                    .flex()
                    .items_start()
                    .gap(px(8.))
                    .my(px(callout_my))
                    .px(px(12.))
                    .py(px(callout_py))
                    .rounded(px(9.))
                    .bg(theme::tile_neutral())
                    .child(div().h(px(lh)).flex().items_center().text_size(px(16.)).child("💡"))
                    .child(text),
            ),
            Kind::Quote => row.child(div().w_full().my(px(quote_my)).pl(px(12.)).border_l(px(3.)).border_color(theme::ink()).child(text)),
            _ => row.child(text),
        };

        let mut el = div().w_full().pt(px(pad_top)).child(body);
        if self.slash.as_ref().is_some_and(|s| s.id == id) && input.read(cx).focus_handle(cx).is_focused(window) {
            el = el.child(self.render_slash_menu(idx, block.indent, cx));
        }
        (el.into_any_element(), pad_top + inset, lh)
    }

    fn render_slash_menu(&self, idx: usize, indent: u8, cx: &mut Context<Self>) -> impl IntoElement {
        let mention = self.slash.as_ref().is_some_and(|s| s.at.is_some());
        let items = self.menu(idx, cx);
        let selected = self.slash.as_ref().map_or(0, |s| s.selected.min(items.len().saturating_sub(1)));
        let menu = div()
            .id("slash-menu")
            .occlude()
            .ml(px(indent as f32 * INDENT))
            .mt(px(4.))
            .w(px(260.))
            .max_h(px(320.))
            .overflow_y_scroll()
            .when_some(self.slash.as_ref(), |d, s| d.track_scroll(&s.scroll))
            .p(px(5.))
            .bg(theme::surface())
            .border_1()
            .border_color(theme::border())
            .rounded(px(10.))
            .shadow_lg()
            .text_size(px(13.))
            .text_color(theme::ink())
            .child(div().px(px(8.)).py(px(4.)).text_size(px(11.)).font_weight(FontWeight::SEMIBOLD).text_color(theme::tertiary()).child(if mention { "Notas" } else { "Bloques" }))
            .when(items.is_empty(), |d| d.child(div().px(px(8.)).py(px(6.)).text_color(theme::secondary()).child("Sin resultados")))
            .children(items.into_iter().enumerate().map(|(pos, (label, icon, pick))| {
                div()
                    .id(("slash-item", pos))
                    .h(px(32.))
                    .px(px(6.))
                    .flex()
                    .items_center()
                    .gap(px(8.))
                    .rounded(px(6.))
                    .cursor_pointer()
                    .when(pos == selected, |d| d.bg(theme::hover()))
                    .hover(|s| s.bg(theme::hover()))
                    .child(
                        div()
                            .size(px(22.))
                            .flex()
                            .items_center()
                            .justify_center()
                            .rounded(px(5.))
                            .border_1()
                            .border_color(theme::hairline())
                            .bg(theme::surface())
                            .text_size(px(11.))
                            .text_color(theme::secondary())
                            .child(icon),
                    )
                    .child(label)
                    .on_mouse_down(MouseButton::Left, cx.listener(move |this, _, window, cx| {
                        if let Some(slash) = &this.slash
                            && let Some(i) = this.note.index_of(slash.id)
                        {
                            this.pick(i, pick.clone(), window, cx);
                        }
                    }))
            }));
        deferred(anchored().snap_to_window().child(menu)).with_priority(1)
    }

    fn render_table(&mut self, id: u64, rows: &[Vec<String>], window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let group = SharedString::from(format!("table-{id}"));
        let ncols = rows[0].len();
        let grid = div()
            .border_1()
            .border_color(theme::hairline())
            .rounded(px(6.))
            .overflow_hidden()
            .children(rows.iter().enumerate().map(|(r, row)| {
                div()
                    .flex()
                    .when(r > 0, |d| d.border_t_1().border_color(theme::hairline()))
                    .when(r == 0, |d| d.bg(rgb_header()).font_weight(FontWeight::MEDIUM))
                    .children((0..row.len()).map(|c| {
                        let input = self.input((id, r, c), window, cx);
                        div()
                            .w(px(160.))
                            .flex_none()
                            .px(px(8.))
                            .py(px(CELL_PY))
                            .when(c > 0, |d| d.border_l_1().border_color(theme::hairline()))
                            .text_size(px(14.))
                            .line_height(px(CELL_LH))
                            .text_color(theme::ink())
                            .child(input)
                    }))
                    .into_any_element()
            }));
        let btn = |label: &'static str, danger: bool| {
            div()
                .id(SharedString::from(format!("{label}-{id}")))
                .h(px(24.))
                .px(px(8.))
                .flex()
                .items_center()
                .rounded(px(6.))
                .cursor_pointer()
                .text_size(px(12.))
                .text_color(if danger { theme::danger() } else { theme::secondary() })
                .hover(move |s| s.bg(if danger { theme::danger_soft() } else { theme::hover() }))
                .child(label)
        };
        div()
            .group(group.clone())
            .flex_1()
            .min_w_0()
            .py(px(TABLE_PY))
            .flex()
            .flex_col()
            .gap(px(4.))
            .child(
                div()
                    .id(("table-scroll", id))
                    .flex()
                    .overflow_x_scroll()
                    .restrict_scroll_to_axis()
                    .child(grid.flex_none()),
            )
            .child(
                div()
                    .flex()
                    .gap(px(2.))
                    .opacity(0.)
                    .group_hover(group, |s| s.opacity(1.))
                    .child(btn("+ Fila", false).on_click(cx.listener(move |this, _, _, cx| {
                        this.table_edit(id, |rows| rows.push(vec![String::new(); ncols]), cx)
                    })))
                    .child(btn("+ Columna", false).on_click(cx.listener(move |this, _, _, cx| {
                        this.table_edit(id, |rows| rows.iter_mut().for_each(|r| r.push(String::new())), cx)
                    })))
                    .when(rows.len() > 1, |d| {
                        d.child(btn("− Fila", false).on_click(cx.listener(move |this, _, _, cx| {
                            this.table_edit(id, |rows| { rows.pop(); }, cx)
                        })))
                    })
                    .when(ncols > 1, |d| {
                        d.child(btn("− Columna", false).on_click(cx.listener(move |this, _, _, cx| {
                            this.table_edit(id, |rows| rows.iter_mut().for_each(|r| { r.pop(); }), cx)
                        })))
                    })
                    .child(btn("Eliminar tabla", true).on_click(cx.listener(move |this, _, _, cx| this.delete_block(id, cx)))),
            )
    }
}

impl NoteEditor {
    /// "Relaciones entrantes": relations other notes point at this one, each opening its source.
    fn render_incoming(&self, cx: &mut Context<Self>) -> impl IntoElement {
        div()
            .mt(px(24.))
            .pt(px(12.))
            .border_t_1()
            .border_color(theme::hairline())
            .flex()
            .flex_col()
            .gap(px(2.))
            .child(div().pb(px(4.)).text_size(px(11.)).font_weight(FontWeight::SEMIBOLD).text_color(theme::tertiary()).child("Relaciones entrantes"))
            .children(self.incoming.iter().enumerate().map(|(n, (src, title, caption))| {
                let src = src.clone();
                div()
                    .id(("incoming", n))
                    .px(px(6.))
                    .py(px(3.))
                    .flex()
                    .gap(px(6.))
                    .rounded(px(6.))
                    .cursor_pointer()
                    .hover(|s| s.bg(theme::hover()))
                    .text_size(px(13.))
                    .child(div().flex_none().text_color(theme::accent()).child(format!("← {title}")))
                    .when(!caption.is_empty(), |d| d.child(div().min_w_0().text_color(theme::secondary()).child(format!("— {caption}"))))
                    .on_click(cx.listener(move |_, _, _, cx| cx.emit(EditorEvent::Open(src.clone()))))
            }))
    }
}

/// Text of an input key in `note`: the title, a block's text or a table cell ("" if gone).
fn text_of(note: &Note, key: Key) -> String {
    if key == TITLE {
        return note.title.clone();
    }
    note.index_of(key.0).map_or(String::new(), |i| match &note.blocks[i].kind {
        Kind::Table { rows } => rows.get(key.1).and_then(|r| r.get(key.2)).cloned().unwrap_or_default(),
        _ => note.blocks[i].text.clone(),
    })
}

/// Where the cursor goes after undo/redo replaces `before` with `after`: the first visible field
/// whose text changed, at the end of the changed span. None when no text changed.
/// shortcut: undoing an Enter split leaves the cursor at the end of the rejoined line, not at the
/// split point; store the caret with each undo entry if that matters.
fn undo_caret(before: &Note, after: &Note) -> Option<(Key, usize)> {
    let mut keys = vec![TITLE];
    for i in after.visible() {
        let b = &after.blocks[i];
        match &b.kind {
            Kind::Table { rows } => keys.extend(rows.iter().enumerate().flat_map(|(r, row)| (0..row.len()).map(move |c| (b.id, r, c)))),
            Kind::Divider => {}
            _ => keys.push((b.id, 0, 0)),
        }
    }
    keys.into_iter().find_map(|key| {
        let (old, new) = (text_of(before, key), text_of(after, key));
        if old == new {
            return None;
        }
        let prefix = old.bytes().zip(new.bytes()).take_while(|(a, b)| a == b).count();
        let room = old.len().min(new.len()) - prefix;
        let suffix = old.bytes().rev().zip(new.bytes().rev()).take(room).take_while(|(a, b)| a == b).count();
        let mut cursor = new.len() - suffix;
        // Byte-wise diff can stop mid-character.
        while !new.is_char_boundary(cursor) {
            cursor += 1;
        }
        Some((key, cursor))
    })
}

/// Title and table cells stay single-line: multi-line paste is joined with spaces.
fn paste_flat(input: &Entity<TextInput>, lines: &[String], window: &mut Window, cx: &mut Context<NoteEditor>) {
    input.update(cx, |i, cx| i.replace_text_in_range(None, &lines.join(" "), window, cx));
}

fn rgb_header() -> gpui::Rgba {
    gpui::rgb(0xF7F7F8)
}

impl Render for NoteEditor {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let title = self.input(TITLE, window, cx);
        title.update(cx, |i, _| {
            i.placeholder = "Sin título".into();
            i.always_placeholder = true;
        });
        let blocks: Vec<AnyElement> = self.note.visible().into_iter().map(|i| self.render_block(i, window, cx)).collect();
        div()
            .id("editor-scroll")
            .on_action(cx.listener(Self::undo))
            .on_action(cx.listener(Self::redo))
            .size_full()
            .overflow_y_scroll()
            .restrict_scroll_to_axis()
            .child(
                div()
                    .max_w(px(760.))
                    .mx_auto()
                    .px(px(56.))
                    .pt(px(56.))
                    .flex()
                    .flex_col()
                    .child(
                        div()
                            .pb(px(16.))
                            .text_size(px(20.))
                            .line_height(px(28.))
                            .font_weight(FontWeight::SEMIBOLD)
                            .text_color(theme::ink())
                            .child(title),
                    )
                    .children(blocks)
                    .when(!self.incoming.is_empty(), |d| d.child(self.render_incoming(cx)))
                    .child(
                        div()
                            .id("editor-tail")
                            .h(px(160.))
                            .border_t_2()
                            .border_color(transparent_black())
                            .drag_over::<DragBlock>(|s, _, _, _| s.border_color(theme::accent()))
                            .on_drop(cx.listener(|this, d: &DragBlock, _, cx| this.move_block(d.0, None, cx)))
                            .cursor_text()
                            .on_click(cx.listener(|this, _, window, cx| this.append_text_block(window, cx))),
                    ),
            )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn slash_filter_matches_label_and_keywords() {
        assert_eq!(filter_items(""), (0..13).collect::<Vec<_>>());
        assert_eq!(filter_items("titulo").len(), 4);
        assert_eq!(filter_items("Tabla"), vec![12]);
        assert_eq!(filter_items("h2"), vec![2]);
        assert!(filter_items("zzz").is_empty());
        assert_eq!(item_kind(4), Kind::Heading { level: 4 });
    }

    #[test]
    fn typed_link_finds_names_closed_by_hand() {
        let t = "ver [[ Proyecto Ñ ]]";
        assert_eq!(typed_link(t, t.len()), Some((4, "Proyecto Ñ")));
        assert_eq!(typed_link("a [[b]] c]]", 11), None);
        assert_eq!(typed_link("[[#ab]]", 7), None); // a stored token, not a name
        assert_eq!(typed_link("[[]]", 4), None);
        assert_eq!(typed_link("[[x]] y", 7), None);
    }

    #[test]
    fn mention_menu_filters_titles() {
        let mut e = NoteEditor::new(Note::new());
        e.titles = Rc::new(vec![("a".into(), "Proyecto Ñandú".into()), ("b".into(), "Compras".into())]);
        let got: Vec<_> = e.menu_items(true, "ñan").into_iter().map(|(_, _, k)| k).collect();
        assert_eq!(got, [Pick::Link("a".into()), Pick::Create("ñan".into())]);
        let got: Vec<_> = e.menu_items(true, " compras ").into_iter().map(|(_, _, k)| k).collect();
        assert_eq!(got, [Pick::Link("b".into())]); // exact title: nothing to create
        assert_eq!(e.menu_items(true, "").len(), 2);
        assert_eq!(e.menu_items(false, "h2")[0].2, Pick::Block(Kind::Heading { level: 2 }));
    }

    #[test]
    fn undo_caret_lands_on_the_change() {
        let mut a = Note::new();
        a.blocks[0].text = "hola mundo".into();
        let id = a.blocks[0].id;
        let mut b = a.clone();
        b.blocks[0].text = "hola mundo cruel".into();
        // Undo typing " cruel": cursor where typing started.
        assert_eq!(undo_caret(&b, &a), Some(((id, 0, 0), 10)));
        // Redo it: cursor after the retyped text.
        assert_eq!(undo_caret(&a, &b), Some(((id, 0, 0), 16)));
        // Undo deleting "mu": cursor after the restored text.
        let mut c = a.clone();
        c.blocks[0].text = "hola ndo".into();
        assert_eq!(undo_caret(&c, &a), Some(((id, 0, 0), 7)));
        // Multi-byte: never mid-character.
        let (mut d, mut e) = (a.clone(), a.clone());
        d.blocks[0].text = "ñ".into();
        e.blocks[0].text = "ó".into();
        assert_eq!(undo_caret(&d, &e), Some(((id, 0, 0), 2)));
        // No text change (indent/checkbox): leave focus alone.
        let mut f = a.clone();
        f.blocks[0].indent = 1;
        assert_eq!(undo_caret(&f, &a), None);
    }
}
