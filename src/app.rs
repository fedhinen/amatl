use std::path::PathBuf;

use gpui::{
    Context, Entity, FocusHandle, FontWeight, IntoElement, MouseButton, Render, SharedString, Subscription,
    Window, actions, anchored, deferred, div, prelude::*, px,
};

use crate::editor::{EditorEvent, NoteEditor};
use crate::model::{Note, expand, incoming};
use crate::{storage, theme};

actions!(amatl, [NewNote]);

pub struct AppView {
    dir: PathBuf,
    notes: Vec<Note>,
    editor: Option<(Entity<NoteEditor>, Subscription)>,
    menu_for: Option<String>,
    save_error: Option<String>,
    focus_handle: FocusHandle,
}

impl AppView {
    pub fn new(window: &mut Window, cx: &mut Context<Self>) -> Self {
        let dir = storage::notes_dir();
        let notes = storage::load_all(&dir);
        let mut this = Self { dir, notes, editor: None, menu_for: None, save_error: None, focus_handle: cx.focus_handle() };
        if let Some(id) = this.notes.first().map(|n| n.id.clone()) {
            this.select(&id, window, cx);
        }
        window.focus(&this.focus_handle, cx);
        this
    }

    fn selected_id(&self, cx: &Context<Self>) -> Option<String> {
        self.editor.as_ref().map(|(e, _)| e.read(cx).note.id.clone())
    }

    fn select(&mut self, id: &str, window: &mut Window, cx: &mut Context<Self>) {
        if self.selected_id(cx).as_deref() == Some(id) {
            return;
        }
        let Some(note) = self.notes.iter().find(|n| n.id == id).cloned() else { return };
        let editor = cx.new(|_| NoteEditor::new(note));
        let sub = cx.subscribe_in(&editor, window, |this, editor, ev, window, cx| match ev {
            EditorEvent::Changed => {
                let note = editor.read(cx).note.clone();
                this.save(note, cx);
            }
            EditorEvent::Open(id) => this.select(id, window, cx),
            EditorEvent::Create(note) => this.save(note.clone(), cx),
        });
        self.editor = Some((editor, sub));
        self.refresh_links(cx);
        cx.notify();
    }

    // shortcut: saves the whole note on every keystroke; debounce if notes get large.
    fn save(&mut self, note: Note, cx: &mut Context<Self>) {
        self.save_error = storage::save(&self.dir, &note).err().map(|e| format!("No se pudo guardar la nota: {e}"));
        match self.notes.iter_mut().find(|n| n.id == note.id) {
            Some(n) => *n = note,
            None => self.notes.insert(0, note),
        }
        self.notes.sort_by(|a, b| b.updated_at.cmp(&a.updated_at));
        self.refresh_links(cx);
        cx.notify();
    }

    /// Give the editor every note's title (for "@" and link labels) and the links pointing at its note.
    // shortcut: rescans every note on each save; index relations if there are thousands of notes.
    fn refresh_links(&self, cx: &mut Context<Self>) {
        let Some((editor, _)) = &self.editor else { return };
        let id = editor.read(cx).note.id.clone();
        let name = |t: &str| SharedString::from(if t.trim().is_empty() { "Sin título".to_string() } else { t.to_string() });
        let titles: Vec<(String, SharedString)> = self.notes.iter().map(|n| (n.id.clone(), name(&n.title))).collect();
        let title_of = |i: &str| titles.iter().find(|(t, _)| t == i).map(|(_, t)| t.to_string());
        let inc = incoming(&self.notes, &id).into_iter().map(|(src, t, c)| (src, name(&t), expand(&c, title_of).into())).collect();
        let titles = std::rc::Rc::new(titles);
        editor.update(cx, |e, cx| {
            e.titles = titles;
            e.incoming = inc;
            cx.notify();
        });
    }

    fn new_note(&mut self, _: &NewNote, window: &mut Window, cx: &mut Context<Self>) {
        let note = Note::new();
        let id = note.id.clone();
        self.save(note, cx);
        self.select(&id, window, cx);
        if let Some((editor, _)) = &self.editor {
            editor.update(cx, |e, cx| e.focus_title(window, cx));
        }
    }

    fn delete(&mut self, id: String, window: &mut Window, cx: &mut Context<Self>) {
        self.menu_for = None;
        if let Err(e) = storage::delete(&self.dir, &id) {
            self.save_error = Some(format!("No se pudo eliminar la nota: {e}"));
            return cx.notify();
        }
        self.notes.retain(|n| n.id != id);
        self.refresh_links(cx);
        if self.selected_id(cx).as_deref() == Some(&id) {
            self.editor = None;
            if let Some(first) = self.notes.first().map(|n| n.id.clone()) {
                self.select(&first, window, cx);
            }
        }
        cx.notify();
    }

    fn render_sidebar(&self, cx: &mut Context<Self>) -> impl IntoElement {
        let selected = self.selected_id(cx);
        div()
            .w(px(232.))
            .flex_none()
            .h_full()
            .flex()
            .flex_col()
            .bg(theme::sidebar())
            .border_r_1()
            .border_color(theme::hairline())
            .px(px(8.))
            .pt(px(38.))
            .child(
                div()
                    .h(px(28.))
                    .px(px(7.))
                    .flex()
                    .items_center()
                    .justify_between()
                    .text_size(px(11.))
                    .font_weight(FontWeight::SEMIBOLD)
                    .text_color(theme::tertiary())
                    .child("Notas")
                    .child(
                        div()
                            .id("new-note")
                            .size(px(22.))
                            .flex()
                            .items_center()
                            .justify_center()
                            .rounded(px(7.))
                            .cursor_pointer()
                            .text_size(px(16.))
                            .text_color(theme::secondary())
                            .hover(|s| s.bg(theme::sidebar_hover()))
                            .child("+")
                            .on_click(cx.listener(|this, _, window, cx| this.new_note(&NewNote, window, cx))),
                    ),
            )
            .child(
                div().id("note-list").flex_1().overflow_y_scroll().flex().flex_col().gap(px(1.)).children(
                    self.notes.iter().map(|note| {
                        let id = note.id.clone();
                        let is_sel = selected.as_deref() == Some(&id);
                        let title: SharedString =
                            if note.title.trim().is_empty() { "Sin título".into() } else { note.title.clone().into() };
                        let group = SharedString::from(format!("row-{id}"));
                        div()
                            .id(SharedString::from(format!("note-{id}")))
                            .group(group.clone())
                            .h(px(30.))
                            .flex_none()
                            .px(px(7.))
                            .flex()
                            .items_center()
                            .gap(px(6.))
                            .rounded(px(7.))
                            .cursor_pointer()
                            .text_size(px(13.))
                            .map(|d| {
                                if is_sel {
                                    d.bg(theme::accent()).text_color(theme::white())
                                } else {
                                    d.text_color(theme::ink()).hover(|s| s.bg(theme::sidebar_hover()))
                                }
                            })
                            .on_click(cx.listener({
                                let id = id.clone();
                                move |this, _, window, cx| this.select(&id, window, cx)
                            }))
                            .child(div().flex_1().min_w_0().overflow_hidden().whitespace_nowrap().text_ellipsis().child(title))
                            .child(self.render_row_menu(id, group, is_sel, cx))
                    }),
                ),
            )
    }

    fn render_row_menu(&self, id: String, group: SharedString, is_sel: bool, cx: &mut Context<Self>) -> impl IntoElement {
        let open = self.menu_for.as_deref() == Some(&id);
        div()
            .child(
                div()
                    .id(SharedString::from(format!("more-{id}")))
                    .size(px(20.))
                    .flex()
                    .items_center()
                    .justify_center()
                    .rounded(px(6.))
                    .text_color(if is_sel { theme::white() } else { theme::secondary() })
                    .when(!open, |d| d.opacity(0.).group_hover(group, |s| s.opacity(1.)))
                    .child("⋯")
                    .on_click(cx.listener({
                        let id = id.clone();
                        move |this, _, _, cx| {
                            cx.stop_propagation();
                            this.menu_for = if this.menu_for.as_deref() == Some(&id) { None } else { Some(id.clone()) };
                            cx.notify();
                        }
                    })),
            )
            .when(open, |d| {
                d.child(
                    deferred(
                        anchored().snap_to_window().child(
                            div()
                                .occlude()
                                .mt(px(4.))
                                .w(px(180.))
                                .p(px(5.))
                                .bg(theme::surface())
                                .border_1()
                                .border_color(theme::border())
                                .rounded(px(10.))
                                .shadow_lg()
                                .on_mouse_down_out(cx.listener(|this, _, _, cx| {
                                    this.menu_for = None;
                                    cx.notify();
                                }))
                                .child(
                                    div()
                                        .id("delete-note")
                                        .h(px(28.))
                                        .px(px(8.))
                                        .flex()
                                        .items_center()
                                        .rounded(px(6.))
                                        .cursor_pointer()
                                        .text_size(px(13.))
                                        .text_color(theme::danger())
                                        .hover(|s| s.bg(theme::danger_soft()))
                                        .child("Eliminar nota")
                                        .on_mouse_down(MouseButton::Left, cx.listener(move |this, _, window, cx| {
                                            cx.stop_propagation();
                                            this.delete(id.clone(), window, cx)
                                        })),
                                ),
                        ),
                    )
                    .with_priority(1),
                )
            })
    }

    fn render_empty(&self, cx: &mut Context<Self>) -> impl IntoElement {
        div().size_full().flex().items_center().justify_center().child(
            div()
                .flex()
                .flex_col()
                .items_center()
                .gap(px(6.))
                .child(div().text_size(px(13.)).font_weight(FontWeight::MEDIUM).text_color(theme::ink()).child("No hay notas"))
                .child(div().text_size(px(12.)).text_color(theme::secondary()).child("Crea una nota para empezar a escribir."))
                .child(
                    div()
                        .id("empty-new")
                        .mt(px(8.))
                        .h(px(28.))
                        .px(px(11.))
                        .flex()
                        .items_center()
                        .rounded(px(7.))
                        .cursor_pointer()
                        .bg(theme::accent())
                        .hover(|s| s.bg(gpui::rgb(0x0A56BB)))
                        .text_color(theme::white())
                        .text_size(px(13.))
                        .font_weight(FontWeight::MEDIUM)
                        .child("Nueva nota  ⌘N")
                        .on_click(cx.listener(|this, _, window, cx| this.new_note(&NewNote, window, cx))),
                ),
        )
    }
}

impl Render for AppView {
    fn render(&mut self, _window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let content = match &self.editor {
            Some((editor, _)) => editor.clone().into_any_element(),
            None => self.render_empty(cx).into_any_element(),
        };
        div()
            .key_context("AppView")
            .track_focus(&self.focus_handle)
            .on_action(cx.listener(Self::new_note))
            .size_full()
            .flex()
            .bg(theme::surface())
            .font_family(".SystemUIFont")
            .child(self.render_sidebar(cx))
            .child(
                div()
                    .flex_1()
                    .min_w_0()
                    .h_full()
                    .flex()
                    .flex_col()
                    .when_some(self.save_error.clone(), |d, err| {
                        d.child(
                            div()
                                .m(px(12.))
                                .px(px(12.))
                                .py(px(10.))
                                .rounded(px(9.))
                                .bg(theme::danger_soft())
                                .border_1()
                                .border_color(gpui::rgb(0xF0C9CC))
                                .text_size(px(13.))
                                .text_color(theme::ink())
                                .child(err),
                        )
                    })
                    .child(div().flex_1().min_h_0().child(content)),
            )
    }
}
