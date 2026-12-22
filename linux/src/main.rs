//! Shared native GTK desktop. Only the OS adapters differ between Linux and Windows.
#![cfg_attr(windows, windows_subsystem = "windows")]
#[macro_use]
mod i18n;
mod analysis;
mod audio;
mod capture;
#[cfg(target_os = "linux")]
mod desktop;
#[cfg(windows)]
#[path = "windows.rs"]
mod desktop;
#[cfg(windows)]
#[path = "windows/instance.rs"]
mod instance;
mod issue;
mod keys;
mod library;
mod preferences;
mod providers;
#[cfg(target_os = "linux")]
#[allow(dead_code)]
#[path = "../../crates/arch-cli/src/storage.rs"]
mod storage;
#[cfg(target_os = "linux")]
#[allow(dead_code)]
#[path = "../../crates/arch-cli/src/system.rs"]
mod system;
mod ui;
mod updates;
mod views;

use gtk::{gio, glib, prelude::*};
use preferences::{MODES, Prefs, Task};
use serde_json::{Value, json};
use std::{
    cell::{Cell, RefCell},
    path::PathBuf,
    rc::Rc,
    sync::Arc,
    time::{Duration, Instant},
};
use ui::*;
use whisperless_core::Engine;
type Result<T> = std::result::Result<T, String>;
const ID: &str = "app.whisperless.Desktop";
const BUILD: u32 = 12;
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Page {
    Home,
    History,
    Notes,
    Meetings,
    Dictionary,
    Shortcuts,
    Audio,
    Account,
    Privacy,
    General,
    Setup(u8),
}
const NAV: &[(Page, &str, &str)] = &[
    (Page::Home, "Übersicht", "go-home-symbolic"),
    (Page::History, "Verlauf", "document-open-recent-symbolic"),
    (Page::Notes, "Notizen", "document-edit-symbolic"),
    (Page::Meetings, "Meetings", "system-users-symbolic"),
    (
        Page::Dictionary,
        "Wörterbuch",
        "accessories-dictionary-symbolic",
    ),
    (Page::Shortcuts, "Tastenkürzel", "input-keyboard-symbolic"),
    (
        Page::Audio,
        "Audio & Sprache",
        "audio-input-microphone-symbolic",
    ),
    (Page::Account, "Anbieter", "dialog-password-symbolic"),
    (Page::Privacy, "Datenschutz", "changes-prevent-symbolic"),
    (Page::General, "Allgemein", "preferences-system-symbolic"),
];
const SHELL_ACTIONS: &[(&str, &str, Page)] = &[
    ("home", "Spokello öffnen", Page::Home),
    ("notes", "Neue Notiz", Page::Notes),
    ("meetings", "Meetings", Page::Meetings),
    ("audio", "Mikrofon testen", Page::Audio),
    ("settings", "Einstellungen", Page::General),
];

#[derive(Clone)]
struct App(Rc<State>);
struct State {
    window: gtk::ApplicationWindow,
    menu: gio::Menu,
    issue_badge: gtk::Button,
    issue_serial: Cell<u64>,
    engine: Arc<Engine>,
    dir: PathBuf,
    prefs: RefCell<Prefs>,
    theme: gtk::CssProvider,
    page: Cell<Page>,
    epoch: Cell<u64>,
    root: gtk::Box,
    side: gtk::Box,
    content: gtk::Box,
    message: gtk::Label,
    notice_id: Cell<u32>,
    status: gtk::Label,
    locked: Cell<bool>,
    observed_session: RefCell<Option<String>>,
    checking_session: Cell<bool>,
    recheck_session: Cell<bool>,
    session_unknown: Cell<bool>,
    local_issue: Cell<Option<&'static str>>,
    before: RefCell<Option<Box<dyn Fn() -> bool>>>,
    audio: capture::Controller,
    devices: RefCell<Vec<(String, String)>>,
    input_error: RefCell<String>,
    device_query: Cell<bool>,
    registering: Cell<bool>,
    key_error: RefCell<String>,
    key_active: Cell<bool>,
    local_key: Cell<Option<(u32, usize)>>,
    task: Cell<Task>,
    browse_provider: Cell<Option<&'static str>>,
    browse_local: Cell<Option<bool>>,
    show_all_models: Cell<bool>,
    downloaded: RefCell<String>,
    checking_key: Cell<bool>,
    key_info: RefCell<(String, String)>,
    update: updates::Updater,
    starting: Cell<Instant>,
    terminating: Cell<bool>,
    practice: RefCell<Option<gtk::Label>>,
    bind_editor: Cell<Option<usize>>,
}
// Return results to GTK as soon as the I/O worker completes, without
// polling an extra channel throughout a long model download.
fn work<T: Send + 'static>(
    task: impl FnOnce() -> Result<T> + Send + 'static,
    done: impl FnOnce(Result<T>) + 'static,
) {
    work_raw(task, move |result| done(result.map_err(i18n::error)));
}

// A cached diagnostic is rendered in the language selected when its page opens.
fn work_raw<T: Send + 'static>(
    task: impl FnOnce() -> Result<T> + Send + 'static,
    done: impl FnOnce(Result<T>) + 'static,
) {
    glib::spawn_future_local(async move {
        let result = gio::spawn_blocking(task)
            .await
            .unwrap_or_else(|_| Err("Der Vorgang wurde abgebrochen.".into()));
        done(result);
    });
}

impl App {
    fn new(gtk_app: &gtk::Application) -> Result<Self> {
        let (engine, dir, prefs) = preferences::open()?;
        i18n::set(&prefs.ui_language, &glib::language_names());
        let theme = gtk::CssProvider::new();
        theme.connect_parsing_error(|_, _, e| eprintln!("GTK: {e}"));
        ui::theme(&theme, &prefs.theme);
        gtk::style_context_add_provider_for_display(
            &gtk::gdk::Display::default().ok_or(tr!("Keine Anzeige."))?,
            &theme,
            gtk::STYLE_PROVIDER_PRIORITY_APPLICATION,
        );
        let window = gtk::ApplicationWindow::builder()
            .application(gtk_app)
            .title("Spokello")
            .icon_name(ID)
            .default_width(1090)
            .default_height(760)
            .build();
        window.add_css_class("whisperless");
        window.set_size_request(790, 520);
        let header = gtk::HeaderBar::new();
        header.set_title_widget(Some(&gtk::Box::new(gtk::Orientation::Horizontal, 0)));
        window.set_titlebar(Some(&header));
        let overlay = gtk::Overlay::new();
        let root = row(0);
        root.add_css_class("canvas");
        let side = column(0);
        side.add_css_class("sidebar");
        side.set_width_request(206);
        side.set_hexpand(false);
        root.append(&side);
        let content = column(0);
        content.set_hexpand(true);
        root.append(&content);
        let message = label("");
        message.add_css_class("toast");
        message.set_valign(gtk::Align::End);
        message.set_halign(gtk::Align::Center);
        message.set_margin_bottom(22);
        message.set_max_width_chars(65);
        message.set_visible(false);
        message.set_can_target(false);
        message.set_accessible_role(gtk::AccessibleRole::Status);
        overlay.set_child(Some(&root));
        overlay.add_overlay(&message);
        crate::ui::window_content(&window, &overlay);
        let page = if prefs.setup {
            Page::Setup(0)
        } else {
            Page::Home
        };
        let app = App(Rc::new(State {
            window,
            menu: gio::Menu::new(),
            issue_badge: gtk::Button::builder()
                .action_name("win.issue")
                .visible(false)
                .build(),
            issue_serial: Cell::default(),
            engine: Arc::new(engine),
            dir,
            prefs: RefCell::new(prefs),
            theme,
            page: Cell::new(page),
            epoch: Cell::default(),
            root,
            side,
            content,
            message,
            notice_id: Cell::default(),
            status: hint(""),
            locked: Cell::default(),
            observed_session: RefCell::default(),
            checking_session: Cell::default(),
            recheck_session: Cell::default(),
            session_unknown: Cell::default(),
            local_issue: Cell::default(),
            before: RefCell::default(),
            audio: Default::default(),
            devices: Default::default(),
            input_error: Default::default(),
            device_query: Cell::default(),
            registering: Cell::default(),
            key_error: Default::default(),
            key_active: Cell::default(),
            local_key: Cell::default(),
            task: Cell::default(),
            browse_provider: Cell::default(),
            browse_local: Default::default(),
            show_all_models: Cell::default(),
            downloaded: Default::default(),
            checking_key: Cell::default(),
            key_info: Default::default(),
            update: Default::default(),
            starting: Cell::new(Instant::now()),
            terminating: Cell::default(),
            practice: Default::default(),
            bind_editor: Cell::default(),
        }));
        app.watch_theme();
        app.shell_actions(&header);
        app.render();
        let prefs = app.prefs();
        if prefs.shortcuts && !prefs.setup {
            app.register_bindings()
        }
        if !prefs.setup && prefs.local() {
            // Warm the verification cache without delaying GTK or opening the
            // microphone. Capture still checks the file and reports any error.
            let engine = app.engine();
            work(
                move || engine.call("localReady", json!({"model":prefs.model})),
                |_| {},
            );
        }
        app.watch_session();
        app.schedule_updates();
        Ok(app)
    }
    pub fn window(&self) -> gtk::ApplicationWindow {
        self.0.window.clone()
    }
    pub fn engine(&self) -> Arc<Engine> {
        self.0.engine.clone()
    }
    pub fn call(&self, op: &str, args: Value) -> Result<Value> {
        let result = self.0.engine.call(op, args).map_err(i18n::error);
        if matches!(
            op,
            "setSettings" | "deleteHistory" | "clearAudio" | "clearText" | "clearHistory"
        ) && self.0.audio.live_recovery.borrow().is_some()
        {
            self.sync_live_recovery();
        }
        result
    }
    pub fn settings(&self) -> Value {
        self.call("settings", Value::Null)
            .unwrap_or_else(|_| json!({"privateMode":true}))
    }
    pub fn private(&self) -> bool {
        self.settings()["privateMode"] != false
    }
    pub fn locked(&self) -> bool {
        #[cfg(windows)]
        if instance::revocation_pending() {
            return true;
        }
        self.0.locked.get()
    }
    pub fn busy(&self) -> bool {
        self.0.audio.active() || self.0.audio.retrying.get() || self.0.checking_key.get()
    }
    pub fn prefs(&self) -> Prefs {
        self.0.prefs.borrow().clone()
    }
    pub fn text_model(&self) -> String {
        self.prefs().text_for(Task::Note).into()
    }
    pub fn languages(&self) -> Vec<String> {
        self.prefs().languages
    }
    pub fn retry_model(&self) -> String {
        self.prefs().file_model().to_owned()
    }
    pub fn copy(&self, text: &str) {
        if !self.locked() && !text.is_empty() {
            self.0.window.clipboard().set_text(text);
            self.notice(tr!("Kopiert."))
        }
    }
    pub fn notice(&self, text: &str) {
        if self.locked() {
            return;
        }
        let id = self.0.notice_id.get().wrapping_add(1);
        self.0.notice_id.set(id);
        self.0.message.set_text(i18n::text(text));
        self.0.message.set_visible(true);
        let app = self.clone();
        glib::timeout_add_local_once(Duration::from_secs(6), move || {
            if app.0.notice_id.get() == id {
                app.0.message.set_visible(false);
                app.0.message.set_text("")
            }
        });
    }
    fn save(&self, f: impl FnOnce(&mut Prefs)) -> bool {
        match self.try_save(f) {
            Ok(()) => true,
            Err(e) => {
                self.notice(&e);
                false
            }
        }
    }
    fn try_save(&self, f: impl FnOnce(&mut Prefs)) -> Result<()> {
        let prev = self.prefs();
        let mut p = prev.clone();
        f(&mut p);
        p.save(&self.0.dir)
            .inspect_err(|_| self.refresh_issue(Some("WL-STORE-01")))?;
        if p.theme != prev.theme {
            ui::theme(&self.0.theme, &p.theme)
        }
        if p.ui_language != prev.ui_language {
            i18n::set(&p.ui_language, &glib::language_names());
            self.refresh_menu();
            self.0.key_info.take();
            self.0.input_error.take();
        }
        if p.input != prev.input
            || p.speech_for(Task::Meeting) != prev.speech_for(Task::Meeting)
            || prev.detect_meetings && !p.detect_meetings
            || p.meeting_settings != prev.meeting_settings
            || p.analyze_meetings != prev.analyze_meetings
        {
            self.disarm()
        }
        self.0.prefs.replace(p);
        Ok(())
    }
    pub fn before_leave(&self, f: impl Fn() -> bool + 'static) {
        self.0.before.replace(Some(Box::new(f)));
    }
    fn can_leave(&self) -> bool {
        if let Some(f) = self.0.before.borrow().as_ref()
            && !f()
        {
            return false;
        }
        true
    }
    fn go(&self, page: Page) {
        if self.locked() || !self.can_leave() {
            return;
        }
        if page != self.0.page.get() {
            self.cancel_test();
            self.0.browse_local.set(None);
            self.0.browse_provider.set(None);
        }
        if self.meeting_active() && matches!(page, Page::Account | Page::Privacy | Page::Setup(_)) {
            self.notice(tr!("Beende zuerst das Meeting."));
            return;
        }
        if (self.0.page.get() == Page::Notes) != (page == Page::Notes) {
            self.note_route_changed();
        }
        self.0.page.set(page);
        self.render()
    }
    pub fn refresh(&self) {
        self.go(self.0.page.get())
    }
    fn render(&self) {
        self.0.before.take();
        self.0.practice.take();
        self.0.local_issue.set(None);
        self.0.bind_editor.set(None);
        self.0.epoch.set(self.0.epoch.get().wrapping_add(1));
        self.0.message.set_visible(false);
        clear(&self.0.content);
        let page = self.0.page.get();
        let setting_up = matches!(page, Page::Setup(_));
        self.0.side.set_visible(!setting_up);
        self.0
            .message
            .set_margin_bottom(if setting_up { 100 } else { 20 });
        if !setting_up {
            self.sidebar()
        }
        let content = match page {
            Page::Setup(step) => {
                let view = self.setup(step);
                self.0.content.append(&view);
                return;
            }
            Page::Home => {
                self.0.content.append(&self.home());
                self.refresh_status();
                return;
            }
            Page::History => library::history(self),
            Page::Notes => library::notes(self),
            Page::Meetings => self.meetings(),
            Page::Dictionary => library::dictionary::page(self),
            Page::Shortcuts => self.shortcuts(),
            Page::Audio => self.audio_page(),
            Page::Account => self.account(false),
            Page::Privacy => self.privacy(),
            Page::General => self.general(),
        };
        if page == Page::Notes {
            content.set_margin_top(6);
        } else {
            pad(&content, 26, 15);
            content.set_margin_bottom(18);
        }
        if let Some((_, name, _)) = NAV.iter().find(|(id, _, _)| *id == page) {
            content.update_property(&[gtk::accessible::Property::Label(i18n::text(name))]);
        }
        content.set_vexpand(true);
        if matches!(page, Page::Notes | Page::History | Page::Dictionary) {
            self.0.content.append(&content)
        } else {
            self.0.content.append(&scroll(&content))
        }
        self.refresh_status()
    }
    fn sidebar(&self) {
        let side = &self.0.side;
        if let Some(parent) = self.0.status.parent().and_downcast::<gtk::Box>() {
            parent.remove(&self.0.status)
        }
        clear(side);
        let brand = row(9);
        pad(&brand, 20, 15);
        brand.set_margin_top(9);
        brand.append(&mark(31));
        let name = label("Spokello");
        name.add_css_class("wordmark");
        brand.append(&name);
        side.append(&brand);
        let navigation = column(3);
        pad(&navigation, 12, 1);
        for &(page, name, icon) in NAV {
            if page == Page::Shortcuts {
                let t = hint(tr!("Einstellungen"));
                t.add_css_class("section");
                pad(&t, 12, 6);
                t.set_margin_top(19);
                navigation.append(&t)
            }
            let app = self.clone();
            let b = button("", move || app.go(page));
            b.add_css_class("nav");
            let r = row(11);
            let symbol = gtk::Image::from_icon_name(icon);
            symbol.set_pixel_size(16);
            if page == self.0.page.get() {
                b.add_css_class("current");
                b.update_state(&[gtk::accessible::State::Selected(Some(true))]);
                symbol.add_css_class("accent")
            }
            let text = label(i18n::text(name));
            text.set_wrap(false);
            text.set_hexpand(true);
            r.append(&symbol);
            r.append(&text);
            b.set_child(Some(&r));
            navigation.append(&b)
        }
        let menu = scroll(&navigation);
        menu.vadjustment().connect_changed(glib::clone!(
            #[weak]
            navigation,
            move |a| {
                if a.page_size() < 390.0 {
                    navigation.add_css_class("compact");
                } else {
                    navigation.remove_css_class("compact");
                }
            }
        ));
        side.append(&menu);
        self.update_sidebar(side);
        let foot = column(6);
        pad(&foot, 22, 13);
        let state = row(9);
        let dot = label("●");
        dot.add_css_class("accent");
        state.append(&dot);
        state.append(&self.0.status);
        foot.append(&state);
        let p = self.prefs();
        let line = if p.local() {
            preferences::model_title(&p.model)
        } else if p.model == preferences::LIVE {
            tr!("Live-Transkription")
        } else {
            tr!("Nach dem Diktat")
        };
        let detail = hint(line);
        detail.set_margin_start(20);
        foot.append(&detail);
        side.append(&foot)
    }
    fn refresh_status(&self) {
        let text = if self.0.audio.active() {
            self.audio_status()
        } else if !self.0.key_error.borrow().is_empty() {
            tr!("Kürzel prüfen").into()
        } else if self.private() {
            tr!("Privatmodus").into()
        } else if self.0.prefs.borrow().setup {
            tr!("Einrichtung").into()
        } else if let Some(issue) = self.0.local_issue.get() {
            issue.into()
        } else if self.0.session_unknown.get() {
            tr!("Sitzung prüfen").into()
        } else {
            // Choosing a model doesn't confirm microphone access or a credential.
            i18n::text(preferences::provider(&self.0.prefs.borrow().model)).into()
        };
        self.0.status.set_text(&text)
    }
    fn refresh_menu(&self) {
        let menu = &self.0.menu;
        menu.remove_all();
        for &(id, name, _) in SHELL_ACTIONS {
            menu.append(Some(i18n::text(name)), Some(&format!("win.{id}")));
        }
        if self.0.audio.live_recovery.borrow().is_some() {
            menu.append(Some(tr!("Live-Diktat retten …")), Some("win.recover"));
        }
        menu.append(Some(tr!("Fehler melden …")), Some("win.issue"));
        self.0
            .issue_badge
            .set_tooltip_text(Some(tr!("Fehler melden …")));
        menu.append(Some(tr!("Spokello beenden")), Some("win.quit"));
    }
    fn shell_actions(&self, header: &gtk::HeaderBar) {
        for &(id, _, page) in SHELL_ACTIONS {
            let action = gio::SimpleAction::new(id, None);
            let app = self.clone();
            action.connect_activate(move |_, _| {
                if app.locked() {
                    return;
                }
                if id == "notes" {
                    library::new_note()
                }
                app.go(page);
                app.window().present()
            });
            self.0.window.add_action(&action);
        }
        let issue = gio::SimpleAction::new("issue", None);
        let app = self.clone();
        issue.connect_activate(move |_, _| app.present_issue(None));
        self.0.window.add_action(&issue);
        let recovery = gio::SimpleAction::new("recover", None);
        let app = self.clone();
        recovery.connect_activate(move |_, _| library::open_live_recovery(&app));
        self.0.window.add_action(&recovery);
        let quit = gio::SimpleAction::new("quit", None);
        let app = self.clone();
        quit.connect_activate(move |_, _| app.quit());
        self.0.window.add_action(&quit);
        self.refresh_menu();
        let menu = gtk::MenuButton::builder()
            .icon_name("open-menu-symbolic")
            .tooltip_text("Spokello")
            .menu_model(&self.0.menu)
            .build();
        menu.add_css_class("flat");
        header.pack_end(&menu);
        self.0.issue_badge.add_css_class("text-action");
        header.pack_end(&self.0.issue_badge);
        if let Some(app) = self.0.window.application() {
            app.set_accels_for_action("win.quit", &["<Primary>q"]);
            for (name, page) in [
                ("open-meeting", Page::Meetings),
                ("open-home", Page::Home),
                ("open-history", Page::History),
            ] {
                let action = gio::SimpleAction::new(name, None);
                let this = self.clone();
                action.connect_activate(move |_, _| {
                    if !this.locked() {
                        this.go(page);
                        this.window().present()
                    }
                });
                app.add_action(&action)
            }
        }
        let app = self.clone();
        self.window().connect_close_request(move |w| {
            if app.locked() {
                w.set_visible(false);
                return glib::Propagation::Stop;
            }
            if !app.can_leave() {
                return glib::Propagation::Stop;
            }
            app.cancel_test();
            if app.meeting_active() {
                app.notice(tr!("Beende oder verwirf zuerst die Meeting-Aufnahme."));
                return glib::Propagation::Stop;
            }
            if app.prefs().background && !app.prefs().setup {
                w.set_visible(false)
            } else {
                app.quit()
            }
            glib::Propagation::Stop
        });
        let app = self.clone();
        self.window().connect_is_active_notify(move |w| {
            // The Linux portal does not provide a window identity with the
            // key event, so crossing this boundary can also change providers.
            #[cfg(target_os = "linux")]
            if app.0.page.get() == Page::Notes {
                app.note_route_changed();
            }
            if !w.is_active() {
                #[cfg(windows)]
                app.note_changed();
                let tested = app.0.audio.active()
                    && matches!(app.0.page.get(), Page::Setup(_) | Page::Audio);
                app.cancel_test();
                // GTK may direct the physical release to the next window.
                // Only complete a press that this controller handled locally.
                app.key_release(None);
                if tested && !app.0.audio.active() {
                    app.refresh()
                }
            }
        });
        let controller = gtk::EventControllerKey::new();
        let app = self.clone();
        controller.connect_key_pressed(move |_, key, code, mods| app.key_press(key, code, mods));
        let app = self.clone();
        controller.connect_key_released(move |_, _, code, _| app.key_release(Some(code)));
        controller.set_propagation_phase(gtk::PropagationPhase::Capture);
        self.0.window.add_controller(controller);
        let app = self.clone();
        desktop::on_shortcut(move |action, mode, edge| app.shortcut_at(action, mode, edge));
    }
    fn quit(&self) {
        self.quit_for_update(false)
    }
    fn quit_for_update(&self, restart: bool) {
        if self.0.terminating.get() || !self.can_leave() {
            return;
        }
        if self.meeting_active() || self.meeting_draft() {
            self.window().present();
            self.go(Page::Meetings);
            self.notice(tr!("Sichere oder verwirf zuerst das Meeting."));
            return;
        }
        if restart && !self.ready_to_restart() {
            self.notice(tr!("Bitte schließe die laufende Arbeit zuerst ab."));
            return;
        }
        #[cfg(windows)]
        if restart {
            if let Err(error) = self.start_installer(true) {
                self.notice(&error);
                return;
            }
        } else if self.prefs().updates {
            let _ = self.start_installer(false);
        }
        #[cfg(target_os = "linux")]
        if restart {
            if whisperless_core::installed_linux_app().is_err() {
                self.notice(tr!("Das Update konnte nicht sicher gestartet werden."));
                return;
            }
            self.0.update.restart.set(true);
        }
        self.0.terminating.set(true);
        self.cancel_capture();
        self.clear_session_reports();
        if !self.0.downloaded.borrow().is_empty() {
            let _ = self.call(
                "cancelDownload",
                json!({"model":*self.0.downloaded.borrow()}),
            );
        }
        library::reset_session();
        self.0.audio.discard_transient();
        #[cfg(target_os = "linux")]
        desktop::shutdown();
        if let Some(a) = self.0.window.application() {
            a.quit()
        }
    }
    fn watch_theme(&self) {
        let settings = gtk::Settings::default().expect("GTK");
        let weak = Rc::downgrade(&self.0);
        let handler = settings.connect_notify_local(None, move |_, property| {
            if matches!(
                property.name(),
                "gtk-theme-name"
                    | "gtk-interface-color-scheme"
                    | "gtk-application-prefer-dark-theme"
            ) && let Some(state) = weak.upgrade()
                && state.prefs.borrow().theme == "system"
            {
                ui::theme(&state.theme, "system");
            }
        });
        let handler = Cell::new(Some(handler));
        self.window().connect_destroy(move |_| {
            if let Some(id) = handler.take() {
                settings.disconnect(id);
            }
        });
    }
    fn watch_session(&self) {
        // A newly started Windows app may have missed the original lock event.
        #[cfg(windows)]
        {
            self.0.root.set_visible(false);
            self.check_session();
        }
        let app = self.clone();
        glib::timeout_add_local(Duration::from_secs(3), move || {
            if app.0.terminating.get() {
                return glib::ControlFlow::Break;
            }
            if !app.window().is_visible()
                && !app.busy()
                && !app.prefs().detect_meetings
                && !app.0.issue_badge.get_visible()
                && app.0.audio.live_recovery.borrow().is_none()
                && app.0.audio.newest_draft().is_none()
                && !app.locked()
            {
                // A background login can precede Remote Desktop Services.
                // Retry just the subscription, even before the first shortcut.
                #[cfg(windows)]
                instance::watch_session();
                return glib::ControlFlow::Continue;
            }
            if !app.0.checking_session.get() {
                app.check_session();
            }
            glib::ControlFlow::Continue
        });
    }

    fn check_session(&self) {
        if self.0.checking_session.replace(true) {
            self.0.recheck_session.set(true);
            return;
        }
        let app = self.clone();
        work_raw(audio::session_status, move |result| {
            app.0.checking_session.set(false);
            if app.0.terminating.get() {
                return;
            }
            // A desktop notification supersedes a query already in flight.
            if app.0.recheck_session.replace(false) {
                app.check_session();
                return;
            }
            #[cfg(windows)]
            if instance::revocation_pending() {
                return;
            }
            let unknown =
                result.is_err() && app.0.observed_session.borrow().is_none() && !app.locked();
            if app.0.session_unknown.replace(unknown) != unknown {
                app.refresh_status();
            }
            let session = result.ok().flatten();
            let changed = app
                .0
                .observed_session
                .borrow()
                .as_ref()
                .is_some_and(|previous| {
                    session.as_ref().is_some_and(|current| previous != current)
                });
            if changed || (session.is_none() && !unknown) {
                app.suspend_session();
            }
            if app.0.observed_session.borrow().as_ref() != session.as_ref() {
                app.0.observed_session.replace(session.clone());
            }
            if session.is_some() {
                #[cfg(windows)]
                instance::watch_session();
                if app.0.locked.replace(false) {
                    // Ignore queued key edges and double-tap timeouts from the old session.
                    app.0.starting.set(Instant::now());
                    #[cfg(windows)]
                    desktop::resume_shortcuts();
                    app.refresh();
                    app.opened_release();
                }
            }
            app.0.root.set_visible(!app.locked());
            app.check_meetings(session.as_deref());
        });
    }

    fn suspend_session(&self) {
        if self.0.locked.replace(true) {
            return;
        }
        self.0.local_key.set(None);
        self.0.root.set_visible(false);
        self.0.epoch.set(self.0.epoch.get().wrapping_add(1));
        self.disarm();
        self.cancel_capture();
        self.clear_session_reports();
        self.0.audio.clear_drafts();
        self.0.audio.clear_probe();
        if self.0.page.get() == Page::Home {
            clear(&self.0.content);
        }
        self.0.message.set_visible(false);
        library::reset_session();
        // GtkAlertDialog windows are transient and need not be in Application.windows().
        for widget in gtk::Window::list_toplevels() {
            if let Ok(window) = widget.downcast::<gtk::Window>()
                && window != self.window()
                && (window.transient_for().is_some() || window.application().is_some())
            {
                window.close();
            }
        }
    }
    fn command(&self, args: &[String]) -> bool {
        if self.0.terminating.get() {
            return args == ["--quit"];
        }
        match args {
            [] => {
                if !self.window().is_visible()
                    && self.0.audio.newest_draft().is_some()
                    && !self.busy()
                {
                    self.go(Page::Home);
                }
                self.window().present()
            }
            [flag] if flag == "--background" => {}
            [flag] if flag == "--quit" => self.quit(),
            [flag] if flag == "--cancel" => self.cancel_capture(),
            [flag] if flag == "--note" => {
                library::new_note();
                self.go(Page::Notes);
                self.window().present()
            }
            [flag] if flag == "--meetings" => {
                self.go(Page::Meetings);
                self.window().present()
            }
            [flag, mode]
                if matches!(flag.as_str(), "--press" | "--release" | "--toggle")
                    && MODES.iter().any(|m| m.0 == mode) =>
            {
                self.shortcut(flag, mode)
            }
            _ => return false,
        }
        true
    }
}

fn main() -> glib::ExitCode {
    i18n::set("system", &glib::language_names());
    let args: Vec<_> = std::env::args().skip(1).collect();
    #[cfg(target_os = "linux")]
    if args == ["--install-verified-linux-update"] {
        return match whisperless_core::receive_linux_update() {
            Ok(()) => glib::ExitCode::SUCCESS,
            Err(e) => {
                eprintln!("{}", i18n::error(e));
                glib::ExitCode::FAILURE
            }
        };
    }
    if args == ["--version"] {
        println!("Spokello {} · GTK 4", whisperless_core::display_version());
        return glib::ExitCode::SUCCESS;
    }
    if args == ["--help"] {
        #[cfg(windows)]
        println!("Spokello [--background | --quit | --note | --meetings | --cancel]");
        #[cfg(not(windows))]
        println!(
            "spokello [--background | --quit | --note | --meetings | --cancel | --press MODE | --release MODE | --toggle MODE]"
        );
        return glib::ExitCode::SUCCESS;
    }
    #[cfg(target_os = "linux")]
    {
        // SAFETY: before GTK and threads. The desktop must never create root-owned user data.
        if unsafe { libc::geteuid() } == 0 {
            eprintln!("{}", tr!("Bitte Spokello als normaler Benutzer starten."));
            return glib::ExitCode::FAILURE;
        }
        unsafe {
            libc::umask(0o077);
        }
    }
    #[cfg(windows)]
    let _instance = match instance::enter(&args) {
        Ok(Some(handle)) => handle,
        Ok(None) => return glib::ExitCode::SUCCESS,
        Err(()) => return glib::ExitCode::FAILURE,
    };
    glib::set_application_name("Spokello");
    let gtk_app = gtk::Application::builder()
        .application_id(ID)
        .flags(gio::ApplicationFlags::HANDLES_COMMAND_LINE)
        .build();
    let state = Rc::new(RefCell::<Option<App>>::new(None));
    let command_state = state.clone();
    gtk_app.connect_command_line(move |a, cmd| {
        let args = cmd
            .arguments()
            .iter()
            .skip(1)
            .map(|x| x.to_string_lossy().into_owned())
            .collect::<Vec<_>>();
        if command_state.borrow().is_none() {
            if matches!(
                args.first().map(String::as_str),
                Some("--quit" | "--cancel" | "--release")
            ) {
                return glib::ExitCode::SUCCESS;
            }
            match App::new(a) {
                Ok(app) => {
                    #[cfg(windows)]
                    if !instance::listen(&app) {
                        app.notice(tr!(
                            "Windows konnte die Weiterleitung an dieses Fenster nicht einrichten."
                        ));
                        app.window().present();
                    }
                    command_state.replace(Some(app));
                }
                Err(e) => {
                    let window = gtk::ApplicationWindow::builder()
                        .application(a)
                        .title("Spokello")
                        .default_width(460)
                        .build();
                    let box_ = column(15);
                    pad(&box_, 22, 24);
                    box_.append(&heading(tr!("Spokello kann nicht starten")));
                    box_.append(&label(&i18n::error(e)));
                    let weak = window.downgrade();
                    box_.append(&button(tr!("Schließen"), move || {
                        if let Some(w) = weak.upgrade() {
                            w.close()
                        }
                    }));
                    crate::ui::window_content(&window, &box_);
                    window.present();
                    return glib::ExitCode::FAILURE;
                }
            }
        }
        if let Some(app) = command_state.borrow().as_ref()
            && app.command(&args)
        {
            glib::ExitCode::SUCCESS
        } else {
            eprintln!("{}", tr!("Unbekannter Aufruf. Hilfe mit --help."));
            glib::ExitCode::FAILURE
        }
    });
    let app_state = state.clone();
    gtk_app.connect_activate(move |_| {
        if let Some(app) = app_state.borrow().as_ref() {
            app.window().present()
        }
    });
    #[cfg(target_os = "linux")]
    let after_shutdown = state.clone();
    gtk_app.connect_shutdown(move |_| {
        #[cfg(windows)]
        instance::stop();
        if let Some(app) = state.borrow().as_ref() {
            app.cancel_capture();
            let _ = app.can_leave();
        }
    });
    let status = gtk_app.run();
    #[cfg(target_os = "linux")]
    if status == glib::ExitCode::SUCCESS
        && after_shutdown
            .borrow()
            .as_ref()
            .is_some_and(|app| app.0.update.restart.get())
    {
        // Replace this process only after GTK has released the single-instance bus name.
        use std::os::unix::process::CommandExt;
        if let Ok(program) = whisperless_core::installed_linux_app() {
            let _ = std::process::Command::new(program).current_dir("/").exec();
        }
        eprintln!("{}", tr!("Update installiert. Öffne Spokello erneut."));
        return glib::ExitCode::FAILURE;
    }
    status
}
