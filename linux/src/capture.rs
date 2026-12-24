//! A single recorder is shared between the window, the background shortcut and the meter.
use super::*;
use audio::{Event, Kind};
mod indicator;
mod meetings;
use gtk::Align;
use zeroize::Zeroizing;

#[derive(Clone, Copy, PartialEq, Eq)]
enum Purpose {
    Meter,
    Probe,
    Dictation(Destination),
    Meeting,
}

/// The destination type cannot change just because another window or note gained focus.
#[derive(Clone, Copy, PartialEq, Eq)]
enum Destination {
    Draft,
    External,
    Note,
    // A missing revision still uses the note model and never auto-copies.
    Editor(Option<u64>),
}

impl Destination {
    fn copyable(self) -> bool {
        matches!(self, Self::Draft | Self::External)
    }
}
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Phase {
    Starting,
    Listening,
    Stopping,
    Review,
    Transcribing,
    Inserting,
}
struct Active {
    task: audio::Handle,
    purpose: Purpose,
    phase: Phase,
    began: Instant,
    released: Option<Instant>,
    recorded: Option<Duration>,
    sample: f64,
    system: f64,
    partial: String,
    warning: String,
    #[cfg(target_os = "linux")]
    target: Option<desktop::Target>,
    recipient: Option<Box<audio::Insertion>>,
    target_at: Option<Instant>,
    #[cfg(target_os = "linux")]
    pending: bool,
    auto_copy: bool,
    clipboard: Option<ClipboardWatch>,
}

// Only observe changes during an external dictation. Never read clipboard contents.
struct ClipboardWatch {
    board: gtk::gdk::Clipboard,
    changed: Rc<Cell<bool>>,
    handler: glib::SignalHandlerId,
}
const DRAFT_LIFETIME: Duration = Duration::from_secs(90);

struct PendingText {
    serial: u64,
    record: String,
    expires: Instant,
    text: Zeroizing<String>,
    original: Option<Zeroizing<String>>,
    reason: String,
}

impl PendingText {
    fn available(&self, serial: u64) -> bool {
        self.serial == serial && Instant::now() < self.expires
    }
}

#[derive(Default)]
pub(super) struct Controller {
    pub(crate) live_recovery: RefCell<Option<String>>,
    pub(crate) recovery_actions: glib::WeakRef<gtk::Box>,
    pub(crate) retrying: Cell<bool>,
    session: RefCell<Option<Active>>,
    serial: Cell<u64>,
    signal: RefCell<Option<gtk::DrawingArea>>,
    note_mic: glib::WeakRef<gtk::Button>,
    editor: Cell<u64>,
    editor_changed: Cell<Option<Instant>>,
    note_route_changed: Cell<Option<Instant>>,
    #[cfg(windows)]
    hud: RefCell<Option<desktop::hud::Overlay>>,
    #[cfg(target_os = "linux")]
    hud: RefCell<Option<gtk::Window>>,
    #[cfg(target_os = "linux")]
    hud_icon: RefCell<Option<gtk::Image>>,
    level: RefCell<Option<gtk::Label>>,
    preview: RefCell<Option<gtk::Label>>,
    test: RefCell<Zeroizing<String>>,
    drafts: RefCell<Vec<PendingText>>,
    viewing: Cell<usize>,
    transcript: RefCell<Zeroizing<String>>,
    meter: RefCell<String>,
    meeting_title: RefCell<String>,
    meetings: meetings::MeetingState,
}
impl Controller {
    pub(super) fn clear_probe(&self) {
        self.test.take();
    }
    pub(super) fn active(&self) -> bool {
        self.session.borrow().is_some()
    }
    fn phase(&self, purpose: Purpose) -> Option<Phase> {
        self.session
            .borrow()
            .as_ref()
            .filter(|s| s.purpose == purpose)
            .map(|s| s.phase)
    }
    fn change(&self, f: impl FnOnce(&mut Active)) {
        if let Some(s) = self.session.borrow_mut().as_mut() {
            f(s)
        }
    }
    fn stop(&self) {
        self.stop_at(desktop::KeyEdge::capture());
    }
    fn stop_at(&self, edge: desktop::KeyEdge) {
        self.change(|s| {
            if matches!(s.phase, Phase::Starting | Phase::Listening) {
                s.released = Some(edge.at);
                s.task.stop(edge);
                #[cfg(windows)]
                if let Some(hud) = self.hud.borrow_mut().as_mut() {
                    hud.pin(edge.focus.hwnd());
                }
                #[cfg(windows)]
                instance::tray::recording(None);
                s.phase = Phase::Stopping
            }
        })
    }
    fn close(&self) {
        #[cfg(windows)]
        instance::tray::recording(None);
        self.serial.set(self.serial.get().wrapping_add(1));
        if let Some(watch) = self.session.take().and_then(|s| s.clipboard) {
            watch.board.disconnect(watch.handler);
        }
        self.meetings.automatic.set(None);
        #[cfg(windows)]
        self.hud.take();
        #[cfg(target_os = "linux")]
        if let Some(w) = self.hud.take() {
            w.destroy();
            self.hud_icon.take();
        }
        self.signal.take();
        self.level.take();
        self.preview.take();
    }
    pub(super) fn newest_draft(&self) -> Option<u64> {
        self.drafts.borrow().first().map(|draft| draft.serial)
    }
    pub(super) fn clear_drafts(&self) {
        self.drafts.borrow_mut().clear();
        self.viewing.set(0);
    }
    fn remove_draft(&self, serial: u64) -> bool {
        let mut drafts = self.drafts.borrow_mut();
        let Some(index) = drafts.iter().position(|d| d.serial == serial) else {
            return false;
        };
        drafts.remove(index);
        let current = self.viewing.get();
        self.viewing.set(if index < current {
            current - 1
        } else {
            current.min(drafts.len().saturating_sub(1))
        });
        true
    }
    pub(super) fn discard_transient(&self) {
        self.test.take();
        self.clear_drafts();
        self.transcript.take();
        self.meeting_title.take();
        self.meetings.clear();
    }
}
fn safe_to_copy(result: &Value) -> bool {
    result["sensitive"] == false
        && result["needsReview"] == false
        && ["warning", "rewriteWarning"]
            .iter()
            .all(|k| result[*k].as_str().is_none_or(str::is_empty))
}

pub(crate) fn live_recovery_allowed(settings: &Value) -> bool {
    settings["privateMode"] == false
        && settings["historyDays"]
            .as_i64()
            .is_some_and(|days| days != 0)
        && settings["audioMode"] == "off"
}

fn request(p: &Prefs, mode: &str, private: bool, test: bool) -> Value {
    let note = mode == "note";
    let text = if mode == "raw" || note {
        ""
    } else {
        p.text_for(Task::Dictation)
    };
    let recipient = if text.is_empty() {
        ""
    } else {
        text.split_once('/').map_or("openai", |(name, _)| name)
    };
    json!({"model":p.model,"mode":if note{"standard"}else{mode},"note":note,
        "live":p.model==preferences::LIVE,"liveDelay":p.live_delay,"languages":p.recognition_languages(),
        "textModel":text,"textProvider":recipient,"skipRewrite":text.is_empty(),"allowOpenAIText":recipient=="openai",
        "test":test,"privateMode":private,
        "useDictionary":!private && !test && mode != "raw","learn":false,"originalOnWarning":true})
}

// Match the Mac word boundaries without copying the entire note. Do not
// split words, affect CJK text, or change explicit spaces and punctuation.
fn join_note_words(buffer: &gtk::TextBuffer, text: &mut String) {
    fn word(c: char) -> bool {
        c < '\u{530}' && c.is_alphanumeric()
    }
    fn end(c: char) -> bool {
        word(c) || ".,!?:;…".contains(c)
    }
    let mut cursor = buffer.iter_at_offset(buffer.cursor_position());
    let after = (!cursor.is_end()).then(|| cursor.char());
    let mut right = cursor;
    let before_punctuation = after.is_some_and(|c| !word(c) && end(c))
        && (!right.forward_char() || right.char().is_whitespace());
    let before = cursor.backward_char().then(|| cursor.char());
    if (after.is_none_or(char::is_whitespace) || before_punctuation)
        && before.is_some_and(end)
        && text.chars().next().is_some_and(word)
    {
        text.insert(0, ' ');
    } else if before.is_none_or(char::is_whitespace)
        && after.is_some_and(word)
        && text.chars().next_back().is_some_and(end)
    {
        text.push(' ');
    }
}

impl App {
    pub(crate) fn sync_live_recovery(&self) {
        let audio = &self.0.audio;
        let current = self
            .call("liveRecovery", json!({}))
            .ok()
            .and_then(|v| v.as_str().map(str::to_owned));
        if audio.live_recovery.borrow().as_ref() == current.as_ref() {
            return;
        }
        if let Some(controls) = audio.recovery_actions.upgrade() {
            controls.set_visible(false);
        }
        audio.live_recovery.replace(current.clone());
        self.refresh_menu();
        let Some(id) = current else { return };
        if self.locked()
            || self.0.terminating.get()
            || self.prefs().disable_live_recovery
            || !live_recovery_allowed(&self.settings())
        {
            self.discard_live_recovery();
            return;
        }
        // The buffer stays in Rust. A timer for an older failed turn must
        // never delete the next one or keep the application alive.
        let weak = Rc::downgrade(&self.0);
        glib::timeout_add_local_once(Duration::from_secs(120), move || {
            let Some(state) = weak.upgrade() else { return };
            if state.audio.live_recovery.borrow().as_ref() == Some(&id) {
                App(state).discard_live_recovery();
            }
        });
    }

    fn forget_recovery_ui(&self) -> Option<String> {
        let id = self.0.audio.live_recovery.take()?;
        if let Some(controls) = self.0.audio.recovery_actions.upgrade() {
            controls.set_visible(false);
        }
        self.refresh_menu();
        Some(id)
    }

    pub(crate) fn discard_live_recovery(&self) {
        if let Some(id) = self.forget_recovery_ui() {
            let _ = self.call("discardLiveRecovery", json!({"id": id}));
        }
    }

    pub(super) fn audio_status(&self) -> String {
        let session = self.0.audio.session.borrow();
        let Some(s) = session.as_ref() else {
            return tr!("Bereit").into();
        };
        match s.phase {
            Phase::Starting => tr!("Mikrofon startet"),
            Phase::Listening => match s.purpose {
                Purpose::Meeting => tr!("Meeting läuft"),
                Purpose::Meter => tr!("Pegeltest"),
                _ => tr!("Hört zu"),
            },
            Phase::Stopping => tr!("Beendet Aufnahme"),
            Phase::Review => tr!("Aufnahme bereit"),
            Phase::Transcribing => tr!("Verarbeitet"),
            Phase::Inserting => tr!("Fügt ein"),
        }
        .into()
    }
    pub(super) fn meeting_active(&self) -> bool {
        self.0.audio.phase(Purpose::Meeting).is_some()
    }
    pub(super) fn cancel_capture(&self) {
        if self.meeting_active() {
            self.disarm();
        }
        if let Some(s) = self.0.audio.session.borrow().as_ref() {
            s.task.cancel()
        }
        self.0.audio.close();
        self.reset_keys();
        if !self.0.terminating.get() && !self.locked() {
            self.capture_redraw()
        }
    }
    pub(super) fn cancel_test(&self) {
        let a = &self.0.audio;
        if a.phase(Purpose::Meter).is_some() || a.phase(Purpose::Probe).is_some() {
            a.close();
            self.refresh_status();
        }
        if matches!(self.0.page.get(), Page::Setup(_)) {
            self.reset_keys()
        }
    }
    pub(crate) fn note_changed(&self) {
        let editor = &self.0.audio.editor;
        editor.set(editor.get().wrapping_add(1));
        self.0.audio.editor_changed.set(Some(Instant::now()));
    }

    pub(super) fn note_route_changed(&self) {
        self.0.audio.note_route_changed.set(Some(Instant::now()));
        self.note_changed();
    }
    pub(super) fn note_mic(&self, text: &gtk::TextView) -> gtk::Button {
        let view = text.downgrade();
        let app = self.clone();
        let button = icon_button(
            "audio-input-microphone-symbolic",
            tr!("In die Notiz diktieren"),
            move || {
                if app.0.audio.active() {
                    app.finish_dictation_at(desktop::KeyEdge::capture());
                    return;
                }
                if let Some(view) = view.upgrade() {
                    if view.buffer().has_selection() {
                        app.notice(tr!("Setze die Einfügemarke zuerst in die Notiz."));
                        return;
                    }
                    if view.grab_focus() {
                        app.begin_dictation("standard", false, true);
                    }
                }
            },
        );
        // Clicking Stop must not move the cursor out of the bound editor.
        button.set_focus_on_click(false);
        self.note_changed();
        self.0.audio.note_mic.set(Some(&button));
        self.sync_note_mic();
        button
    }
    fn sync_note_mic(&self) {
        let Some(b) = self.0.audio.note_mic.upgrade() else {
            return;
        };
        let a = &self.0.audio;
        let active = a.active();
        let title = if active {
            tr!("Diktat beenden")
        } else {
            tr!("In die Notiz diktieren")
        };
        b.set_tooltip_text(Some(title));
        b.update_property(&[gtk::accessible::Property::Label(title)]);
        b.set_icon_name(if active {
            "media-playback-stop-symbolic"
        } else {
            "audio-input-microphone-symbolic"
        });
        b.set_sensitive(!self.meeting_active() && !self.0.checking_key.get());
    }
    fn note_buffer(&self) -> Option<gtk::TextBuffer> {
        if !self.window().is_active() || self.0.page.get() != Page::Notes || self.locked() {
            return None;
        }
        let view =
            gtk::prelude::GtkWindowExt::focus(&self.window()).and_downcast::<gtk::TextView>()?;
        let buffer = view.buffer();
        (view.has_css_class("sp-editor-body")
            && view.is_editable()
            && view.is_sensitive()
            && !buffer.has_selection())
        .then_some(buffer)
    }
    fn note_revision(&self, edge: desktop::KeyEdge) -> Option<u64> {
        let a = &self.0.audio;
        // The key thread may have captured this shortcut before GTK processed
        // a click, a note switch or a cursor move. Never retarget a queued key.
        if a.editor_changed
            .get()
            .is_some_and(|changed| changed > edge.at)
        {
            return None;
        }
        self.note_buffer().map(|_| a.editor.get())
    }
    pub(super) fn begin_dictation(&self, mode: &str, probe: bool, direct: bool) {
        self.begin_dictation_at(mode, probe, direct, desktop::KeyEdge::capture());
    }
    pub(super) fn begin_dictation_at(
        &self,
        mode: &str,
        probe: bool,
        direct: bool,
        edge: desktop::KeyEdge,
    ) {
        if self.busy() {
            return;
        }
        #[cfg(windows)]
        let direct = direct && (!self.window().is_active() || edge.focus.own_window());
        // A shortcut pressed in Notes must keep the selected note model even
        // when another application takes focus before GTK handles the key.
        #[cfg(windows)]
        let own = edge.focus.own_window();
        #[cfg(target_os = "linux")]
        let own = self.window().is_active();
        // Notes and ordinary dictation can use different providers. If a
        // delayed edge straddles a route change, neither model is authorized.
        if direct
            && !probe
            && mode != "note"
            && (own || cfg!(target_os = "linux"))
            && self
                .0
                .audio
                .note_route_changed
                .get()
                .is_some_and(|at| edge.at < at)
        {
            self.reset_keys();
            self.notice(tr!(
                "Ziel vor dem Start gewechselt. Starte das Diktat erneut."
            ));
            return;
        }
        let prefs = self.prefs();
        let (purpose, task) = if probe {
            self.0.audio.test.take();
            (Purpose::Probe, Task::Dictation)
        } else if mode == "note" {
            (Purpose::Dictation(Destination::Note), Task::Note)
        } else if direct && self.0.page.get() == Page::Notes && own {
            (
                Purpose::Dictation(Destination::Editor(self.note_revision(edge))),
                Task::Note,
            )
        } else if direct && prefs.insert && !self.window().is_active() {
            (Purpose::Dictation(Destination::External), Task::Dictation)
        } else {
            (Purpose::Dictation(Destination::Draft), Task::Dictation)
        };
        let p = prefs.for_task(task);
        let settings = self.settings();
        let mut data = request(&p, mode, settings["privateMode"] != false, probe);
        if settings["privateMode"] == false && !probe && settings["reviewCorrections"] == true {
            data["originalOnWarning"] = json!(false);
        }
        if data["useDictionary"] == true {
            data["projectId"] = match purpose {
                Purpose::Dictation(Destination::Editor(Some(_))) => {
                    library::dictionary::selected(true)
                }
                Purpose::Dictation(Destination::Editor(None)) => Value::Null,
                _ => library::dictionary::selected(false),
            };
        }
        if p.model == preferences::LIVE
            && !probe
            && !p.disable_live_recovery
            && live_recovery_allowed(&settings)
        {
            data["allowRecovery"] = json!(true);
        }
        self.begin_audio(
            purpose,
            Kind::Dictation {
                request: data,
                external: (purpose == Purpose::Dictation(Destination::External)).then_some(edge),
                #[cfg(windows)]
                keep_initial: !prefs.disable_initial_field,
                outside: !self.window().is_active(),
            },
        );
    }
    pub(super) fn finish_dictation_at(&self, edge: desktop::KeyEdge) {
        let a = &self.0.audio;
        let stopping = a.session.borrow().as_ref().is_some_and(|s| {
            matches!(s.purpose, Purpose::Dictation(_) | Purpose::Probe)
                && matches!(s.phase, Phase::Starting | Phase::Listening)
        });
        if stopping {
            a.stop_at(edge);
            indicator::pulse(self, a.serial.get());
        }
    }
    fn begin_audio(&self, purpose: Purpose, kind: Kind) {
        if self.busy() || self.locked() || self.0.terminating.get() {
            return;
        }
        let prefs = self.prefs();
        let auto_copy = matches!(purpose, Purpose::Dictation(destination) if destination.copyable())
            && prefs.copy_dictations
            && !self.private();
        let input = if purpose == Purpose::Meeting {
            self.0
                .audio
                .meetings
                .microphone
                .take()
                .unwrap_or(prefs.input)
        } else {
            prefs.input
        };
        #[cfg(windows)]
        let pinned = match &kind {
            Kind::Dictation {
                external: Some(edge),
                keep_initial: true,
                ..
            } => Some(edge.focus),
            _ => None,
        };
        let (task, mut events) = match audio::start(self.engine(), input, kind) {
            Ok(h) => h,
            Err(e) => {
                self.reset_keys();
                self.refresh_issue(Some(if purpose == Purpose::Meeting {
                    "SP-MEET-01"
                } else {
                    "SP-MIC-01"
                }));
                self.explain(&i18n::error(e));
                return;
            }
        };
        let a = &self.0.audio;
        a.close();
        let clipboard = (purpose == Purpose::Dictation(Destination::External) && !self.private())
            .then(|| {
                let board = self.window().clipboard();
                let changed = Rc::new(Cell::new(false));
                let mark = changed.clone();
                let handler = board.connect_changed(move |_| mark.set(true));
                ClipboardWatch {
                    board,
                    changed,
                    handler,
                }
            });
        a.session.replace(Some(Active {
            task,
            purpose,
            phase: Phase::Starting,
            began: Instant::now(),
            released: None,
            recorded: None,
            sample: 0.,
            system: 0.,
            partial: String::new(),
            warning: String::new(),
            #[cfg(target_os = "linux")]
            target: None,
            target_at: None,
            recipient: None,
            #[cfg(target_os = "linux")]
            pending: false,
            auto_copy,
            clipboard,
        }));
        if prefs.overlay && matches!(purpose, Purpose::Dictation(_)) && !self.window().is_active() {
            self.show_hud(
                #[cfg(windows)]
                pinned,
            )
        }
        self.capture_redraw();
        let serial = a.serial.get();
        let weak = Rc::downgrade(&self.0);
        let engine = self.engine();
        glib::spawn_future_local(async move {
            while let Some(event) = events.recv().await {
                let Some(app) = weak
                    .upgrade()
                    .map(App)
                    .filter(|app| app.0.audio.serial.get() == serial && !app.locked())
                else {
                    // An error may already be queued behind a level or transcript
                    // when Escape or locking revokes this session. Consume it
                    // without touching the UI or another job's recovery.
                    if let Event::Error(_, _, Some(id)) = event {
                        let _ =
                            gio::spawn_blocking(move || audio::discard_failure(&engine, &id)).await;
                        return;
                    }
                    continue;
                };
                let finished = matches!(
                    event,
                    Event::Finished(_) | Event::Cancelled | Event::Error(..)
                );
                app.audio_event(event, serial);
                if finished {
                    return;
                }
            }
            if let Some(app) = weak.upgrade().map(App)
                && app.0.audio.serial.get() == serial
                && !app.locked()
            {
                app.audio_event(
                    Event::Error(
                        tr!("Aufnahme unterbrochen.").into(),
                        Some("SP-MIC-02"),
                        None,
                    ),
                    serial,
                );
            }
        });
    }
    pub(crate) fn capture_redraw(&self) {
        self.sync_note_mic();
        if matches!(
            self.0.page.get(),
            Page::Home
                | Page::Meetings
                | Page::Audio
                | Page::Setup(1..=3)
                | Page::Account
                | Page::Privacy
                | Page::Shortcuts
        ) {
            self.refresh()
        }
        self.refresh_status()
    }
    fn explain(&self, message: &str) {
        self.explain_on(message, "app.open-home");
    }
    fn explain_on(&self, message: &str, action: &str) {
        self.notice(message);
        if !self.window().is_active()
            && !self.locked()
            && let Some(a) = self.window().application()
        {
            let info = gio::Notification::new("Spokello");
            info.set_body(Some(message));
            info.set_default_action(action);
            a.send_notification(Some("spokello-state"), &info)
        }
    }
}
impl App {
    fn audio_event(&self, event: Event, serial: u64) {
        let a = &self.0.audio;
        // Never fetch a whole transcript from GTK for a meter sample.
        let meter_only = matches!(event, Event::Level(_) | Event::SystemLevel(_));
        #[cfg(windows)]
        if matches!(
            event,
            Event::Processing | Event::Recorded(_) | Event::Retry(_)
        ) {
            instance::tray::recording(None);
        }
        match event {
            Event::Begun => {
                // Begin evicts the previous state. Reading the core here could
                // expose a fast failure before its terminal event is accepted.
                self.forget_recovery_ui();
                self.update_issue_badge(None);
                return;
            }
            Event::Level(v) => a.change(|s| s.sample = v),
            Event::SystemLevel(v) => a.change(|s| s.system = v),
            Event::Started => {
                a.change(|s| {
                    if s.phase == Phase::Starting {
                        s.phase = Phase::Listening;
                        s.began = Instant::now()
                    }
                });
                self.refresh_status()
            }
            Event::Recipient(recipient) => {
                a.change(|s| s.recipient = Some(recipient));
                return;
            }
            Event::Processing => {
                a.change(|s| {
                    s.phase = Phase::Transcribing;
                    s.began = Instant::now();
                });
                self.capture_redraw();
                indicator::pulse(self, serial);
            }
            Event::Recorded(duration) => {
                self.disarm();
                a.meetings.automatic.set(None);
                a.change(|s| {
                    s.recorded = Some(duration);
                    s.phase = Phase::Review;
                });
                self.capture_redraw()
            }
            Event::Partial(text) => a.change(|s| s.partial = text),
            Event::Segment(text) => a.change(|s| {
                if !s.partial.is_empty() {
                    s.partial.push_str("\n\n")
                }
                s.partial.push_str(&text)
            }),
            Event::Retry(reason) => {
                self.refresh_issue(Some("SP-MEET-01"));
                a.change(|s| {
                    s.phase = Phase::Review;
                    s.warning = i18n::error(reason)
                });
                self.capture_redraw()
            }
            Event::Finished(value) => {
                if value["failureCode"].is_string() {
                    self.refresh_issue(None);
                }
                self.captured(value, serial);
                return;
            }
            Event::Cancelled => {
                self.cancel_capture();
                return;
            }
            Event::Error(e, code, _) => {
                let e = i18n::error(e);
                let dictation = a
                    .session
                    .borrow()
                    .as_ref()
                    .is_some_and(|s| matches!(s.purpose, Purpose::Dictation(_)));
                let test = a.phase(Purpose::Probe).is_some();
                if test {
                    a.test.replace(Zeroizing::new(e.clone()));
                }
                let meter = a.phase(Purpose::Meter).is_some();
                if meter {
                    a.meter.replace(e.clone());
                }
                self.cancel_capture();
                self.refresh_capture_issue(code);
                self.sync_live_recovery();
                if dictation && self.0.page.get() == Page::History {
                    self.refresh();
                }
                if !test && !meter {
                    if dictation && code.is_none() && a.live_recovery.borrow().is_some() {
                        self.explain_on(
                            &format!(
                                "{} {}",
                                e,
                                tr!("Noch 2 Minuten im Verlauf erneut versuchen.")
                            ),
                            "app.open-history",
                        );
                    } else {
                        self.explain(&e)
                    }
                }
                return;
            }
        }
        let mut target = false;
        let status = a.level.borrow().as_ref().map(|_| self.audio_status());
        a.change(|s| {
            if let (Some(label), Some(status)) = (a.level.borrow().as_ref(), status) {
                let elapsed = match s.phase {
                    Phase::Listening => Some(s.began.elapsed()),
                    Phase::Review => s.recorded,
                    _ => None,
                };
                let caption = if let Some(duration) = elapsed {
                    let secs = duration.as_secs();
                    format!("{status} · {}:{:02}", secs / 60, secs % 60)
                } else {
                    status
                };
                if label.text().as_str() != caption {
                    label.set_text(&caption);
                }
            }
            if !meter_only
                && let Some(preview) = a.preview.borrow().as_ref()
                && preview.text().as_str() != s.partial
            {
                preview.set_text(&s.partial);
                preview.set_visible(!s.partial.is_empty())
            }
            if let Some(area) = a.signal.borrow().as_ref()
                && area.is_mapped()
                && s.phase == Phase::Listening
                && (a.hud.borrow().is_none() || area.settings().is_gtk_enable_animations())
            {
                area.queue_draw()
            }
            #[cfg(target_os = "linux")]
            if s.pending {
                return;
            }
            if a.hud.borrow().is_some()
                && s.phase == Phase::Listening
                && s.target_at.is_none_or(|at| {
                    at.elapsed() > Duration::from_millis(if cfg!(windows) { 220 } else { 750 })
                })
            {
                #[cfg(target_os = "linux")]
                {
                    s.pending = true;
                }
                target = true;
                s.target_at = Some(Instant::now());
            }
            #[cfg(windows)]
            if s.phase == Phase::Listening {
                let moving = self.window().settings().is_gtk_enable_animations();
                instance::tray::recording(Some(if moving { s.sample } else { 0.5 }));
                if a.hud.borrow().is_some() && (target || moving) {
                    indicator::paint(self, s, target);
                }
            }
        });
        // The Win32 HUD already has the foreground HWND and class icon.
        // Only Linux needs a background lookup to resolve the icon theme.
        #[cfg(target_os = "linux")]
        if target {
            let app = self.clone();
            work(
                || Ok(desktop::target()),
                move |result| {
                    let target = result.unwrap_or_default();
                    let a = &app.0.audio;
                    if a.serial.get() != serial {
                        return;
                    }
                    a.change(|s| {
                        s.pending = false;
                        if s.phase == Phase::Listening && target != s.target {
                            if let Some(icon) = a.hud_icon.borrow().as_ref() {
                                let found = target.as_ref().filter(|t| {
                                    gtk::IconTheme::for_display(&icon.display()).has_icon(&t.icon)
                                });
                                icon.set_icon_name(Some(
                                    found.map_or("audio-input-microphone-symbolic", |t| {
                                        t.icon.as_str()
                                    }),
                                ));
                                icon.set_tooltip_text(target.as_ref().map(|t| t.name.as_str()));
                            }
                            s.target = target
                        }
                    })
                },
            )
        }
    }
    fn record_delivery(&self, id: &str, status: &str, timing: Option<(Instant, Option<&str>)>) {
        if self.locked() || id.is_empty() {
            return;
        }
        let mut data = json!({"id":id, "status":status});
        if let Some((released, assistant)) = timing {
            let ms = released.elapsed().as_millis();
            if ms <= 86_400_000 {
                data["waitMs"] = json!(ms);
                if let Some(name) = assistant {
                    data["app"] = json!(name);
                }
            }
        }
        if let Err(error) = self.call("recordDelivery", data) {
            self.refresh_issue(Some("SP-STORE-01"));
            self.notice(&error)
        }
        self.refresh_delivery_history();
    }
    fn captured(&self, result: Value, serial: u64) {
        let a = &self.0.audio;
        let Some(kind) = a.session.borrow().as_ref().map(|s| s.purpose) else {
            return;
        };
        let text = Zeroizing::new(result["text"].as_str().unwrap_or_default().to_owned());
        let record = result["saved"]["id"].as_str().unwrap_or_default();
        let review = result["needsReview"] == true;
        let warning = &i18n::error(
            result["warning"]
                .as_str()
                .or_else(|| result["rewriteWarning"].as_str())
                .unwrap_or_default()
                .to_owned(),
        );
        let auto_copy = a.session.borrow().as_ref().is_some_and(|s| s.auto_copy)
            && safe_to_copy(&result)
            && !self.locked()
            && !self.private()
            && self.prefs().copy_dictations
            && !text.trim().is_empty();
        if auto_copy && kind != Purpose::Dictation(Destination::External) {
            self.window().clipboard().set_text(&text);
        }
        match kind {
            Purpose::Meter => {
                a.meter.replace(
                    result["message"]
                        .as_str()
                        .unwrap_or(tr!("Mikrofon erkannt."))
                        .to_owned(),
                );
            }
            Purpose::Probe => {
                a.test.replace(text);
            }
            Purpose::Meeting => {
                a.transcript.replace(text);
            }
            Purpose::Dictation(Destination::Note)
                if !review && let Some(id) = result["saved"]["noteId"].as_str() =>
            {
                a.close();
                self.reset_keys();
                self.capture_redraw();
                if self.window().is_active() && self.can_leave() {
                    library::open_note(id);
                    self.go(Page::Notes);
                } else if self.0.page.get() != Page::Notes {
                    library::open_note(id);
                    self.refresh_delivery_history();
                }
                self.explain(tr!("Notiz gespeichert."));
                return;
            }
            Purpose::Dictation(Destination::Editor(editor))
                if !review && !text.trim().is_empty() =>
            {
                if let Some(buffer) = self
                    .note_buffer()
                    .filter(|_| editor == Some(a.editor.get()))
                {
                    let mut text = text;
                    if matches!(result["mode"].as_str(), Some("standard" | "corrected")) {
                        join_note_words(&buffer, &mut text);
                    }
                    buffer.insert_at_cursor(&text);
                    self.record_delivery(record, "note", None);
                } else {
                    self.refresh_issue(Some("SP-PASTE-01"));
                    self.keep_draft(
                        record,
                        "prepared",
                        text,
                        if warning.is_empty() {
                            tr!("Kein eindeutiges Textfeld. Du kannst das Diktat kopieren.")
                        } else {
                            warning
                        },
                    );
                }
            }
            Purpose::Dictation(Destination::External) if !review && !text.trim().is_empty() => {
                let recover = result["needsReview"] == false && result["sensitive"] == false;
                let recipient = a
                    .session
                    .borrow_mut()
                    .as_mut()
                    .and_then(|s| s.recipient.take());
                let Some(recipient) = recipient.filter(|_recipient| {
                    let prefs = self.prefs();
                    #[cfg(windows)]
                    if _recipient.keeps_initial_field() {
                        return prefs.insert && !prefs.disable_initial_field;
                    }
                    prefs.insert && !self.window().is_active()
                }) else {
                    self.missed_insertion(
                        record,
                        false,
                        text,
                        recover,
                        if warning.is_empty() {
                            tr!("Kein eindeutiges Textfeld. Du kannst das Diktat kopieren.")
                        } else {
                            warning
                        },
                    );
                    a.close();
                    self.reset_keys();
                    self.capture_redraw();
                    return;
                };
                let id = record.to_owned();
                let timing = a
                    .session
                    .borrow()
                    .as_ref()
                    .and_then(|s| s.released)
                    .filter(|_| result["saved"]["counted"] == true && result["sensitive"] == false)
                    .map(|released| (released, recipient.assistant()));
                a.change(|s| s.phase = Phase::Inserting);
                let app = self.clone();
                let caution = warning.to_string();
                let draft = Arc::new(text);
                let payload = draft.clone();
                work_raw(
                    move || recipient.insert(&payload),
                    move |result| {
                        if app.0.audio.serial.get() != serial || app.locked() {
                            return;
                        }
                        match result {
                            Ok(()) => {
                                app.record_delivery(&id, "confirmed", timing);
                                if auto_copy && app.copy_external(&draft, true) == "failed" {
                                    app.notice(tr!("Kopieren fehlgeschlagen."));
                                } else if !caution.is_empty() {
                                    app.notice(&caution)
                                }
                            }
                            Err(e) => {
                                app.missed_insertion(
                                    &id,
                                    e == desktop::UNCERTAIN,
                                    Arc::unwrap_or_clone(draft),
                                    recover,
                                    &i18n::error(e),
                                );
                            }
                        }
                        app.0.audio.close();
                        app.reset_keys();
                        app.capture_redraw()
                    },
                );
                return;
            }
            Purpose::Dictation(_) => {
                self.keep_draft(record, "prepared", text, warning);
                if review
                    && let Some(original) = result["rawText"].as_str()
                    && !original.is_empty()
                    && let Some(draft) = a.drafts.borrow_mut().first_mut()
                    && draft.serial == serial
                    && original != draft.text.as_str()
                {
                    draft.original = Some(Zeroizing::new(original.to_owned()));
                }
            }
        }
        a.close();
        self.reset_keys();
        self.capture_redraw();
        if kind == Purpose::Meeting && self.prefs().analyze_meetings {
            self.analyze_meeting(true)
        }
        if !warning.is_empty() {
            self.notice(warning)
        }
    }
    fn copy_external(&self, text: &str, allowed: bool) -> &'static str {
        if !allowed || self.locked() || self.private() || self.0.terminating.get() {
            return "skipped";
        }
        let session = self.0.audio.session.borrow();
        let Some(watch) = session.as_ref().and_then(|s| s.clipboard.as_ref()) else {
            return "skipped";
        };
        if watch.changed.get() {
            return "changed";
        }
        let content = gtk::gdk::ContentProvider::for_value(&text.to_value());
        if watch.board.set_content(Some(&content)).is_ok() {
            "copied"
        } else {
            "failed"
        }
    }

    fn missed_insertion(
        &self,
        record: &str,
        attempted: bool,
        text: Zeroizing<String>,
        recover: bool,
        reason: &str,
    ) {
        let (status, code) = if attempted {
            ("uncertain", "SP-PASTE-02")
        } else {
            ("draft", "SP-PASTE-01")
        };
        let copied = self.copy_external(&text, recover);
        self.record_issue(Some(json!({"code":code, "clipboard":copied})));
        let hint = match copied {
            "copied" if attempted => {
                tr!("Text in die Zwischenablage kopiert. Prüfe, ob er schon im Feld steht.")
            }
            "copied" => tr!("Nicht eingefügt. Text in die Zwischenablage kopiert."),
            "changed" => tr!("Zwischenablage inzwischen geändert. Diktat als Entwurf verfügbar."),
            "failed" => tr!("Kopieren fehlgeschlagen. Diktat als Entwurf verfügbar."),
            _ => reason,
        };
        self.keep_draft(record, status, text, hint);
        if copied != "skipped" {
            self.explain(hint);
        }
    }

    fn keep_draft(&self, record: &str, status: &str, text: Zeroizing<String>, reason: &str) {
        if self.locked() || text.is_empty() {
            return;
        }
        let audio = &self.0.audio;
        let serial = audio.serial.get();
        let expires = Instant::now() + DRAFT_LIFETIME;
        let mut drafts = audio.drafts.borrow_mut();
        drafts.insert(
            0,
            PendingText {
                serial,
                record: record.to_owned(),
                expires,
                text,
                original: None,
                reason: reason.into(),
            },
        );
        drafts.truncate(5);
        audio.viewing.set(0);
        drop(drafts);
        // The timer carries neither the transcript nor the reason. A new
        // dictation may be active by the time this result expires.
        let weak = Rc::downgrade(&self.0);
        glib::timeout_add_local_once(DRAFT_LIFETIME, move || {
            let Some(state) = weak.upgrade() else { return };
            let app = App(state);
            if app.0.audio.remove_draft(serial) && app.0.page.get() == Page::Home && !app.locked() {
                app.refresh();
            }
        });
        if !reason.is_empty() && self.0.page.get() != Page::Home {
            self.notice(tr!("Prüfe dein Diktat"))
        }
        self.record_delivery(record, status, None);
    }

    pub(super) fn draft_panel(&self) -> Option<gtk::Box> {
        let a = &self.0.audio;
        let drafts = a.drafts.borrow();
        let count = drafts.len();
        let index = a.viewing.get();
        let draft = drafts.get(index)?;
        let serial = draft.serial;
        let card = panel();
        let box_ = column(10);
        pad(&box_, 17, 14);
        card.append(&box_);
        let header = row(7);
        let title = heading(tr!("Dein Diktat"));
        title.set_hexpand(true);
        header.append(&title);
        if count > 1 {
            let app = self.clone();
            let previous = button(tr!("Zurück"), move || {
                app.show_draft(index.saturating_sub(1))
            });
            previous.set_sensitive(index > 0);
            header.append(&previous);
            let page = hint(&format!("{} / {count}", index + 1));
            page.set_wrap(false);
            header.append(&page);
            let app = self.clone();
            let next = button(tr!("Weiter"), move || app.show_draft(index + 1));
            next.set_sensitive(index + 1 < count);
            header.append(&next);
        }
        box_.append(&header);
        if !draft.reason.is_empty() {
            box_.append(&hint(&draft.reason))
        }
        if let Some(raw) = &draft.original {
            let comparison = library::changes::view(self, raw, &draft.text);
            let excerpts = gtk::ScrolledWindow::builder()
                .hscrollbar_policy(gtk::PolicyType::Never)
                .max_content_height(135)
                .propagate_natural_height(true)
                .child(&comparison)
                .build();
            box_.append(&excerpts);
            let app = self.clone();
            let original = row(8);
            let full = label(raw);
            full.set_selectable(true);
            full.set_max_width_chars(72);
            let area = gtk::ScrolledWindow::builder()
                .hscrollbar_policy(gtk::PolicyType::Never)
                .max_content_height(110)
                .propagate_natural_height(true)
                .child(&full)
                .build();
            let expander = gtk::Expander::new(Some(tr!("Vollständiges Original")));
            expander.set_child(Some(&area));
            expander.set_hexpand(true);
            original.append(&expander);
            original.append(&button(tr!("Original übernehmen"), move || {
                if app.locked() || app.busy() {
                    return;
                }
                {
                    let mut drafts = app.0.audio.drafts.borrow_mut();
                    let Some(current) = drafts.iter_mut().find(|d| d.available(serial)) else {
                        return;
                    };
                    let Some(raw) = current.original.take() else {
                        return;
                    };
                    current.text = raw;
                    current.reason = tr!("Original verwendet.").to_owned();
                }
                app.refresh();
            }));
            box_.append(&original);
            box_.append(&hint(tr!("Vorschlag")));
        }
        let text = label(&draft.text);
        text.set_selectable(true);
        let excerpt = gtk::ScrolledWindow::builder()
            .hscrollbar_policy(gtk::PolicyType::Never)
            .max_content_height(126)
            .propagate_natural_height(true)
            .child(&text)
            .build();
        box_.append(&excerpt);
        let actions = row(7);
        let app = self.clone();
        actions.append(&primary(tr!("Kopieren"), move || {
            if let Some(d) = app
                .0
                .audio
                .drafts
                .borrow()
                .iter()
                .find(|d| d.available(serial))
            {
                app.copy(&d.text)
            }
        }));
        let app = self.clone();
        actions.append(&button(tr!("Als Notiz"), move || {
            app.save_draft(Some(serial))
        }));
        let app = self.clone();
        actions.append(&button(tr!("Verwerfen"), move || {
            if app.0.audio.remove_draft(serial) {
                app.refresh()
            }
        }));
        let remaining = draft
            .expires
            .saturating_duration_since(Instant::now())
            .as_secs();
        if let Ok(time) = glib::DateTime::now_local()
            .and_then(|time| time.add_seconds(remaining as f64))
            .and_then(|time| time.format("%H:%M:%S"))
        {
            let expiry = hint(&tr!("Bis {0}", time));
            expiry.set_hexpand(true);
            expiry.set_wrap(false);
            expiry.set_xalign(1.0);
            actions.append(&expiry);
        }
        box_.append(&actions);
        Some(card)
    }
    fn show_draft(&self, index: usize) {
        let audio = &self.0.audio;
        if index < audio.drafts.borrow().len() && !self.locked() {
            audio.viewing.set(index);
            self.refresh();
        }
    }
    fn save_draft(&self, serial: Option<u64>) {
        if self.locked() {
            return;
        }
        let a = &self.0.audio;
        let result = if let Some(id) = serial {
            let drafts = a.drafts.borrow();
            let Some(draft) = drafts.iter().find(|d| d.available(id)) else {
                return;
            };
            let saved = library::save_note(self, "", &draft.text);
            if saved.is_ok() {
                self.record_delivery(&draft.record, "manualNote", None);
            }
            saved
        } else {
            let source = a.meetings.source.get().map(|v| v.id);
            let value = json!({
                "title": a.meeting_title.borrow().as_str(), "text": a.transcript.borrow().as_str(), "origin": "meeting", "sourceId": source
            });
            self.call("saveNote", value).and_then(|note| {
                note["id"]
                    .as_str()
                    .map(str::to_owned)
                    .ok_or_else(|| tr!("Das Meeting konnte nicht gesichert werden.").to_owned())
            })
        };
        match result {
            Ok(id) => {
                if let Some(serial) = serial {
                    a.remove_draft(serial);
                } else {
                    a.transcript.take();
                    a.meeting_title.take();
                    a.meetings.clear();
                }
                library::open_note(&id);
                self.go(Page::Notes)
            }
            Err(e) => {
                self.refresh_issue(Some("SP-STORE-01"));
                self.notice(&e);
            }
        }
    }
}
impl App {
    fn wave(&self) -> gtk::DrawingArea {
        let wave = gtk::DrawingArea::builder()
            .content_width(140)
            .content_height(35)
            .build();
        let state = Rc::downgrade(&self.0);
        let samples = RefCell::new([0f64; 19]);
        wave.set_draw_func(move |widget, cr, w, h| {
            let Some(state) = state.upgrade() else { return };
            let session = state.audio.session.borrow();
            let Some(s) = session.as_ref() else { return };
            let mut bars = samples.borrow_mut();
            let time = if widget.settings().is_gtk_enable_animations() {
                s.began.elapsed().as_secs_f64()
            } else {
                0.
            };
            let raw = s.sample.max(s.system).clamp(0., 1.).sqrt();
            let color = widget.color();
            cr.set_source_rgba(
                color.red().into(),
                color.green().into(),
                color.blue().into(),
                0.95,
            );
            let step = f64::from(w) / 19.;
            cr.set_line_cap(gtk::cairo::LineCap::Round);
            cr.set_line_width((step * 0.52).clamp(2., 5.));
            for (i, value) in bars.iter_mut().enumerate() {
                let weight = (1. - ((i as f64 - 9.) / 9.).abs()).sqrt();
                let phase = (time * 8. - i as f64 * 0.78).cos().abs();
                let height = match s.phase {
                    Phase::Listening => raw * weight * (0.55 + phase * 0.45),
                    _ => weight * (0.16 + 0.44 * phase),
                };
                *value = height.max(*value * 0.79);
                let x = step * (i as f64 + 0.5);
                let mid = f64::from(h) / 2.;
                let len = (*value * (mid - 3.)).max(0.3);
                cr.move_to(x, mid - len);
                cr.line_to(x, mid + len);
            }
            let _ = cr.stroke();
        });
        self.0.audio.signal.replace(Some(wave.clone()));
        wave
    }
    #[cfg(windows)]
    fn show_hud(&self, pinned: Option<desktop::Focus>) {
        let a = &self.0.audio;
        a.hud
            .replace(desktop::hud::Overlay::new(tr!("Spokello Diktat")));
        if let Some(start) = pinned
            && let Some(hud) = a.hud.borrow_mut().as_mut()
        {
            hud.pin(start.hwnd());
        }
        if let Some(s) = a.session.borrow().as_ref() {
            indicator::paint(self, s, true);
        }
    }
    #[cfg(target_os = "linux")]
    fn show_hud(&self) {
        if !gtk4_layer_shell::is_supported() {
            return;
        }
        let Some(app) = self.window().application() else {
            return;
        };
        let hud = gtk::Window::builder()
            .application(&app)
            .title(tr!("Spokello Diktat"))
            .focusable(false)
            .decorated(false)
            .resizable(false)
            .build();
        #[cfg(target_os = "linux")]
        {
            use gtk4_layer_shell::{Edge, KeyboardMode, Layer, LayerShell};
            hud.init_layer_shell();
            hud.set_namespace(Some("whisperless"));
            hud.set_layer(Layer::Overlay);
            hud.set_anchor(Edge::Bottom, true);
            hud.set_margin(Edge::Bottom, 24);
            hud.set_keyboard_mode(KeyboardMode::None);
            hud.set_exclusive_zone(0);
        }
        hud.add_css_class("spokello-hud");
        hud.set_default_size(164, 58);
        let pill = row(7);
        pad(&pill, 12, 4);
        let wave = indicator::bars(self);
        self.0.audio.signal.replace(Some(wave.clone()));
        pill.append(&wave);
        let icon = gtk::Image::from_icon_name("audio-input-microphone-symbolic");
        icon.set_pixel_size(24);
        icon.set_size_request(32, 32);
        icon.set_valign(Align::Center);
        pill.append(&icon);
        self.0.audio.hud_icon.replace(Some(icon));
        hud.set_child(Some(&pill));
        hud.connect_map(|w| {
            if let Some(surface) = w.surface() {
                surface.set_input_region(Some(&gtk::cairo::Region::create()));
            }
        });
        hud.set_visible(true);
        self.0.audio.hud.replace(Some(hud));
    }
    fn audio_panel(&self) -> gtk::Box {
        let body = column(8);
        body.add_css_class("recording");
        let state = row(12);
        let level = label(&self.audio_status());
        level.set_hexpand(true);
        state.append(&level);
        self.0.audio.level.replace(Some(level));
        if self.0.audio.hud.borrow().is_none() {
            if self.0.audio.phase(Purpose::Meeting) == Some(Phase::Review) {
                self.0.audio.signal.take();
                state.append(&gtk::Image::from_icon_name("audio-x-generic-symbolic"));
            } else {
                state.append(&self.wave())
            }
        }
        let app = self.clone();
        if !self.meeting_active() {
            if self.0.audio.phase(Purpose::Meter).is_none() {
                state.append(&button(tr!("Abbrechen"), move || app.cancel_capture()))
            }
            let app = self.clone();
            state.append(&button(tr!("Stoppen"), move || {
                if app.0.audio.phase(Purpose::Meter).is_some() {
                    app.0.audio.stop()
                } else {
                    app.finish_dictation_at(desktop::KeyEdge::capture())
                }
            }));
        }
        body.append(&state);
        let preview = label("");
        preview.set_visible(false);
        preview.add_css_class("preview");
        body.append(&preview);
        self.0.audio.preview.replace(Some(preview));
        body
    }
    pub(super) fn live_panel(&self) -> Option<gtk::Box> {
        if !self.0.audio.active() {
            return None;
        }
        if self.meeting_active() {
            let list = panel();
            let app = self.clone();
            item(
                &list,
                "system-users-symbolic",
                &self.audio_status(),
                "",
                &button(tr!("Zum Meeting"), move || app.go(Page::Meetings)),
            );
            return Some(list);
        }
        Some(self.audio_panel())
    }
    pub(super) fn meter_controls(&self) -> gtk::Box {
        let body = column(9);
        if self.0.audio.phase(Purpose::Meter).is_some() {
            body.append(&self.audio_panel())
        } else {
            let app = self.clone();
            let test = button(tr!("Mikrofon testen"), move || {
                app.begin_audio(Purpose::Meter, Kind::Meter)
            });
            test.set_sensitive(!self.busy());
            let card = panel();
            let status = self.0.audio.meter.borrow();
            item(
                &card,
                "audio-volume-medium-symbolic",
                tr!("Pegeltest"),
                if status.is_empty() {
                    tr!("Zwölf Sekunden, nur auf diesem Gerät.")
                } else {
                    &status
                },
                &test,
            );
            body.append(&card)
        }
        body
    }
    pub(super) fn speech_test(&self) -> gtk::Box {
        let content = column(18);
        let sample = centered(tr!(
            "„Verschiebe den Termin auf Freitag um 14 Uhr. Bitte die alte Version nicht löschen.“"
        ));
        sample.add_css_class("heading");
        sample.set_max_width_chars(46);
        content.append(&sample);
        if self.0.audio.phase(Purpose::Probe).is_some() {
            content.append(&self.audio_panel())
        } else {
            let app = self.clone();
            let b = primary(tr!("Test starten"), move || {
                app.begin_dictation("standard", true, false)
            });
            b.set_halign(Align::Center);
            content.append(&b);
            if !self.0.audio.test.borrow().is_empty() {
                let result = centered(&self.0.audio.test.borrow());
                result.add_css_class("callout");
                content.append(&result)
            }
        }
        let privacy = if self.prefs().local() {
            tr!("Die Probe bleibt auf diesem Gerät und wird nicht gespeichert.")
        } else {
            tr!(
                "Die Probe geht an den ausgewählten Anbieter. Sie bleibt außerhalb von Verlauf und Statistik."
            )
        };
        content.append(&centered(privacy));
        content
    }
}
