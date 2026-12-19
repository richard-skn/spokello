//! Local library views. All reads and writes use the same validated Rust operations as macOS.
mod history;
mod notes;
mod projects;

pub use history::history;
pub use notes::notes;

use crate::{
    App,
    ui::{
        button, clear, column, heading, hint, icon_button, label, pad, panel, primary, row, scroll,
    },
    work,
};
use gtk::{gdk, gio, glib, pango, prelude::*};
use serde_json::{Value, json};
use std::{
    cell::{Cell, RefCell},
    rc::Rc,
    time::Duration,
};

thread_local! {
    // The single application window owns one navigation queue. Never hold the text here.
    static REQUEST: RefCell<Option<(String,bool)>> = const { RefCell::new(None) };
    static STYLES: std::cell::OnceCell<gtk::CssProvider> = const { std::cell::OnceCell::new() };
}

pub fn open_note(id: &str) {
    REQUEST.with(|queue| queue.replace(Some((id.to_owned(), false))));
}
pub fn analyze_note(id: &str) {
    REQUEST.with(|queue| queue.replace(Some((id.to_owned(), true))));
}

pub fn new_note() {
    open_note("");
}

pub fn reset_session() {
    REQUEST.with(|queue| queue.take());
}

pub fn save_note(app: &App, title: &str, text: &str) -> Result<String, String> {
    let saved = app.call("saveNote", json!({"title":title,"text":text}))?;
    note_id(&saved)
}

fn note_id(note: &Value) -> Result<String, String> {
    note["id"]
        .as_str()
        .filter(|s| !s.is_empty())
        .map(str::to_owned)
        .ok_or_else(|| "Die Notiz konnte nicht geöffnet werden.".into())
}

fn field<'a>(item: &'a Value, key: &str) -> &'a str {
    item[key].as_str().unwrap_or_default()
}

fn date(unix: &Value) -> (String, String) {
    let Ok(at) = glib::DateTime::from_unix_local(unix.as_i64().unwrap_or_default()) else {
        return (String::new(), String::new());
    };
    let render = |date: &glib::DateTime, format| {
        date.format(format)
            .map(|s| s.to_string())
            .unwrap_or_default()
    };
    let mut day = render(&at, "%d.%m.%Y");
    if let Ok(now) = glib::DateTime::now_local() {
        if render(&now, "%d.%m.%Y") == day {
            day = "Heute".into();
        } else if now
            .add_days(-1)
            .is_ok_and(|d| render(&d, "%d.%m.%Y") == day)
        {
            day = "Gestern".into();
        }
    }
    (day, render(&at, "%H:%M"))
}

fn month_name(id: &str, abbreviated: bool) -> String {
    const MONTHS: [&str; 12] = [
        "Januar",
        "Februar",
        "März",
        "April",
        "Mai",
        "Juni",
        "Juli",
        "August",
        "September",
        "Oktober",
        "November",
        "Dezember",
    ];
    if id == "favorites" {
        return "Favoriten".into();
    }
    if let Some((year, month)) = id.split_once('-')
        && let Ok(n @ 1..=12) = month.parse::<usize>()
    {
        let name = MONTHS[n - 1];
        if abbreviated {
            return format!("{} {year}", name.chars().take(3).collect::<String>());
        }
        return format!("{name} {year}");
    }
    id.to_owned()
}

fn order_button(oldest: &Cell<bool>, action: impl Fn(bool) + 'static) -> gtk::Button {
    let button = gtk::Button::new();
    let update = |b: &gtk::Button, ascending| {
        let (icon, text) = if ascending {
            (
                "view-sort-ascending-symbolic",
                "Älteste zuerst · Neueste zuerst anzeigen",
            )
        } else {
            (
                "view-sort-descending-symbolic",
                "Neueste zuerst · Älteste zuerst anzeigen",
            )
        };
        b.set_icon_name(icon);
        b.set_tooltip_text(Some(text));
        accessible(b, text);
    };
    let state = Cell::new(oldest.get());
    update(&button, state.get());
    button.connect_clicked(move |b| {
        state.set(!state.get());
        update(b, state.get());
        action(state.get());
    });
    button
}

fn styles() {
    STYLES.with(|style| {
        style.get_or_init(|| {
            let provider = gtk::CssProvider::new();
            provider.load_from_string(include_str!("library/styles.css"));
            if let Some(display) = gdk::Display::default() {
                gtk::style_context_add_provider_for_display(
                    &display,
                    &provider,
                    gtk::STYLE_PROVIDER_PRIORITY_APPLICATION + 1,
                );
            }
            provider
        });
    });
}

fn accessible(widget: &impl IsA<gtk::Accessible>, name: &str) {
    widget.update_property(&[gtk::accessible::Property::Label(name)]);
}

fn search(hint: &str) -> gtk::SearchEntry {
    let input = gtk::SearchEntry::new();
    input.set_placeholder_text(Some(hint));
    input.set_search_delay(150);
    accessible(&input, hint);
    input
}

fn truncate(label: &gtk::Label) {
    label.set_wrap(false);
    label.set_single_line_mode(true);
    label.set_ellipsize(pango::EllipsizeMode::End);
    label.set_max_width_chars(14);
    label.set_hexpand(true);
    label.set_xalign(0.);
}

fn filler() -> gtk::Box {
    let space = column(0);
    space.set_hexpand(true);
    space
}

fn rule() -> gtk::Separator {
    gtk::Separator::new(gtk::Orientation::Horizontal)
}

fn sheet(parent: &impl IsA<gtk::Window>, caption: &str, width: i32) -> (gtk::Window, gtk::Box) {
    let window = gtk::Window::builder()
        .title(caption)
        .modal(true)
        .transient_for(parent)
        .destroy_with_parent(true)
        .default_width(width)
        .build();
    if let Some(app) = parent.as_ref().application() {
        window.set_application(Some(&app))
    }
    window.add_css_class("whisperless");
    window.add_css_class("wl-library-dialog");
    let inner = column(15);
    pad(&inner, 20, 20);
    window.set_child(Some(&inner));
    let keys = gtk::EventControllerKey::new();
    keys.connect_key_pressed(glib::clone!(
        #[weak]
        window,
        #[upgrade_or]
        glib::Propagation::Proceed,
        move |_, key, _, _| {
            if key == gdk::Key::Escape {
                window.close();
                return glib::Propagation::Stop;
            }
            glib::Propagation::Proceed
        }
    ));
    window.add_controller(keys);
    (window, inner)
}

fn dismiss(window: &gtk::Window, text: &str) -> gtk::Button {
    button(
        text,
        glib::clone!(
            #[weak]
            window,
            move || window.close()
        ),
    )
}

fn confirm(
    parent: &impl IsA<gtk::Window>,
    caption: &str,
    detail: &str,
    actions: &[&str],
    then: impl FnOnce(i32) + 'static,
) {
    let ask = gtk::AlertDialog::builder()
        .message(caption)
        .detail(detail)
        .modal(true)
        .default_button(0)
        .cancel_button(0)
        .build();
    ask.set_buttons(actions);
    ask.choose(Some(parent), gio::Cancellable::NONE, move |choice| {
        if let Ok(index) = choice
            && index > 0
        {
            then(index);
        }
    });
}

fn editor_view(name: &str) -> gtk::TextView {
    let text = gtk::TextView::builder()
        .wrap_mode(gtk::WrapMode::WordChar)
        .accepts_tab(false)
        .pixels_below_lines(4)
        .hexpand(true)
        .vexpand(true)
        .build();
    text.buffer().set_enable_undo(true);
    text.add_css_class("wl-editor-body");
    accessible(&text, name);
    text
}

fn all_text(buffer: &gtk::TextBuffer) -> String {
    let (start, end) = buffer.bounds();
    buffer.text(&start, &end, false).to_string()
}
