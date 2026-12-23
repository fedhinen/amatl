use std::collections::HashMap;

use gpui::{
    AnyElement, Context, Entity, EventEmitter, Focusable, FontWeight, IntoElement, MouseButton, Render, SharedString,
    ScrollHandle, Subscription, Window, anchored, deferred, div, prelude::*, px,
};

use crate::model::{EnterResult, Kind, Note, now_millis};
use crate::text_input::{InputEvent, TextInput};
use crate::theme;

/// (block id, row, col). The title is block id 0; text blocks use row/col 0; table cells use their row/col.
type Key = (u64, usize, usize);
const TITLE: Key = (0, 0, 0);
const INDENT: f32 = 24.;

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

pub enum EditorEvent {
    Changed,
}

struct Slash {
    id: u64,
    selected: usize,
    scroll: ScrollHandle,
}

pub struct NoteEditor {
    pub note: Note,
    inputs: HashMap<Key, (Entity<TextInput>, Subscription)>,
    slash: Option<Slash>,
}

impl EventEmitter<EditorEvent> for NoteEditor {}

impl NoteEditor {
    pub fn new(note: Note) -> Self {
        Self { note, inputs: HashMap::new(), slash: None }
    }

    pub fn focus_title(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        let len = self.note.title.len();
        self.focus(TITLE, len, window, cx);
    }

    fn input(&mut self, key: Key, window: &mut Window, cx: &mut Context<Self>) -> Entity<TextInput> {
        if let Some((input, _)) = self.inputs.get(&key) {
            return input.clone();
        }
        let text = if key == TITLE {
            self.note.title.clone()
        } else {
            self.note.index_of(key.0).map_or(String::new(), |i| match &self.note.blocks[i].kind {
                Kind::Table { rows } => rows[key.1][key.2].clone(),
                _ => self.note.blocks[i].text.clone(),
            })
        };
        let input = cx.new(|cx| TextInput::new(text, cx));
        let sub = cx.subscribe_in(&input, window, move |this, input, ev, window, cx| {
            this.on_input(key, input, *ev, window, cx)
        });
        self.inputs.insert(key, (input.clone(), sub));
        input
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
        self.note.updated_at = now_millis();
        cx.emit(EditorEvent::Changed);
        cx.notify();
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
        if key == TITLE {
            match ev {
                InputEvent::Changed => {
                    self.note.title = input.read(cx).text().to_string();
                    self.changed(cx);
                }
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
        if self.slash.as_ref().is_some_and(|s| s.id == key.0) && self.on_slash_key(idx, ev, window, cx) {
            return;
        }
        match ev {
            InputEvent::Changed => {
                let text = input.read(cx).text().to_string();
                if !text.starts_with('/') {
                    self.slash = None;
                } else if let Some(slash) = self.slash.as_mut().filter(|s| s.id == key.0) {
                    slash.selected = 0;
                    slash.scroll.scroll_to_item(0);
                } else if text == "/" {
                    self.slash = Some(Slash { id: key.0, selected: 0, scroll: ScrollHandle::new() });
                }
                self.note.blocks[idx].text = text;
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
            InputEvent::Escape => {}
        }
    }

    /// Keys while the slash menu is open. Returns true when the key was consumed.
    fn on_slash_key(&mut self, idx: usize, ev: InputEvent, window: &mut Window, cx: &mut Context<Self>) -> bool {
        let query = self.note.blocks[idx].text.get(1..).unwrap_or("").to_string();
        let items = filter_items(&query);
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
                let item = items[slash.selected.min(items.len() - 1)];
                self.apply_kind(idx, item_kind(item), window, cx);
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

    /// Convert block `idx` (clearing the "/query" text) into `kind`.
    fn apply_kind(&mut self, idx: usize, kind: Kind, window: &mut Window, cx: &mut Context<Self>) {
        self.slash = None;
        let id = self.note.blocks[idx].id;
        let block = &mut self.note.blocks[idx];
        block.text.clear();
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
                self.changed(cx);
            }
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
            InputEvent::BackspaceAtStart | InputEvent::Escape => {}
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

    fn render_block(&mut self, idx: usize, window: &mut Window, cx: &mut Context<Self>) -> AnyElement {
        let block = self.note.blocks[idx].clone();
        let id = block.id;
        let row = div().w_full().flex().items_start().pl(px(block.indent as f32 * INDENT));

        if let Kind::Table { rows } = &block.kind {
            return row.child(self.render_table(id, rows, window, cx)).into_any_element();
        }
        if block.kind == Kind::Divider {
            return row.py(px(10.)).child(div().w_full().h(px(1.)).bg(theme::hairline())).into_any_element();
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
        });
        let checked = block.kind == Kind::Todo { checked: true };
        let mut text = div().flex_1().min_w_0().text_size(px(size)).line_height(px(lh)).font_weight(weight);
        text = if checked { text.text_color(theme::tertiary()).line_through() } else { text.text_color(theme::ink()) };
        let text = text.child(input.clone());

        // Marker column, vertically centered on the first line.
        let marker = |content: AnyElement| div().w(px(INDENT)).h(px(lh)).flex_none().flex().items_center().justify_center().child(content);
        let glyph = |s: String| div().text_size(px(14.)).text_color(theme::secondary()).child(s).into_any_element();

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
                    .my(px(4.))
                    .px(px(12.))
                    .py(px(10.))
                    .rounded(px(9.))
                    .bg(theme::tile_neutral())
                    .child(div().h(px(lh)).flex().items_center().text_size(px(16.)).child("💡"))
                    .child(text),
            ),
            Kind::Quote => row.child(div().w_full().my(px(2.)).pl(px(12.)).border_l(px(3.)).border_color(theme::ink()).child(text)),
            _ => row.child(text),
        };

        let mut el = div().w_full().pt(px(pad_top)).child(body);
        if self.slash.as_ref().is_some_and(|s| s.id == id) && input.read(cx).focus_handle(cx).is_focused(window) {
            el = el.child(self.render_slash_menu(idx, block.indent, cx));
        }
        el.into_any_element()
    }

    fn render_slash_menu(&self, idx: usize, indent: u8, cx: &mut Context<Self>) -> impl IntoElement {
        let query = self.note.blocks[idx].text.get(1..).unwrap_or("");
        let items = filter_items(query);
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
            .child(div().px(px(8.)).py(px(4.)).text_size(px(11.)).font_weight(FontWeight::SEMIBOLD).text_color(theme::tertiary()).child("Bloques"))
            .when(items.is_empty(), |d| d.child(div().px(px(8.)).py(px(6.)).text_color(theme::secondary()).child("Sin resultados")))
            .children(items.into_iter().enumerate().map(|(pos, item)| {
                let (label, _, icon) = ITEMS[item];
                div()
                    .id(("slash-item", item))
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
                            this.apply_kind(i, item_kind(item), window, cx);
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
                            .py(px(5.))
                            .when(c > 0, |d| d.border_l_1().border_color(theme::hairline()))
                            .text_size(px(14.))
                            .line_height(px(22.))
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
            .py(px(6.))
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
                    .child(
                        div()
                            .id("editor-tail")
                            .h(px(160.))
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
}
