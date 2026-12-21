use super::*;
use std::time::SystemTime;

mod inspection;
use inspection::{Inspection, Reading};

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub(super) struct Conference {
    pub(super) id: &'static str,
    name: &'static str,
    glyph: &'static str,
}
const APPS: [Conference; 5] = [
    Conference {
        id: "zoom",
        name: "Zoom",
        glyph: "Z",
    },
    Conference {
        id: "teams",
        name: "Teams",
        glyph: "T",
    },
    Conference {
        id: "webex",
        name: "Webex",
        glyph: "W",
    },
    Conference {
        id: "jitsi",
        name: "Jitsi",
        glyph: "J",
    },
    Conference {
        id: "gotomeeting",
        name: "GoTo Meeting",
        glyph: "G",
    },
];
fn conference(id: &str) -> Option<Conference> {
    let index = match id.to_ascii_lowercase().as_str() {
        "zoom" | "zoom-us" | "zoom-client" | "us.zoom.zoom" | "us.zoom.xos" => 0,
        "teams"
        | "teams-for-linux"
        | "ms-teams"
        | "com.microsoft.teams"
        | "com.microsoft.teams2" => 1,
        "webex" | "ciscocollabhost" | "com.cisco.webexmeetingsapp" | "cisco-webex-meetings" => 2,
        "jitsi" | "jitsi-meet" | "org.jitsi.jitsi-meet" => 3,
        "gotomeeting" | "goto" | "com.logmein.gotomeeting" => 4,
        other => {
            // Hints only. Neither messengers nor browsers are offered in the
            // one-time authorization picker, even when a helper owns the mic.
            let (id, name, glyph) = match other {
                "slack" | "com.slack.slack" => ("slack", "Slack", "S"),
                "discord" | "com.discordapp.discord" => ("discord", "Discord", "D"),
                "signal" | "signal-desktop" | "org.signal.signal" => ("signal", "Signal", "S"),
                "telegram" | "telegram-desktop" | "org.telegram.desktop" => {
                    ("telegram", "Telegram", "T")
                }
                "whatsapp" | "whatsapp.root" => ("whatsapp", "WhatsApp", "W"),
                "chrome" | "google-chrome" | "google-chrome-stable" | "com.google.chrome" => {
                    ("chrome", "Google Chrome", "C")
                }
                "msedge" | "microsoft-edge" | "microsoft-edge-stable" | "com.microsoft.edge" => {
                    ("msedge", "Microsoft Edge", "E")
                }
                "chromium" | "chromium-browser" | "org.chromium.chromium" => {
                    ("chromium", "Chromium", "C")
                }
                "firefox" | "firefox-esr" | "org.mozilla.firefox" => ("firefox", "Firefox", "F"),
                "brave" | "brave-browser" | "com.brave.browser" => ("brave", "Brave", "B"),
                "zen" | "zen-browser" | "app.zen_browser.zen" => ("zen", "Zen", "Z"),
                "opera" | "com.opera.opera" => ("opera", "Opera", "O"),
                "vivaldi" | "vivaldi-stable" | "com.vivaldi.vivaldi" => ("vivaldi", "Vivaldi", "V"),
                "librewolf" | "io.gitlab.librewolf-community" => ("librewolf", "LibreWolf", "L"),
                _ => return None,
            };
            return Some(Conference { id, name, glyph });
        }
    };
    Some(APPS[index])
}

impl Conference {
    fn browser(self) -> bool {
        matches!(
            self.id,
            "chrome"
                | "msedge"
                | "chromium"
                | "firefox"
                | "brave"
                | "zen"
                | "opera"
                | "vivaldi"
                | "librewolf"
        )
    }
}

struct Permission {
    app: Conference,
    mic: String,
    session: String,
    granted: SystemTime,
    deadline: Instant,
}
impl Permission {
    fn valid(&self, session: Option<&str>) -> bool {
        session == Some(self.session.as_str())
            && self
                .granted
                .elapsed()
                .is_ok_and(|v| v < Duration::from_secs(1800))
            && Instant::now() < self.deadline
    }
}

#[derive(Default)]
pub(super) struct MeetingState {
    grant: RefCell<Option<Permission>>,
    checking: Cell<Option<Instant>>,
    inspection: Inspection,
    last_check: Cell<Option<SystemTime>>,
    pending: Cell<Option<(Conference, u32)>>,
    seen: Cell<Option<(Conference, u32)>>,
    pub(super) source: Cell<Option<Conference>>,
    pub(super) automatic: Cell<Option<u32>>,
    pub(super) microphone: RefCell<Option<String>>,
    revision: Cell<u64>,
    loading: Cell<bool>,
    report: RefCell<Zeroizing<String>>,
    display: glib::WeakRef<gtk::Box>,
}
impl MeetingState {
    fn clear_report(&self) -> bool {
        self.revision.set(self.revision.get().wrapping_add(1));
        let changed = self.loading.replace(false) || !self.report.borrow().is_empty();
        self.report.take();
        if let Some(view) = self.display.upgrade() {
            clear(&view);
            view.set_visible(false)
        }
        changed
    }
    pub(super) fn clear(&self) {
        self.clear_report();
        self.source.set(None);
        self.automatic.set(None);
        self.microphone.take();
        self.clear_detection();
    }
    fn clear_detection(&self) {
        self.checking.set(None);
        self.inspection.clear();
        self.grant.take();
        self.pending.set(None);
        self.seen.set(None);
    }
}

impl App {
    pub(crate) fn meetings(&self) -> gtk::Box {
        let page = column(15);
        let a = &self.0.audio;
        let app = self.clone();
        let p = self.prefs().for_task(Task::Meeting);
        if self.private() && !self.meeting_active() && a.transcript.borrow().is_empty() {
            let card = panel();
            item(
                &card,
                "changes-prevent-symbolic",
                tr!("Privatmodus"),
                tr!("Für Meetings muss der Privatmodus aus sein."),
                &button(tr!("Datenschutz"), move || app.go(Page::Privacy)),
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
                        tr!("Fortsetzen")
                    } else if p.local() {
                        tr!("Lokal transkribieren")
                    } else {
                        tr!("Transkribieren")
                    };
                    let provider = preferences::provider(&p.model);
                    actions.append(&primary(caption, move || app.review_meeting(provider)));
                    if self.prefs().analyze_meetings {
                        page.append(&hint(&tr!(
                            "Danach geht das Transkript zur Analyse an {0}.",
                            preferences::provider(self.prefs().text_for(Task::Meeting))
                        )));
                    }
                }
                Phase::Listening | Phase::Starting => actions
                    .append(&primary(tr!("Aufnahme beenden"), move || {
                        app.0.audio.stop()
                    })),
                _ => (),
            }
            let app = self.clone();
            actions.append(&button(tr!("Verwerfen"), move || app.discard_meeting()));
            page.append(&actions);
            return page;
        }
        if !a.transcript.borrow().is_empty() {
            let card = panel();
            let form = column(12);
            pad(&form, 16, 14);
            let name = gtk::Entry::builder()
                .placeholder_text(tr!("Titel des Meetings"))
                .text(a.meeting_title.borrow().as_str())
                .hexpand(true)
                .build();
            name.connect_changed(move |w| {
                app.0.audio.meeting_title.replace(w.text().to_string());
            });
            let header = row(8);
            header.append(&name);
            let app = self.clone();
            let schedule = button(tr!("Termin …"), move || {
                let audio = &app.0.audio;
                library::appointment(
                    &app,
                    &app.window(),
                    &audio.meeting_title.borrow(),
                    &audio.meetings.report.borrow(),
                    &audio.transcript.borrow(),
                )
            });
            schedule.set_sensitive(!self.private());
            header.append(&schedule);
            form.append(&header);
            let note = gtk::TextView::builder()
                .vexpand(true)
                .wrap_mode(gtk::WrapMode::WordChar)
                .pixels_below_lines(5)
                .build();
            note.buffer().set_text(&a.transcript.borrow());
            let app = self.clone();
            note.buffer().connect_changed(move |b| {
                let invalidated = app.0.audio.meetings.clear_report();
                if invalidated {
                    app.notice(tr!("Der Text wurde geändert. Starte die Analyse erneut."))
                }
                app.0.audio.transcript.replace(Zeroizing::new(
                    b.text(&b.start_iter(), &b.end_iter(), false).to_string(),
                ));
            });
            let view = scroll(&note);
            view.set_min_content_height(250);
            form.append(&view);
            let actions = row(8);
            let app = self.clone();
            actions.append(&primary(tr!("Als Notiz sichern"), move || {
                app.save_draft(None)
            }));
            let app = self.clone();
            actions.append(&button(tr!("Kopieren"), move || {
                app.copy(&app.0.audio.transcript.borrow())
            }));
            let app = self.clone();
            actions.append(&button(tr!("Verwerfen"), move || app.discard_meeting()));
            let app = self.clone();
            let run = button(tr!("Analysieren"), move || app.analyze_meeting(false));
            run.set_sensitive(!a.meetings.loading.get() && !self.private());
            actions.insert_child_after(&run, actions.first_child().as_ref());
            form.append(&actions);
            self.meeting_report(&form);
            card.append(&form);
            page.append(&card);
            return page;
        }
        self.meeting_controls(&page);
        self.saved_meetings(&page, 0);
        page
    }
    fn review_meeting(&self, provider: &str) {
        let serial = self.0.audio.serial.get();
        let app = self.clone();
        let send = move || {
            if app.locked() || app.private() || app.0.audio.serial.get() != serial {
                return;
            }
            app.0.audio.change(|s| {
                if s.phase == Phase::Review && s.purpose == Purpose::Meeting {
                    s.task.transcribe()
                }
            })
        };
        if provider == "Lokal" {
            send()
        } else {
            confirm(
                &self.window(),
                &tr!("Aufnahme an {0} senden?", provider),
                tr!(
                    "Nur die noch offenen Abschnitte werden übertragen. Es können Kosten entstehen."
                ),
                tr!("Senden"),
                send,
            )
        }
    }

    fn discard_meeting(&self) {
        let app = self.clone();
        let serial = self.0.audio.serial.get();
        confirm(
            &self.window(),
            tr!("Meeting verwerfen?"),
            tr!("Die temporäre Aufnahme und das ungesicherte Transkript gehen verloren."),
            tr!("Verwerfen"),
            move || {
                if serial != app.0.audio.serial.get() {
                    return;
                }
                app.0.audio.transcript.take();
                app.0.audio.meeting_title.take();
                app.0.audio.meetings.clear();
                app.cancel_capture()
            },
        )
    }
    pub(crate) fn meeting_draft(&self) -> bool {
        !self.0.audio.transcript.borrow().is_empty()
    }
}

impl App {
    fn meeting_controls(&self, page: &gtk::Box) {
        let m = &self.0.audio.meetings;
        let p = self.prefs();
        let toolbar = row(9);
        let app = self.clone();
        let enabled = switch(tr!("Anrufe erkennen"), p.detect_meetings, move |on| {
            if app.save(|p| {
                p.detect_meetings = on;
                if !on {
                    p.identify_meeting_site = false;
                }
            }) && !on
            {
                app.disarm();
            }
            app.refresh();
        });
        toolbar.append(&enabled);
        let title = label(tr!("Anrufe erkennen"));
        title.set_hexpand(true);
        title.set_wrap(false);
        toolbar.append(&title);
        let app = self.clone();
        if let Some(grant) = m.grant.borrow().as_ref() {
            toolbar.append(&button(
                &tr!("{0} · Abbrechen", grant.app.name),
                move || {
                    app.disarm();
                    app.refresh();
                },
            ));
        } else {
            toolbar.append(&button(tr!("Automatik …"), move || app.authorize_call()));
        }
        let app = self.clone();
        let monitor = gtk::Switch::new();
        monitor.set_valign(gtk::Align::Center);
        let check = monitor.clone();
        toolbar.append(&primary(tr!("Aufnehmen"), move || {
            app.confirm_meeting(check.is_active())
        }));
        toolbar.set_sensitive(!self.busy());
        page.append(&toolbar);
        if p.detect_meetings {
            #[cfg(target_os="linux")]
            page.append(&hint(tr!("Auch Browser und Messenger werden erkannt. Hinweise basieren auf Mikrofonaktivität. Tabs bleiben privat.")));
            #[cfg(windows)]
            {
                let app = self.clone();
                let title = tr!("Plattform im Browser erkennen");
                let identify = switch(title, p.identify_meeting_site, move |on| {
                    if app.save(|p| p.identify_meeting_site = on) {
                        app.refresh();
                    }
                });
                identify.set_sensitive(!self.busy());
                item(
                    page,
                    "web-browser-symbolic",
                    title,
                    tr!(
                        "Bei einem Mikrofonhinweis die Adresse der aktiven Browserseite lokal prüfen, etwa für Google Meet oder Teams. Keine Speicherung und kein automatischer Aufnahmestart."
                    ),
                    &identify,
                );
            }
        }

        let options = row(7);
        let app = self.clone();
        let id = p.speech_for(Task::Meeting);
        let model = button(
            &format!(
                "{} · {}",
                i18n::text(preferences::provider(id)),
                preferences::model_title(id)
            ),
            move || {
                app.0.task.set(Task::Meeting);
                app.go(Page::Audio);
            },
        );
        model.set_tooltip_text(Some(tr!("Erkennung und Analyse einstellen")));
        model.add_css_class("flat");
        model.add_css_class("text-action");
        options.append(&model);
        let space = column(0);
        space.set_hexpand(true);
        options.append(&space);
        monitor.update_property(&[gtk::accessible::Property::Label(tr!(
            "Systemton bei manueller Aufnahme"
        ))]);
        monitor.set_tooltip_text(Some(tr!(
            "Standardausgabe mit allen Apps. Nur für diese manuelle Aufnahme."
        )));
        let system = label(tr!("Systemton"));
        system.set_wrap(false);
        options.append(&system);
        options.append(&monitor);
        page.append(&options);
        page.append(
            &m.inspection
                .panel(p.detect_meetings, m.grant.borrow().is_some()),
        );
    }
    fn confirm_meeting(&self, system: bool) {
        let app = self.clone();
        let epoch = self.0.epoch.get();
        let text = if !system {
            tr!("Das Mikrofon wird aufgenommen. Haben alle Beteiligten zugestimmt?")
        } else if cfg!(windows) {
            tr!(
                "Aufgenommen werden das Mikrofon und die gesamte Standardausgabe, auch der Ton anderer Apps und Windows-Sitzungen. Haben alle Beteiligten zugestimmt?"
            )
        } else {
            tr!(
                "Aufgenommen werden das Mikrofon und der gesamte Ton der Standardausgabe, auch aus anderen Apps. Haben alle Beteiligten zugestimmt?"
            )
        };
        confirm(
            &self.window(),
            tr!("Aufnahme starten?"),
            text,
            tr!("Zugestimmt, aufnehmen"),
            move || {
                if epoch == app.0.epoch.get() {
                    let source = app.0.audio.meetings.seen.get().map(|(app, _)| app);
                    app.start_meeting(source, None, system)
                }
            },
        );
    }

    fn saved_meetings(&self, page: &gtk::Box, offset: usize) {
        const LIMIT: usize = 24;
        let dest = page.downgrade();
        let app = self.clone();
        let engine = self.engine();
        work(
            move || {
                engine.call(
                    "meetings",
                    json!({"brief":true,"limit":LIMIT+1,"offset":offset}),
                )
            },
            move |result| {
                let Some(page) = dest.upgrade() else { return };
                if app.locked() {
                    return;
                }
                let entries = match result {
                    Ok(data) => data,
                    Err(e) => {
                        page.append(&hint(&e));
                        return;
                    }
                };
                let list = panel();
                let Some(items) = entries.as_array() else {
                    return;
                };
                if items.is_empty() {
                    if offset == 0 {
                        page.append(&hint(tr!("Noch keine gespeicherten Meetings.")))
                    }
                    return;
                }
                for meeting in items.iter().take(LIMIT) {
                    let Some(id) = meeting["id"].as_str() else {
                        continue;
                    };
                    let conference = meeting["sourceId"].as_str().and_then(conference);
                    let r = row(11);
                    pad(&r, 14, 11);
                    if let Some(service) = conference {
                        let badge = heading(service.glyph);
                        badge.set_xalign(0.5);
                        badge.add_css_class("call-icon");
                        badge.add_css_class(service.id);
                        badge.set_tooltip_text(Some(service.name));
                        r.append(&badge);
                    } else {
                        let image = gtk::Image::from_icon_name("system-users-symbolic");
                        image.add_css_class("call-icon");
                        r.append(&image);
                    }
                    let title = column(4);
                    title.set_hexpand(true);
                    let name = label(meeting["title"].as_str().unwrap_or(tr!("Meeting")));
                    name.set_single_line_mode(true);
                    name.set_wrap(false);
                    name.set_ellipsize(gtk::pango::EllipsizeMode::End);
                    name.add_css_class("label-strong");
                    title.append(&name);
                    let date =
                        glib::DateTime::from_unix_local(meeting["createdAt"].as_i64().unwrap_or(0))
                            .ok()
                            .and_then(|at| {
                                at.format(&format!("{} · %H:%M", i18n::date_pattern())).ok()
                            })
                            .unwrap_or_default();
                    let source = conference.map_or(tr!("Meeting"), |s| s.name);
                    title.append(&hint(&format!("{source} · {date}")));
                    r.append(&title);
                    let owner = app.clone();
                    let source_id = id.to_owned();
                    let schedule = button(tr!("Termin …"), move || {
                        if owner.locked() || owner.private() || owner.busy() {
                            return;
                        }
                        let engine = owner.engine();
                        let source_id = source_id.clone();
                        let app = owner.clone();
                        let epoch = app.0.epoch.get();
                        work(
                            move || {
                                let note = engine.call("note", json!({"id":source_id}))?;
                                if note["origin"] != "meeting" {
                                    return Err(
                                        tr!("Der Termin konnte nicht erstellt werden.").into()
                                    );
                                }
                                let content = note["text"].as_str().unwrap_or_default();
                                let summary = analysis::saved_meeting_summary(content)?;
                                Ok((
                                    note["title"].as_str().unwrap_or_default().to_owned(),
                                    summary,
                                    content.to_owned(),
                                ))
                            },
                            move |result| {
                                if app.0.epoch.get() != epoch
                                    || app.locked()
                                    || app.private()
                                    || app.busy()
                                {
                                    return;
                                }
                                match result {
                                    Ok((title, summary, transcript)) => library::appointment(
                                        &app,
                                        &app.window(),
                                        &title,
                                        &summary,
                                        &transcript,
                                    ),
                                    Err(why) => {
                                        app.refresh_issue(Some("WL-CAL-01"));
                                        app.notice(&why);
                                    }
                                }
                            },
                        )
                    });
                    schedule.set_tooltip_text(Some(tr!(
                        "Kalendereintrag mit Zusammenfassung vorbereiten"
                    )));
                    r.append(&schedule);
                    for (label, analyze) in [(tr!("Öffnen"), false), (tr!("Analysieren"), true)] {
                        let app = app.clone();
                        let id = id.to_owned();
                        let action = button(label, move || {
                            if app.locked() || app.busy() {
                                return;
                            }
                            if analyze {
                                library::analyze_note(&id)
                            } else {
                                library::open_note(&id)
                            }
                            app.go(Page::Notes)
                        });
                        if !analyze {
                            action.add_css_class("flat")
                        }
                        r.append(&action)
                    }
                    if list.first_child().is_some() {
                        line(&list)
                    }
                    list.append(&r)
                }
                page.append(&list);
                if items.len() > LIMIT {
                    let more = gtk::Button::with_label(tr!("Weitere Meetings"));
                    more.set_halign(Align::Center);
                    more.connect_clicked(glib::clone!(
                        #[weak]
                        page,
                        move |b| {
                            page.remove(b);
                            app.saved_meetings(&page, offset + LIMIT)
                        }
                    ));
                    page.append(&more)
                }
            },
        )
    }

    pub(super) fn analyze_meeting(&self, automatic: bool) {
        let state = &self.0.audio.meetings;
        if self.busy()
            || !self.meeting_draft()
            || self.private()
            || self.locked()
            || state.loading.get()
        {
            return;
        }
        let p = self.prefs();
        let model = p.text_for(Task::Meeting).to_string();
        if automatic && (!p.analyze_meetings || model.is_empty()) {
            return;
        }
        let revision = state.revision.get();
        let recipient = preferences::provider(&model);
        let requires_confirmation = !automatic && !model.is_empty();
        let app = self.clone();
        let run = move || {
            let state = &app.0.audio.meetings;
            if state.revision.get() != revision
                || app.busy()
                || app.private()
                || app.locked()
                || app.prefs().text_for(Task::Meeting) != model
                || state.loading.replace(true)
            {
                return;
            }
            let text = app.0.audio.transcript.borrow().clone();
            let engine = app.engine();
            app.render_report();
            work_raw(
                move || analysis::propose(&engine, "meeting", &model, &text),
                move |result| {
                    let state = &app.0.audio.meetings;
                    if state.revision.get() != revision {
                        return;
                    }
                    state.loading.set(false);
                    if app.locked() || app.private() || !app.meeting_draft() {
                        state.clear_report();
                        return;
                    }
                    match result {
                        Ok(report) => {
                            state.report.replace(Zeroizing::new(report));
                        }
                        Err(e) => {
                            // The core's privacy refusal is an expected outcome.
                            if e != "Mögliche Zugangsdaten erkannt. Der Text bleibt auf diesem Gerät."
                            {
                                app.refresh_issue(Some("WL-TEXT-01"));
                            }
                            app.notice(&i18n::error(e));
                        }
                    }
                    app.render_report()
                },
            )
        };
        if requires_confirmation {
            confirm(
                &self.window(),
                &tr!("Transkript an {0} senden?", recipient),
                tr!("Für die Analyse können Kosten entstehen."),
                tr!("Analysieren"),
                run,
            )
        } else {
            run()
        }
    }
    fn meeting_report(&self, form: &gtk::Box) {
        let body = column(9);
        form.append(&body);
        self.0.audio.meetings.display.set(Some(&body));
        self.render_report()
    }
    fn render_report(&self) {
        let state = &self.0.audio.meetings;
        let Some(body) = state.display.upgrade() else {
            return;
        };
        clear(&body);
        body.set_visible(true);
        if state.loading.get() {
            body.append(&hint(tr!("Analyse läuft …")));
            return;
        }
        if state.report.borrow().is_empty() {
            body.set_visible(false);
            return;
        }
        line(&body);
        let text = label(&state.report.borrow());
        text.set_selectable(true);
        body.append(&text);
        let actions = row(7);
        let app = self.clone();
        actions.append(&button(tr!("Kopieren"), move || {
            app.copy(&app.0.audio.meetings.report.borrow())
        }));
        let app = self.clone();
        actions.append(&button(tr!("An Transkript anhängen"), move || {
            if app.locked() {
                return;
            }
            let a = &app.0.audio;
            let result = a.meetings.report.take();
            a.transcript.borrow_mut().push_str("\n\n");
            a.transcript.borrow_mut().push_str(&result);
            a.meetings.clear_report();
            app.refresh();
        }));
        body.append(&actions)
    }
}

impl App {
    fn meeting_notice(&self, title: &str, body: &str) {
        if let Some(application) = self.window().application() {
            let note = gio::Notification::new(title);
            note.set_body(Some(body));
            note.set_default_action("app.open-meeting");
            application.send_notification(Some("whisperless-meeting"), &note);
        }
    }

    #[cfg(windows)]
    fn browser_notice(&self, service: Conference, pid: u32) {
        let app = self.clone();
        let epoch = app.0.epoch.get();
        work(
            move || {
                let Some(browser) =
                    desktop::target().filter(|t| conference(&t.icon) == Some(service))
                else {
                    return Ok(Err(Reading::Changed));
                };
                let Ok(owner) = audio::capture_pid(browser.pid, true) else {
                    return Ok(Err(Reading::Unavailable));
                };
                if owner != Some(pid) {
                    return Ok(Err(Reading::Changed));
                }
                let platform = desktop::meeting_platform(&browser);
                // A still-active browser without an identifiable site may
                // receive a generic hint. A stale foreground sample may not.
                Ok((desktop::target().as_ref() == Some(&browser))
                    .then_some(platform)
                    .ok_or(Reading::Changed))
            },
            move |result| {
                let state = &app.0.audio.meetings;
                if state.seen.get() != Some((service, pid)) {
                    return;
                }
                if app.0.epoch.get() != epoch
                    || app.locked()
                    || app.private()
                    || app.busy()
                    || app.0.terminating.get()
                    || !app.prefs().detect_meetings
                {
                    // The asynchronous hint was never shown. Let a fresh pair
                    // of matching samples try again after navigation or work.
                    state.seen.set(None);
                    state.pending.set(None);
                    return;
                }
                let platform = match result.unwrap_or(Err(Reading::Unavailable)) {
                    Ok(platform) => platform.filter(|_| app.prefs().identify_meeting_site),
                    Err(reason) => {
                        state.seen.set(None);
                        state.pending.set(None);
                        state.inspection.record(reason);
                        return;
                    }
                };
                state.inspection.record(Reading::Platform {
                    known: platform.is_some(),
                });
                let label = platform.map_or_else(
                    || service.name.to_owned(),
                    |p| format!("{p} · {}", service.name),
                );
                app.meeting_notice(
                    &tr!("{0} nutzt das Mikrofon", label),
                    tr!("Meetings öffnen und Aufnahme vorbereiten."),
                );
            },
        );
    }

    pub(crate) fn disarm(&self) {
        self.0.audio.meetings.clear_detection();
        if let Some(app) = self.window().application() {
            app.withdraw_notification("whisperless-meeting")
        }
    }

    fn authorize_call(&self) {
        if self.locked() || self.private() || self.busy() || self.meeting_draft() {
            return;
        }
        let app = self.clone();
        let mic = self.prefs().input;
        let epoch = self.0.epoch.get();
        work(
            move || {
                let session = audio::session_id()?;
                audio::resolve_mic(&mic).map(|(id, name)| (id, name, session))
            },
            move |result| {
                if app.locked() || app.private() || app.busy() || app.0.epoch.get() != epoch {
                    return;
                }
                let (mic, device, session) = match result {
                    Ok(result) => result,
                    Err(reason) => {
                        app.notice(&reason);
                        return;
                    }
                };
                let modal = gtk::Window::builder()
                    .title(tr!("Nächsten Anruf aufnehmen"))
                    .modal(true)
                    .transient_for(&app.window())
                    .destroy_with_parent(true)
                    .default_width(440)
                    .build();
                if let Some(a) = app.window().application() {
                    modal.set_application(Some(&a))
                }
                modal.add_css_class("whisperless");
                let form = column(14);
                pad(&form, 18, 18);
                let picker = select(tr!("Meeting-App"), &APPS.map(|a| a.name), 0, |_| {});
                form.append(&picker);
                let info = label(&tr!(
                    "Einmal innerhalb von 30 Minuten, wenn die gewählte App im Vordergrund das Mikrofon nutzt. Aufgenommen wird nur „{0}“.",
                    device
                ));
                info.set_max_width_chars(48);
                form.append(&info);
                let consent = gtk::CheckButton::with_label(tr!(
                    "Alle Beteiligten haben der Aufnahme zugestimmt."
                ));
                form.append(&consent);
                let actions = row(10);
                actions.set_halign(Align::End);
                actions.append(&button(
                    tr!("Abbrechen"),
                    glib::clone!(
                        #[weak]
                        modal,
                        move || modal.close()
                    ),
                ));
                let enable = primary(
                    tr!("Einmal aktivieren"),
                    glib::clone!(
                        #[weak]
                        modal,
                        #[weak]
                        consent,
                        move || {
                            if app.locked()
                                || app.busy()
                                || app.private()
                                || epoch != app.0.epoch.get()
                                || !consent.is_active()
                            {
                                modal.close();
                                return;
                            }
                            let Some(&service) = APPS.get(picker.selected() as usize) else {
                                return;
                            };
                            modal.close();
                            let app = app.clone();
                            let mic = mic.clone();
                            let session = session.clone();
                            work(audio::session_id, move |current| {
                                if app.locked()
                                    || app.busy()
                                    || app.private()
                                    || epoch != app.0.epoch.get()
                                    || app.0.terminating.get()
                                {
                                    return;
                                }
                                if current.as_ref().ok() != Some(&session) {
                                    app.notice(tr!(
                                        "Die Sitzung ist nicht mehr aktiv. Bitte erneut freigeben."
                                    ));
                                    return;
                                }
                                if app.save(|p| p.detect_meetings = true) {
                                    let state = &app.0.audio.meetings;
                                    state.pending.set(None);
                                    state.last_check.set(Some(SystemTime::now()));
                                    state.grant.replace(Some(Permission {
                                        app: service,
                                        mic,
                                        session,
                                        granted: SystemTime::now(),
                                        deadline: Instant::now() + Duration::from_secs(1800),
                                    }));
                                    app.refresh();
                                }
                            });
                        }
                    ),
                );
                enable.set_sensitive(false);
                consent.connect_toggled(glib::clone!(
                    #[weak]
                    enable,
                    move |v| enable.set_sensitive(v.is_active())
                ));
                actions.append(&enable);
                form.append(&actions);
                crate::ui::window_content(&modal, &form);
                modal.present();
            },
        )
    }

    fn start_meeting(
        &self,
        source: Option<Conference>,
        automatic: Option<(u32, Permission)>,
        system_audio: bool,
    ) {
        if self.locked()
            || self.private()
            || self.busy()
            || self.meeting_draft()
            || self.0.terminating.get()
        {
            return;
        }
        if let Some(a) = self.window().application()
            && a.windows().iter().any(|w| w.is_visible() && w.is_modal())
        {
            return;
        }
        self.go(Page::Meetings);
        if self.0.page.get() != Page::Meetings {
            return;
        }
        self.disarm();
        // Keep an ongoing call in focus when the controls are already visible.
        if automatic.is_none() || !self.window().is_visible() || self.window().is_suspended() {
            self.window().present();
        } else {
            self.meeting_notice(
                tr!("Meeting-Aufnahme startet"),
                tr!("Zum Beenden in Spokello öffnen."),
            );
        }
        let a = &self.0.audio;
        let p = self.prefs().for_task(Task::Meeting);
        a.meetings.clear();
        a.meetings.source.set(source);
        let title = source.map_or_else(
            || tr!("Meeting").into(),
            |service| tr!("{0} · Meeting", service.name),
        );
        a.meeting_title.replace(title);
        let process = automatic.as_ref().map(|(pid, _)| *pid);
        let automatic = automatic.map(|(pid, grant)| {
            a.meetings.microphone.replace(Some(grant.mic));
            (pid, grant.session)
        });
        self.begin_audio(
            Purpose::Meeting,
            Kind::Meeting {
                request: request(&p, "raw", true, true),
                system_audio,
                automatic,
            },
        );
        if self.meeting_active() {
            a.meetings.automatic.set(process)
        }
    }

    /// Reuse the session check so a hidden window does not poll a second time.
    pub(crate) fn check_meetings(&self, session: Option<&str>) {
        let state = &self.0.audio.meetings;
        let enabled = self.0.prefs.borrow().detect_meetings && !self.0.prefs.borrow().setup;
        let current = state.automatic.get();
        if !enabled && state.grant.borrow().is_none() && current.is_none() {
            return;
        }
        let interrupted = state
            .last_check
            .replace(Some(SystemTime::now()))
            .is_some_and(|last| !last.elapsed().is_ok_and(|t| t < Duration::from_secs(12)));
        let inactive =
            !enabled || interrupted || session.is_none() || self.locked() || self.private();
        let expired = state
            .grant
            .borrow()
            .as_ref()
            .is_some_and(|p| inactive || !p.valid(session));
        if expired {
            self.disarm();
            if self.0.page.get() == Page::Meetings {
                self.refresh()
            }
        }
        if inactive {
            if state.pending.get().is_some() || state.seen.get().is_some() {
                self.disarm();
            } else {
                state.clear_detection();
            }
            if enabled && self.0.session_unknown.get() && !self.locked() && !self.private() {
                state.inspection.record(Reading::NoSession);
            }
            if current.is_some() {
                state.automatic.set(None);
                self.0.audio.stop();
                self.capture_redraw();
            }
            return;
        }
        if current.is_none() && (self.busy() || self.meeting_draft()) {
            state.pending.set(None);
            state.inspection.record(Reading::Paused);
            return;
        }
        state.inspection.refresh();
        if state.checking.get().is_some() {
            state.pending.set(None);
            return;
        }
        let app = self.clone();
        let generation = app.0.audio.serial.get();
        let granted = state.grant.borrow().as_ref().map(|p| p.granted);
        let session = session.map(String::from);
        // Opening Spokello from a notification changes the foreground app.
        // Retain the label only while the same process continues to record.
        let own_window = self.window().is_active();
        let previous = if own_window { state.seen.get() } else { None };
        // Opening the inspector must not replace the last check with Spokello itself.
        if current.is_none() && previous.is_none() && own_window {
            state.pending.set(None);
            return;
        }
        let started = Instant::now();
        state.checking.set(Some(started));
        work(
            move || Ok(detect_capture(current, previous)),
            move |result| {
                let detected = result.unwrap_or(Err(Reading::Unavailable));
                let state = &app.0.audio.meetings;
                // Ignore workers started before disarm, lock or a privacy change.
                if state.checking.get() != Some(started) {
                    return;
                }
                state.checking.set(None);
                if app.0.terminating.get() || generation != app.0.audio.serial.get() {
                    state.pending.set(None);
                    return;
                }
                if current.is_some() {
                    if state.automatic.get() == current
                        && (detected.is_err()
                            || app.locked()
                            || app.private()
                            || !app.0.prefs.borrow().detect_meetings)
                    {
                        state.automatic.set(None);
                        app.0.audio.stop();
                        app.capture_redraw();
                    }
                    return;
                }
                if app.locked()
                    || !app.0.prefs.borrow().detect_meetings
                    || app.private()
                    || app.busy()
                    || app.meeting_draft()
                    || state.grant.borrow().as_ref().map(|p| p.granted) != granted
                {
                    state.pending.set(None);
                    return;
                }
                let Ok((Some(service), pid)) = detected else {
                    if let Err(reason) = detected
                        && (previous.is_some() || !app.window().is_active())
                    {
                        state.inspection.record(reason);
                    }
                    state.pending.set(None);
                    if state.seen.take().is_some()
                        && let Some(application) = app.window().application()
                    {
                        application.withdraw_notification("whisperless-meeting");
                    }
                    return;
                };
                let already_seen = state.seen.get() == Some((service, pid));
                if previous.is_some() || app.window().is_active() {
                    if already_seen {
                        state.inspection.confirmed(service.browser());
                    } else {
                        state.inspection.record(Reading::Pending);
                    }
                    state.pending.set(None);
                    return;
                }
                // Two consecutive session samples suppress short mic probes.
                if state.pending.replace(Some((service, pid))) != Some((service, pid)) {
                    // Looking at the inspector is not the start of a new call.
                    // An authorization still needs two fresh foreground samples.
                    if already_seen {
                        state.inspection.confirmed(service.browser());
                        return;
                    }
                    state.inspection.record(Reading::Pending);
                    if state.seen.take().is_some()
                        && let Some(application) = app.window().application()
                    {
                        application.withdraw_notification("whisperless-meeting");
                    }
                    return;
                }
                state.inspection.confirmed(service.browser());
                let approved = APPS.contains(&service)
                    && state
                        .grant
                        .borrow()
                        .as_ref()
                        .is_some_and(|p| p.valid(session.as_deref()) && p.app == service);
                if approved {
                    let permission = state.grant.take();
                    if let Some(permission) = permission {
                        app.start_meeting(Some(service), Some((pid, permission)), false);
                    }
                } else if state.seen.replace(Some((service, pid))) != Some((service, pid)) {
                    #[cfg(windows)]
                    if service.browser() && app.0.prefs.borrow().identify_meeting_site {
                        app.browser_notice(service, pid);
                        return;
                    }
                    app.meeting_notice(
                        &tr!("{0} nutzt das Mikrofon", service.name),
                        tr!("Meetings öffnen und Aufnahme vorbereiten."),
                    );
                }
            },
        );
    }
}

fn detect_capture(
    current: Option<u32>,
    previous: Option<(Conference, u32)>,
) -> std::result::Result<(Option<Conference>, u32), Reading> {
    if let Some(pid) = current {
        return audio::active_capture(pid)
            .then_some((None, pid))
            .ok_or(Reading::NoInput);
    }
    let owner = |pid, browser| {
        audio::capture_pid(pid, browser)
            .map_err(|_| Reading::Unavailable)?
            .ok_or(Reading::NoInput)
    };
    if let Some((service, pid)) = previous {
        return Ok((Some(service), owner(pid, false)?));
    }
    let target = desktop::target().ok_or(Reading::NoWindow)?;
    let source = conference(target.icon.strip_suffix(".desktop").unwrap_or(&target.icon))
        .ok_or(Reading::UnknownApp)?;
    let owner = owner(target.pid, source.browser())?;
    if desktop::target().as_ref() != Some(&target) {
        return Err(Reading::Changed);
    }
    Ok((Some(source), owner))
}
