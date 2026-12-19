//! A single recorder is shared between the window, the background shortcut and the meter.
use super::*;
use audio::{Event, Kind};
use gtk::Align;
use std::sync::mpsc::TryRecvError;
use zeroize::Zeroizing;

#[derive(Clone, Copy, PartialEq, Eq)]
enum Purpose {
    Meter,
    Probe,
    Dictation { insert: bool, note: bool },
    Meeting,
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
    sample: f64,
    system: f64,
    partial: String,
    warning: String,
    target: Option<desktop::Target>,
    target_at: Option<Instant>,
    pending: bool,
}
#[derive(Default)]
pub(super) struct Controller {
    session: RefCell<Option<Active>>,
    serial: Cell<u64>,
    signal: RefCell<Option<gtk::DrawingArea>>,
    note_mic: glib::WeakRef<gtk::Button>,
    hud: RefCell<Option<gtk::Window>>,
    hud_icon: RefCell<Option<gtk::Image>>,
    level: RefCell<Option<gtk::Label>>,
    preview: RefCell<Option<gtk::Label>>,
    test: RefCell<Zeroizing<String>>,
    draft: RefCell<Zeroizing<String>>,
    reason: RefCell<String>,
    transcript: RefCell<Zeroizing<String>>,
    meter: RefCell<String>,
    meeting_title: RefCell<String>,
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
        self.change(|s| {
            if matches!(s.phase, Phase::Starting | Phase::Listening) {
                s.task.stop();
                s.phase = Phase::Stopping
            }
        })
    }
    fn close(&self) {
        self.serial.set(self.serial.get().wrapping_add(1));
        self.session.take();
        if let Some(w) = self.hud.take() {
            w.destroy()
        }
        self.hud_icon.take();
        self.signal.take();
        self.level.take();
        self.preview.take();
    }
    pub(super) fn discard_transient(&self) {
        self.test.take();
        self.draft.take();
        self.reason.take();
        self.transcript.take();
        self.meeting_title.take();
    }
}
fn request(p: &Prefs, mode: &str, private: bool, test: bool) -> Value {
    let note = mode == "note";
    let text = p.text();
    json!({"model":p.model,"mode":if note{"standard"}else{mode},"note":note,
        "live":p.model==preferences::LIVE,"liveDelay":p.live_delay,"languages":p.languages,
        "textModel":text,"skipRewrite":text.is_empty()||mode=="raw","allowOpenAIText":p.share_text,
        "test":test,"privateMode":private,"useDictionary":false,"learn":false,"originalOnWarning":true})
}
impl App {
    pub(super) fn audio_status(&self) -> String {
        let session = self.0.audio.session.borrow();
        let Some(s) = session.as_ref() else {
            return "Bereit".into();
        };
        match s.phase {
            Phase::Starting => "Mikrofon startet",
            Phase::Listening => match s.purpose {
                Purpose::Meeting => "Meeting läuft",
                Purpose::Meter => "Pegeltest",
                _ => "Hört zu",
            },
            Phase::Stopping => "Beendet Aufnahme",
            Phase::Review => "Aufnahme bereit",
            Phase::Transcribing => "Verarbeitet",
            Phase::Inserting => "Fügt ein",
        }
        .into()
    }
    pub(super) fn meeting_active(&self) -> bool {
        self.0.audio.phase(Purpose::Meeting).is_some()
    }
    pub(super) fn cancel_capture(&self) {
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
    pub(super) fn note_mic(&self, text: &gtk::TextView) -> gtk::Button {
        let view = text.downgrade();
        let app = self.clone();
        let button = icon_button(
            "audio-input-microphone-symbolic",
            "In die Notiz diktieren",
            move || {
                if app.0.audio.active() {
                    app.finish_dictation();
                    return;
                }
                if let Some(view) = view.upgrade() {
                    if view.buffer().has_selection() {
                        app.notice("Setze die Einfügemarke zuerst in die Notiz.");
                        return;
                    }
                    view.grab_focus();
                    app.begin_dictation("standard", false, true);
                }
            },
        );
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
            "Diktat beenden"
        } else {
            "In die Notiz diktieren"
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
    fn insert_into_note(&self, text: &str) -> bool {
        if !self.window().is_active() || self.0.page.get() != Page::Notes || self.locked() {
            return false;
        }
        let Some(view) =
            gtk::prelude::GtkWindowExt::focus(&self.window()).and_downcast::<gtk::TextView>()
        else {
            return false;
        };
        let buffer = view.buffer();
        if !view.has_css_class("wl-editor-body") || !view.is_editable() || buffer.has_selection() {
            return false;
        }
        buffer.insert_at_cursor(text);
        true
    }
    pub(super) fn begin_dictation(&self, mode: &str, probe: bool, direct: bool) {
        if self.busy() {
            return;
        }
        let p = self.prefs();
        let purpose = if probe {
            self.0.audio.test.take();
            Purpose::Probe
        } else {
            Purpose::Dictation {
                insert: direct
                    && mode != "note"
                    && (p.insert || self.0.page.get() == Page::Notes && self.window().is_active()),
                note: mode == "note",
            }
        };
        self.begin_audio(
            purpose,
            Kind::Dictation(request(&p, mode, self.private(), probe)),
        );
    }
    pub(super) fn finish_dictation(&self) {
        let a = &self.0.audio;
        if a.phase(Purpose::Meter).is_none() && !self.meeting_active() {
            a.stop()
        }
    }
    fn begin_audio(&self, purpose: Purpose, kind: Kind) {
        if self.busy() || self.locked() || self.0.terminating.get() {
            return;
        }
        let prefs = self.prefs();
        let task = match audio::start(self.engine(), prefs.input, kind) {
            Ok(h) => h,
            Err(e) => {
                self.reset_keys();
                self.explain(&e);
                return;
            }
        };
        let a = &self.0.audio;
        a.close();
        a.session.replace(Some(Active {
            task,
            purpose,
            phase: Phase::Starting,
            began: Instant::now(),
            sample: 0.,
            system: 0.,
            partial: String::new(),
            warning: String::new(),
            target: None,
            target_at: None,
            pending: false,
        }));
        if prefs.overlay
            && matches!(purpose, Purpose::Dictation { .. })
            && !self.window().is_active()
        {
            self.show_hud()
        }
        self.capture_redraw();
        let serial = a.serial.get();
        let app = self.clone();
        glib::timeout_add_local(Duration::from_millis(35), move || {
            if app.0.audio.serial.get() != serial {
                return glib::ControlFlow::Break;
            }
            app.poll_audio(serial);
            if app.0.audio.serial.get() == serial {
                glib::ControlFlow::Continue
            } else {
                glib::ControlFlow::Break
            }
        });
    }
    fn capture_redraw(&self) {
        self.sync_note_mic();
        if matches!(
            self.0.page.get(),
            Page::Home
                | Page::Meetings
                | Page::Audio
                | Page::Permissions
                | Page::Setup(1 | 3)
                | Page::Account
                | Page::Privacy
                | Page::Shortcuts
        ) {
            self.refresh()
        }
        self.refresh_status()
    }
    fn explain(&self, message: &str) {
        self.notice(message);
        if !self.window().is_active()
            && !self.locked()
            && let Some(a) = self.window().application()
        {
            let info = gio::Notification::new("Whisperless");
            info.set_body(Some(message));
            info.set_default_action("app.open-home");
            a.send_notification(Some("whisperless-state"), &info)
        }
    }
}
impl App {
    fn poll_audio(&self, serial: u64) {
        let a = &self.0.audio;
        for _ in 0..128 {
            let event = {
                let current = a.session.borrow();
                let Some(s) = current.as_ref() else { return };
                if s.phase == Phase::Inserting {
                    break;
                }
                match s.task.events.try_recv() {
                    Ok(event) => event,
                    Err(TryRecvError::Empty) => break,
                    Err(TryRecvError::Disconnected) => {
                        Event::Error("Aufnahme unterbrochen.".into())
                    }
                }
            };
            match event {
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
                Event::Processing => {
                    a.change(|s| s.phase = Phase::Transcribing);
                    self.capture_redraw()
                }
                Event::Recorded => {
                    a.change(|s| s.phase = Phase::Review);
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
                    a.change(|s| {
                        s.phase = Phase::Review;
                        s.warning = reason
                    });
                    self.capture_redraw()
                }
                Event::Finished(value) => {
                    self.captured(value, serial);
                    return;
                }
                Event::Cancelled => {
                    self.cancel_capture();
                    return;
                }
                Event::Error(e) => {
                    let test = a.phase(Purpose::Probe).is_some();
                    if test {
                        a.test.replace(Zeroizing::new(e.clone()));
                    }
                    let meter = a.phase(Purpose::Meter).is_some();
                    if meter {
                        a.meter.replace(e.clone());
                    }
                    self.cancel_capture();
                    if !test && !meter {
                        self.explain(&e)
                    }
                    return;
                }
            }
        }
        let mut target = false;
        let status = self.audio_status();
        a.change(|s| {
            if let Some(label) = a.level.borrow().as_ref() {
                let secs = s.began.elapsed().as_secs();
                label.set_text(&format!("{status} · {}:{:02}", secs / 60, secs % 60));
            }
            if let Some(preview) = a.preview.borrow().as_ref()
                && preview.text().as_str() != s.partial
            {
                preview.set_text(&s.partial)
            }
            if let Some(area) = a.signal.borrow().as_ref() {
                area.queue_draw()
            }
            if a.hud.borrow().is_some()
                && !s.pending
                && s.target_at
                    .is_none_or(|at| at.elapsed() > Duration::from_millis(750))
            {
                s.pending = true;
                target = true;
                s.target_at = Some(Instant::now());
            }
        });
        if target {
            let app = self.clone();
            work(desktop::target, move |target| {
                let a = &app.0.audio;
                if a.serial.get() != serial {
                    return;
                }
                a.change(|s| {
                    s.pending = false;
                    if target != s.target {
                        if let Some(icon) = a.hud_icon.borrow().as_ref() {
                            let found = target.as_ref().filter(|t| {
                                gtk::IconTheme::for_display(&icon.display()).has_icon(&t.icon)
                            });
                            icon.set_icon_name(Some(
                                found
                                    .map_or("audio-input-microphone-symbolic", |t| t.icon.as_str()),
                            ));
                            icon.set_tooltip_text(target.as_ref().map(|t| t.name.as_str()));
                        }
                        s.target = target
                    }
                })
            })
        }
    }
    fn captured(&self, result: Value, serial: u64) {
        let a = &self.0.audio;
        let Some(kind) = a.session.borrow().as_ref().map(|s| s.purpose) else {
            return;
        };
        let text = Zeroizing::new(result["text"].as_str().unwrap_or_default().to_owned());
        let review = result["needsReview"] == true;
        let warning = result["warning"]
            .as_str()
            .or_else(|| result["rewriteWarning"].as_str())
            .unwrap_or_default();
        match kind {
            Purpose::Meter => {
                a.meter.replace(
                    result["message"]
                        .as_str()
                        .unwrap_or("Mikrofon erkannt.")
                        .to_owned(),
                );
            }
            Purpose::Probe => {
                a.test.replace(text);
            }
            Purpose::Meeting => {
                a.transcript.replace(text);
            }
            Purpose::Dictation { note: true, .. }
                if result["saved"]["noteId"].is_string() && !review =>
            {
                self.explain("Notiz gespeichert.")
            }
            Purpose::Dictation { insert: true, .. } if !review && !text.trim().is_empty() => {
                if self.insert_into_note(&text) {
                    a.close();
                    self.reset_keys();
                    self.capture_redraw();
                    if !warning.is_empty() {
                        self.notice(warning)
                    }
                    return;
                }
                if self.window().is_active() || !self.prefs().insert {
                    a.close();
                    self.reset_keys();
                    self.capture_redraw();
                    self.keep_draft(text, warning);
                    return;
                }
                a.change(|s| s.phase = Phase::Inserting);
                let app = self.clone();
                let caution = warning.to_string();
                work(
                    move || {
                        let result = desktop::insert(&text);
                        (text, result)
                    },
                    move |(text, result)| {
                        if app.0.audio.serial.get() != serial || app.locked() {
                            return;
                        }
                        match result {
                            Ok(()) => {
                                if !caution.is_empty() {
                                    app.notice(&caution)
                                }
                            }
                            Err(e) => app.keep_draft(text, &e),
                        }
                        app.0.audio.close();
                        app.reset_keys();
                        app.capture_redraw()
                    },
                );
                return;
            }
            Purpose::Dictation { .. } => self.keep_draft(text, warning),
        }
        a.close();
        self.reset_keys();
        self.capture_redraw();
        if !warning.is_empty() {
            self.notice(warning)
        }
    }
    fn keep_draft(&self, text: Zeroizing<String>, reason: &str) {
        self.0.audio.draft.replace(text);
        self.0.audio.reason.replace(reason.into());
        if !self.window().is_active() || self.0.page.get() != Page::Home {
            self.explain("Dein Text liegt in der Übersicht zum Kopieren bereit.")
        }
    }
    pub(super) fn draft_panel(&self) -> Option<gtk::Box> {
        let a = &self.0.audio;
        if a.draft.borrow().is_empty() {
            return None;
        }
        let card = panel();
        let box_ = column(10);
        pad(&box_, 17, 14);
        card.append(&box_);
        box_.append(&heading("Dein Diktat"));
        if !a.reason.borrow().is_empty() {
            box_.append(&hint(&a.reason.borrow()))
        }
        let text = label(&a.draft.borrow());
        text.set_selectable(true);
        box_.append(&text);
        let actions = row(7);
        let app = self.clone();
        actions.append(&primary("Kopieren", move || {
            app.copy(&app.0.audio.draft.borrow())
        }));
        let app = self.clone();
        actions.append(&button("Als Notiz", move || app.save_draft(false)));
        let app = self.clone();
        actions.append(&button("Verwerfen", move || {
            app.0.audio.draft.take();
            app.refresh()
        }));
        box_.append(&actions);
        Some(card)
    }
    fn save_draft(&self, meeting: bool) {
        let a = &self.0.audio;
        let (title, draft) = if meeting {
            (a.meeting_title.borrow().clone(), &a.transcript)
        } else {
            (String::new(), &a.draft)
        };
        let result = library::save_note(self, &title, &draft.borrow());
        match result {
            Ok(id) => {
                draft.take();
                if meeting {
                    a.meeting_title.take();
                }
                library::open_note(&id);
                self.go(Page::Notes)
            }
            Err(e) => self.notice(&e),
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
            let time = s.began.elapsed().as_secs_f64();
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
    fn show_hud(&self) {
        #[cfg(target_os = "linux")]
        if !gtk4_layer_shell::is_supported() {
            return;
        }
        let Some(app) = self.window().application() else {
            return;
        };
        let hud = gtk::Window::builder()
            .application(&app)
            .title("Whisperless Diktat")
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
            hud.set_margin(Edge::Bottom, 36);
            hud.set_keyboard_mode(KeyboardMode::None);
            hud.set_exclusive_zone(0);
        }
        hud.add_css_class("whisperless-hud");
        let pill = row(12);
        pad(&pill, 15, 9);
        pill.append(&self.wave());
        let icon = gtk::Image::from_icon_name("audio-input-microphone-symbolic");
        icon.set_pixel_size(20);
        pill.append(&icon);
        self.0.audio.hud_icon.replace(Some(icon));
        hud.set_child(Some(&pill));
        hud.connect_map(|w| {
            if let Some(surface) = w.surface() {
                surface.set_input_region(Some(&gtk::cairo::Region::create()))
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
            state.append(&self.wave())
        }
        let app = self.clone();
        if !self.meeting_active() {
            if self.0.audio.phase(Purpose::Meter).is_none() {
                state.append(&button("Abbrechen", move || app.cancel_capture()))
            }
            let app = self.clone();
            state.append(&button("Beenden", move || app.0.audio.stop()));
        }
        body.append(&state);
        let preview = label("");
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
                &button("Zum Meeting", move || app.go(Page::Meetings)),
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
            let test = button("Mikrofon testen", move || {
                app.begin_audio(Purpose::Meter, Kind::Meter)
            });
            test.set_sensitive(!self.busy());
            let card = panel();
            let status = self.0.audio.meter.borrow();
            item(
                &card,
                "audio-volume-medium-symbolic",
                "Pegeltest",
                if status.is_empty() {
                    "Zwölf Sekunden, nur auf diesem Gerät."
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
        let sample = centered(
            "„Verschiebe den Termin auf Freitag um 14 Uhr. Bitte die alte Version nicht löschen.“",
        );
        sample.add_css_class("heading");
        sample.set_max_width_chars(46);
        content.append(&sample);
        if self.0.audio.phase(Purpose::Probe).is_some() {
            content.append(&self.audio_panel())
        } else {
            let app = self.clone();
            let b = primary("Test starten", move || {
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
        content.append(&centered(if self.prefs().local(){"Die Probe bleibt auf diesem Gerät und wird nicht gespeichert."}else{"Die Probe geht an den ausgewählten Anbieter. Sie bleibt außerhalb von Verlauf und Statistik."}));
        content
    }
}
impl App {
    pub(super) fn meetings(&self) -> gtk::Box {
        let page = column(15);
        page.append(&title("Meetings"));
        let a = &self.0.audio;
        let app = self.clone();
        let p = self.prefs();
        if self.private() && !self.meeting_active() && a.transcript.borrow().is_empty() {
            let card = panel();
            item(
                &card,
                "changes-prevent-symbolic",
                "Privatmodus",
                "Für Meetings muss der Privatmodus aus sein.",
                &button("Datenschutz", move || app.go(Page::Privacy)),
            );
            page.append(&card);
            return page;
        }
        if let Some(phase) = a.phase(Purpose::Meeting) {
            page.append(&self.audio_panel());
            let actions = row(9);
            match phase {
                Phase::Review => {
                    let reason = a
                        .session
                        .borrow()
                        .as_ref()
                        .map(|s| s.warning.clone())
                        .unwrap_or_default();
                    let caption = if !reason.is_empty() {
                        page.append(&label(&reason));
                        "Fortsetzen"
                    } else if p.local() {
                        "Lokal transkribieren"
                    } else {
                        "Transkribieren"
                    };
                    let provider = preferences::provider(&p.model);
                    actions.append(&primary(caption,move||{
                        let start=app.clone();let generation=app.0.audio.serial.get();
                        let send=move||if generation==start.0.audio.serial.get(){
                            start.0.audio.change(|s|if s.phase==Phase::Review&&s.purpose==Purpose::Meeting{s.task.transcribe()})
                        };
                        if provider=="Lokal"{send()}else{
                            confirm(&app.window(),&format!("Aufnahme an {provider} senden?"),"Nur die noch offenen Abschnitte werden übertragen. Es können Kosten entstehen.","Senden",send)
                        }
                    }));
                    page.append(&hint("Die Aufnahme liegt im Arbeitsspeicher. Speichere das Transkript nach der Verarbeitung als Notiz."))
                }
                Phase::Listening | Phase::Starting => {
                    actions.append(&primary("Aufnahme beenden", move || app.0.audio.stop()))
                }
                _ => (),
            }
            let app = self.clone();
            actions.append(&button("Verwerfen", move || app.discard_meeting()));
            page.append(&actions);
            return page;
        }
        if !a.transcript.borrow().is_empty() {
            let card = panel();
            let form = column(12);
            pad(&form, 16, 14);
            let name = gtk::Entry::builder()
                .placeholder_text("Titel des Meetings")
                .text(a.meeting_title.borrow().as_str())
                .build();
            name.connect_changed(move |w| {
                app.0.audio.meeting_title.replace(w.text().to_string());
            });
            form.append(&name);
            let note = gtk::TextView::builder()
                .vexpand(true)
                .wrap_mode(gtk::WrapMode::WordChar)
                .pixels_below_lines(5)
                .build();
            note.buffer().set_text(&a.transcript.borrow());
            let app = self.clone();
            note.buffer().connect_changed(move |b| {
                app.0.audio.transcript.replace(Zeroizing::new(
                    b.text(&b.start_iter(), &b.end_iter(), false).to_string(),
                ));
            });
            let view = scroll(&note);
            view.set_min_content_height(250);
            form.append(&view);
            let actions = row(8);
            let app = self.clone();
            actions.append(&primary("Als Notiz sichern", move || app.save_draft(true)));
            let app = self.clone();
            actions.append(&button("Kopieren", move || {
                app.copy(&app.0.audio.transcript.borrow())
            }));
            let app = self.clone();
            actions.append(&button("Verwerfen", move || app.discard_meeting()));
            form.append(&actions);
            card.append(&form);
            page.append(&card);
            return page;
        }
        let list = panel();
        let detected = if cfg!(windows) {
            "Zoom, Teams und andere erkannte Meeting-Apps."
        } else {
            "Bei einer erkannten Meeting-App erscheint ein Hinweis."
        };
        item(
            &list,
            "preferences-system-notifications-symbolic",
            "Anrufe erkennen",
            detected,
            &switch("Anrufe erkennen", p.detect_meetings, move |on| {
                app.save(|p| p.detect_meetings = on);
                app.0.meeting_app.take();
            }),
        );
        let app = self.clone();
        item(
            &list,
            "audio-input-microphone-symbolic",
            "Mikrofon",
            if p.input.is_empty() {
                "Systemstandard"
            } else {
                "Eigene Auswahl"
            },
            &button("Audio & Sprache", move || app.go(Page::Audio)),
        );
        let app = self.clone();
        item(
            &list,
            "network-server-symbolic",
            "Erkennung",
            if p.model == preferences::LIVE {
                "Wähle für Meetings ein Modell ohne Live-Übertragung."
            } else {
                &p.model
            },
            &button("Anbieter", move || app.go(Page::Account)),
        );
        let monitor = gtk::Switch::new();
        if cfg!(target_os = "linux") {
            monitor.update_property(&[gtk::accessible::Property::Label("Systemton aufnehmen")]);
            item(
                &list,
                "audio-volume-high-symbolic",
                "Systemton einbeziehen",
                "Alle hörbaren Apps werden zusammen mit dem Mikrofon aufgenommen.",
                &monitor,
            )
        }
        page.append(&list);
        let intro = column(12);
        intro.add_css_class("callout");
        intro.append(&heading("Bereit für dein Gespräch"));
        intro.append(&label("Hole vorher die Zustimmung aller Beteiligten ein. Die Aufnahme bleibt bis zu deiner Freigabe im Arbeitsspeicher. Höchstdauer 60 Minuten."));
        let app = self.clone();
        let start = primary("Aufnahme starten", move || {
            let p = app.prefs();
            app.0.audio.meeting_title.replace("Meeting".into());
            app.begin_audio(
                Purpose::Meeting,
                Kind::Meeting {
                    request: request(&p, "raw", true, true),
                    system_audio: monitor.is_active(),
                },
            )
        });
        start.set_sensitive(!self.busy() && p.model != preferences::LIVE);
        start.set_halign(Align::Start);
        intro.append(&start);
        page.append(&intro);
        page
    }
    fn discard_meeting(&self) {
        let app = self.clone();
        let serial = self.0.audio.serial.get();
        confirm(
            &self.window(),
            "Meeting verwerfen?",
            "Die temporäre Aufnahme und das ungesicherte Transkript gehen verloren.",
            "Verwerfen",
            move || {
                if serial != app.0.audio.serial.get() {
                    return;
                }
                app.0.audio.transcript.take();
                app.0.audio.meeting_title.take();
                app.cancel_capture()
            },
        )
    }
    pub(super) fn meeting_draft(&self) -> bool {
        !self.0.audio.transcript.borrow().is_empty()
    }
    pub(super) fn watch_meetings(&self) {
        let app = self.clone();
        let pending = Rc::new(Cell::new(false));
        glib::timeout_add_local(Duration::from_secs(7), move || {
            if app.0.terminating.get() {
                return glib::ControlFlow::Break;
            }
            if !app.locked()
                && app.prefs().detect_meetings
                && !app.busy()
                && !app.private()
                && !app.prefs().setup
                && !pending.replace(true)
            {
                let app = app.clone();
                let pending = pending.clone();
                work(desktop::target, move |target| {
                    pending.set(false);
                    if app.locked() || !app.prefs().detect_meetings || app.private() || app.busy() {
                        return;
                    }
                    let Some(target) = target else { return };
                    if is_meeting(&target.name) && *app.0.meeting_app.borrow() != target.icon {
                        app.0.meeting_app.replace(target.icon);
                        if let Some(a) = app.window().application() {
                            let note =
                                gio::Notification::new(&format!("{} ist aktiv", target.name));
                            note.set_body(Some(
                                "Öffne Meetings, um bei Bedarf eine Aufnahme zu starten.",
                            ));
                            note.set_default_action("app.open-meeting");
                            a.send_notification(Some("whisperless-meeting"), &note)
                        }
                    }
                })
            }
            glib::ControlFlow::Continue
        });
    }
}
fn is_meeting(name: &str) -> bool {
    matches!(
        name.to_ascii_lowercase().as_str(),
        "zoom"
            | "zoom-us"
            | "zoom-client"
            | "teams"
            | "teams-for-linux"
            | "ms-teams"
            | "webex"
            | "jitsi-meet"
            | "jitsi"
            | "chime"
            | "gotomeeting"
    )
}
