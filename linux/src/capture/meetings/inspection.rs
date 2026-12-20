use super::*;

/// A recent foreground check survives switching back to Spokello. Never
/// retain the process, window, site or an error string in this view.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Reading {
    NoSession,
    NoWindow,
    UnknownApp,
    Unavailable,
    NoInput,
    Changed,
    Paused,
    Pending,
    Detected {
        browser: bool,
    },
    #[cfg(windows)]
    Platform {
        known: bool,
    },
}

impl Reading {
    fn explanation(self) -> &'static str {
        match self {
            Self::NoSession => {
                tr!("Die Sitzung war nicht erkennbar. Prüfe sie und wechsle erneut zur Anruf-App.")
            }
            Self::NoWindow => {
                tr!("Das aktive Fenster war nicht erkennbar. Wechsle direkt ins Anruffenster.")
            }
            Self::UnknownApp => tr!(
                "Die zuletzt aktive App ist keine bekannte Anruf-App. Öffne das Gespräch im Browser oder bereite die Aufnahme manuell vor."
            ),
            #[cfg(windows)]
            Self::Unavailable => tr!(
                "Windows liefert keinen verlässlichen Audiostatus. Prüfe die Mikrofoneinstellungen."
            ),
            #[cfg(not(windows))]
            Self::Unavailable => {
                tr!("Die Mikrofone sind nicht erreichbar. Prüfe PipeWire und pw-dump.")
            }
            Self::NoInput => tr!(
                "Anruf-App erkannt, aber kein aktives Mikrofon zugeordnet. Prüfe die Mikrofonfreigabe in der App oder im Browser."
            ),
            Self::Changed => tr!(
                "Das aktive Fenster oder das Mikrofonsignal hat gewechselt. Lass das Gespräch im Vordergrund."
            ),
            Self::Paused => tr!(
                "Die Erkennung pausierte während eines anderen Vorgangs. Prüfe den Anruf danach erneut."
            ),
            Self::Pending => tr!(
                "Erstes Mikrofonsignal erkannt. Lass den Anruf für eine zweite Prüfung im Vordergrund."
            ),
            Self::Detected { browser: true } => tr!(
                "Der Browser nutzte bei beiden Prüfungen das Mikrofon. Browseraufnahmen startest du manuell."
            ),
            Self::Detected { browser: false } => tr!(
                "Die Anruf-App nutzte bei beiden Prüfungen das Mikrofon. Fehlt der Hinweis, prüfe die Systembenachrichtigungen."
            ),
            #[cfg(windows)]
            Self::Platform { known: true } => {
                tr!(
                    "Browser, Mikrofon und Meeting-Plattform erkannt. Fehlt der Hinweis, prüfe die Systembenachrichtigungen."
                )
            }
            #[cfg(windows)]
            Self::Platform { known: false } => tr!(
                "Browser und Mikrofon erkannt. Die Plattform ließ sich nicht eindeutig zuordnen."
            ),
        }
    }
}

#[derive(Default)]
pub(super) struct Inspection {
    last: Cell<Option<(Instant, Reading)>>,
    view: glib::WeakRef<gtk::Label>,
}

impl Inspection {
    pub(super) fn panel(&self, enabled: bool, automatic: bool) -> gtk::Expander {
        let panel = gtk::Expander::new(Some(tr!("Anruferkennung prüfen")));
        let body = column(7);
        body.set_margin_top(8);
        if automatic {
            body.append(&label(tr!(
                "Eine automatische Aufnahme ist freigegeben. Deaktiviere sie vor einem Test."
            )));
        } else if !enabled {
            body.append(&label(tr!(
                "Die Erkennung ist aus. Aktiviere oben „Anrufe erkennen“."
            )));
        } else {
            let status = label("");
            self.view.set(Some(&status));
            self.refresh();
            body.append(&status);
            body.append(&hint(tr!("Wechsle für etwa acht Sekunden zum Gespräch und kehre dann hierher zurück. Die Prüfung selbst startet keine Aufnahme.")));
        }
        panel.set_child(Some(&body));
        panel
    }

    pub(super) fn clear(&self) {
        self.last.set(None);
        self.refresh();
    }

    pub(super) fn record(&self, reading: Reading) {
        self.last.set(Some((Instant::now(), reading)));
        self.refresh();
    }

    pub(super) fn confirmed(&self, browser: bool) {
        // A repeated microphone check says nothing about the current page.
        #[cfg(windows)]
        if browser && matches!(self.last.get(), Some((_, Reading::Platform { .. }))) {
            return;
        }
        self.record(Reading::Detected { browser });
    }

    pub(super) fn refresh(&self) {
        if self
            .last
            .get()
            .is_some_and(|(at, _)| at.elapsed() >= Duration::from_secs(30))
        {
            self.last.set(None);
        }
        let Some(view) = self.view.upgrade() else {
            return;
        };
        let message = self.last.get().map_or_else(
            || tr!("Noch keine aktuelle Prüfung einer anderen App."),
            |(_, reading)| reading.explanation(),
        );
        if view.text().as_str() != message {
            view.set_text(message);
        }
    }
}
