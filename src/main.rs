mod app;
mod editor;
mod model;
mod storage;
mod text_input;
mod theme;

use gpui::{App, Bounds, KeyBinding, TitlebarOptions, WindowBounds, WindowOptions, actions, point, prelude::*, px, size};
use gpui_platform::application;

actions!(amatl, [Quit]);

fn main() {
    application().run(|cx: &mut App| {
        text_input::bind_keys(cx);
        cx.bind_keys([
            KeyBinding::new("cmd-n", app::NewNote, None),
            KeyBinding::new("cmd-q", Quit, None),
            KeyBinding::new("cmd-z", editor::Undo, None),
            KeyBinding::new("cmd-shift-z", editor::Redo, None),
        ]);
        cx.on_action(|_: &Quit, cx| cx.quit());

        let bounds = Bounds::centered(None, size(px(1180.), px(760.)), cx);
        cx.open_window(
            WindowOptions {
                window_bounds: Some(WindowBounds::Windowed(bounds)),
                window_min_size: Some(size(px(760.), px(520.))),
                titlebar: Some(TitlebarOptions {
                    title: Some("amatl".into()),
                    appears_transparent: true,
                    traffic_light_position: Some(point(px(14.), px(14.))),
                }),
                ..Default::default()
            },
            |window, cx| cx.new(|cx| app::AppView::new(window, cx)),
        )
        .detach_and_log_err(cx);
        cx.activate(true);
    });
}
