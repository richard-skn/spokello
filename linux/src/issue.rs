//! The core builds a single, fixed-field report. No error text or local file
//! enters the draft. Only the explicit GitHub button may contact another app.
use super::*;

#[derive(serde::Deserialize)]
struct Report {
    code: String,
    title: String,
    body: String,
    url: String,
}

pub(super) fn valid_code(code: &str) -> bool {
    let Some((stage, number)) = code.strip_prefix("SP-").and_then(|s| s.split_once('-')) else {
        return false;
    };
    !stage.is_empty()
        && code.len() <= 22
        && stage.bytes().all(|b| b.is_ascii_uppercase())
        && number.len() == 2
        && number.bytes().all(|b| b.is_ascii_digit())
}

impl Report {
    fn valid(&self) -> bool {
        // The browser must receive exactly the preview, including line breaks.
        let Some((title, body)) = self
            .url
            .strip_prefix("https://github.com/richard-skn/spokello/issues/new?title=")
            .and_then(|query| query.split_once("&body="))
        else {
            return false;
        };
        let matches = |input: &str, text: &str| {
            !text.is_empty()
                && input
                    .bytes()
                    .all(|b| b.is_ascii_alphanumeric() || b"-_.*+%~".contains(&b))
                && glib::Uri::unescape_string(&input.replace('+', " "), None)
                    .is_some_and(|s| s.as_bytes() == text.as_bytes())
        };
        valid_code(&self.code)
            && self.title.len() <= 92
            && self.body.len() <= 430
            && self.url.len() <= 1200
            && self.title.starts_with(&format!("[{}] ", self.code))
            && self
                .title
                .bytes()
                .all(|b| b.is_ascii_graphic() || b == b' ')
            && self
                .body
                .bytes()
                .all(|b| b.is_ascii_graphic() || matches!(b, b' ' | b'\n'))
            && matches(title, &self.title)
            && matches(body, &self.body)
    }
}

impl App {
    fn report(&self, history_code: Option<&str>) -> Option<Report> {
        if self.locked() || self.0.terminating.get() {
            return None;
        }
        // Both operations check the stored privacy mode under the same lock.
        let value = match history_code {
            Some(code) => self.call("historyIssue", json!({"code": code})),
            None => self.call("issueReport", json!({})),
        };
        let report: Report = serde_json::from_value(value.ok()?).ok()?;
        (report.valid() && history_code.is_none_or(|code| code == report.code)).then_some(report)
    }

    pub(crate) fn update_issue_badge(&self, code: Option<&str>) {
        let serial = &self.0.issue_serial;
        serial.set(serial.get().wrapping_add(1));
        let badge = &self.0.issue_badge;
        badge.set_label(tr!("Fehler melden …"));
        badge.set_visible(code.is_some());
    }

    fn can_share_issue(&self, serial: u64) -> bool {
        !self.locked()
            && !self.0.terminating.get()
            && !self.busy()
            && self.0.issue_serial.get() == serial
            && !self.private()
    }

    pub(crate) fn refresh_issue(&self, fallback: Option<&str>) {
        self.record_issue(fallback.map(|code| json!({"code":code})));
    }

    pub(crate) fn record_issue(&self, data: Option<Value>) {
        if let Some(data) = data
            && !self.locked()
            && !self.0.terminating.get()
            && self.call("recordIssue", data).is_err()
        {
            // Never attach an unrelated report to the current error.
            let _ = self.call("clearIssue", json!({}));
        }
        let report = self.report(None);
        self.update_issue_badge(report.as_ref().map(|r| r.code.as_str()));
    }

    pub(crate) fn refresh_capture_issue(&self, code: Option<&str>) {
        // A new capture clears the previous diagnostic at begin. For a failed
        // connect or finish, prefer the core's more specific provider code.
        if matches!(code, None | Some("SP-LIVE-07" | "SP-LIVE-08")) {
            self.refresh_issue(None);
            if self.0.issue_badge.get_visible() {
                return;
            }
        }
        self.refresh_issue(code.or(Some("SP-APP-01")));
    }

    pub(crate) fn clear_session_reports(&self) {
        let _ = self.call("discardLiveRecovery", json!({}));
        self.sync_live_recovery();
        let _ = self.call("clearIssue", json!({}));
        self.update_issue_badge(None);
    }

    pub(crate) fn present_issue(&self, history_code: Option<&str>) {
        if self.locked() || self.0.terminating.get() {
            return;
        }
        if self.busy() {
            self.notice(tr!("Bitte beende zuerst die laufende Aktion."));
            return;
        }
        let Some(report) = self.report(history_code) else {
            self.notice(if self.private() {
                tr!("Privatmodus ist aktiv.")
            } else {
                tr!("Noch kein Fehlerbericht vorhanden.")
            });
            return;
        };
        let serial = self.0.issue_serial.get();
        library::styles();
        let (window, panel) = library::sheet(&self.window(), tr!("Diagnosebericht"), 520);
        window.set_default_height(464);
        let detail = label(tr!(
            "Nur Fehlercode, Verarbeitungsschritt, Version und Plattform. Keine Diktate, Aufnahmen oder Systemprotokolle."
        ));
        detail.set_max_width_chars(54);
        panel.append(&detail);
        let log = format!("{}\n\n{}", report.title, report.body);
        let output = gtk::TextView::builder()
            .editable(false)
            .cursor_visible(false)
            .monospace(true)
            .wrap_mode(gtk::WrapMode::WordChar)
            .build();
        output.add_css_class("sp-editor-body");
        output.update_property(&[gtk::accessible::Property::Label(tr!("Diagnosebericht"))]);
        output.buffer().set_text(&log);
        let viewport = scroll(&output);
        viewport.set_min_content_height(124);
        panel.append(&viewport);
        let actions = row(8);
        let app = self.clone();
        let text = log.clone();
        let copy = gtk::Button::with_label(tr!("Bericht kopieren"));
        copy.connect_clicked(move |button| {
            if app.can_share_issue(serial) {
                button.clipboard().set_text(&text);
                button.set_label(tr!("Kopiert."));
            }
        });
        actions.append(&copy);
        let app = self.clone();
        actions.append(&button(
            tr!("Als Text sichern …"),
            glib::clone!(
                #[weak]
                window,
                move || {
                    if window.is_visible() && app.can_share_issue(serial) {
                        library::save_file(&app, &window, log.clone(), "txt", false);
                    }
                }
            ),
        ));
        if history_code.is_none() {
            let app = self.clone();
            let remove = button(
                tr!("Bericht löschen"),
                glib::clone!(
                    #[weak]
                    window,
                    move || {
                        // An older dialog cannot erase a more recent error.
                        if window.is_visible()
                            && app.can_share_issue(serial)
                            && app
                                .report(None)
                                .is_some_and(|current| current.code == report.code)
                        {
                            let _ = app.call("clearIssue", json!({}));
                            app.refresh_issue(None);
                        }
                        window.close();
                    }
                ),
            );
            remove.add_css_class("flat");
            remove.set_tooltip_text(Some(tr!(
            "Nur die aktuelle Vorschau löschen. Verlauf und gesicherte Dateien bleiben erhalten."
        )));
            remove.set_hexpand(true);
            remove.set_halign(gtk::Align::End);
            actions.append(&remove);
        }
        panel.append(&actions);
        let disclosure = hint(tr!(
            "Beim Öffnen erhält GitHub die angezeigten Daten über die URL. Sie können im Browserverlauf stehen. Das Issue wird erst öffentlich, wenn du es auf GitHub absendest."
        ));
        disclosure.set_max_width_chars(58);
        panel.append(&disclosure);
        let footer = row(8);
        let close = button(
            tr!("Schließen"),
            glib::clone!(
                #[weak]
                window,
                move || window.close()
            ),
        );
        close.set_hexpand(true);
        close.set_halign(gtk::Align::Start);
        footer.append(&close);
        let app = self.clone();
        footer.append(&primary(
            tr!("Auf GitHub öffnen …"),
            glib::clone!(
                #[weak]
                window,
                move || {
                    if !window.is_visible() || !app.can_share_issue(serial) {
                        return;
                    }
                    gtk::UriLauncher::new(&report.url).launch(
                        Some(&window),
                        gio::Cancellable::NONE,
                        glib::clone!(
                            #[weak]
                            window,
                            move |result| match result {
                                Ok(()) => window.close(),
                                Err(_) if window.is_visible() => gtk::AlertDialog::builder()
                                    .message(tr!("GitHub konnte nicht geöffnet werden."))
                                    .build()
                                    .show(Some(&window)),
                                _ => {}
                            }
                        ),
                    );
                }
            ),
        ));
        panel.append(&footer);
        close.grab_focus();
        window.present();
    }
}
