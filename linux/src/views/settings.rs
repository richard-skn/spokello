use super::*;
mod typing;

impl App {
    fn devices(&self) {
        if self.0.device_query.replace(true) {
            return;
        }
        let app = self.clone();
        work(audio::devices, move |result| {
            app.0.device_query.set(false);
            match result {
                Ok(rows) => {
                    app.0.devices.replace(rows);
                    app.0
                        .input_error
                        .replace(if app.0.devices.borrow().is_empty() {
                            tr!("Kein Aufnahmegerät erkannt.").into()
                        } else {
                            String::new()
                        });
                }
                Err(e) => {
                    app.0.devices.take();
                    app.0.input_error.replace(e);
                }
            }
            if matches!(app.0.page.get(), Page::Setup(1) | Page::Audio) && !app.busy() {
                app.refresh()
            }
        })
    }
    pub(super) fn microphone(&self) -> gtk::Box {
        if self.0.devices.borrow().is_empty() && self.0.input_error.borrow().is_empty() {
            self.devices()
        }
        let p = self.prefs();
        let card = panel();
        let mut rows = vec![(String::new(), tr!("Systemstandard").to_owned())];
        rows.extend(self.0.devices.borrow().iter().cloned());
        let mut status = self.0.input_error.borrow().clone();
        if !rows.iter().any(|(id, _)| *id == p.input) {
            rows.push((p.input.clone(), tr!("Nicht verfügbar").into()));
            status = tr!("Wähle ein verbundenes Gerät.").into()
        }
        let active = rows
            .iter()
            .position(|(id, _)| *id == p.input)
            .unwrap_or_default();
        let values = rows.iter().map(|(id, _)| id.clone()).collect::<Vec<_>>();
        let short = rows
            .iter()
            .map(|(_, name)| {
                if name.chars().count() > 35 {
                    format!("{}…", name.chars().take(34).collect::<String>())
                } else {
                    name.clone()
                }
            })
            .collect::<Vec<_>>();
        let app = self.clone();
        let input = select(
            tr!("Mikrofon"),
            &short.iter().map(String::as_str).collect::<Vec<_>>(),
            active,
            move |i| {
                if app.save(|p| p.input = values[i].clone()) {
                    app.refresh()
                }
            },
        );
        input.set_tooltip_text(Some(&rows[active].1));
        let controls = row(6);
        controls.append(&input);
        let app = self.clone();
        controls.append(&icon_button(
            "view-refresh-symbolic",
            tr!("Geräte neu laden"),
            move || app.devices(),
        ));
        item(
            &card,
            "audio-input-microphone-symbolic",
            tr!("Mikrofon"),
            if self.0.device_query.get() {
                tr!("Geräte werden gesucht …")
            } else {
                &status
            },
            &controls,
        );
        card.set_sensitive(!self.busy());
        card
    }
    pub(super) fn set_retention(&self, patch: Value, reduces: bool) {
        let app = self.clone();
        let privacy = patch["privateMode"].is_boolean();
        let pending = self.0.audio.newest_draft();
        let apply = move || {
            if app.locked() || app.busy() || app.0.terminating.get() {
                return;
            }
            // A confirmation for an older set of drafts cannot clear a newer one.
            if privacy
                && app
                    .0
                    .audio
                    .newest_draft()
                    .is_some_and(|now| Some(now) != pending)
            {
                app.refresh();
                return;
            }
            match app.call("setSettings", patch.clone()) {
                Ok(_) => {
                    if privacy {
                        crate::library::dictionary::reset();
                        app.0.audio.clear_drafts();
                        app.0.audio.clear_probe();
                    }
                    if patch["privateMode"] == true {
                        app.disarm();
                        app.clear_session_reports()
                    }
                    app.refresh()
                }
                Err(e) => {
                    app.refresh_issue(Some("SP-STORE-01"));
                    app.refresh();
                    app.notice(&e)
                }
            }
        };
        if privacy && pending.is_some() {
            self.refresh();
            confirm(
                &self.window(),
                tr!("Entwürfe verwerfen?"),
                tr!(
                    "Beim Wechsel des Privatmodus gehen die Diktatentwürfe verloren. Kopiere sie vorher oder sichere sie als Notiz."
                ),
                tr!("Verwerfen"),
                apply,
            )
        } else if reduces {
            self.refresh();
            confirm(
                &self.window(),
                tr!("Aufbewahrung verkürzen?"),
                tr!(
                    "Ältere Einträge außerhalb der neuen Frist werden jetzt gelöscht. Deine Notizen bleiben erhalten."
                ),
                tr!("Ändern"),
                apply,
            )
        } else {
            apply()
        }
    }
    fn retention(&self, name: &str, key: &'static str, settings: &Value) -> gtk::DropDown {
        let current = settings[key].as_i64().unwrap_or(0);
        let mut days = vec![0, 1, 7, 30, 90, -1];
        if !days.contains(&current) {
            days.push(current)
        }
        let names = days
            .iter()
            .map(|n| match *n {
                0 => tr!("Aus").into(),
                -1 => tr!("Unbegrenzt").into(),
                1 => tr!("Ein Tag").into(),
                n => tr!("{0} Tage", n),
            })
            .collect::<Vec<_>>();
        let app = self.clone();
        select(
            name,
            &names.iter().map(String::as_str).collect::<Vec<_>>(),
            days.iter().position(|v| *v == current).unwrap_or(0),
            move |i| {
                let shorter = days[i] != -1 && (current == -1 || days[i] < current);
                app.set_retention(json!({(key):days[i]}), shorter)
            },
        )
    }
    pub(crate) fn privacy(&self) -> gtk::Box {
        let s = self.settings();
        let page = column(15);
        let card = panel();
        let app = self.clone();
        item(
            &card,
            "changes-prevent-symbolic",
            tr!("Privatmodus"),
            tr!(
                "Keine neuen Einträge im Verlauf, keine Statistik und keine App-Anpassung. Der gewählte Anbieter bleibt aktiv."
            ),
            &switch(tr!("Privatmodus"), self.private(), move |v| {
                app.set_retention(json!({"privateMode":v}), false)
            }),
        );
        card.set_sensitive(!self.busy());
        page.append(&card);
        let list = panel();
        let app = self.clone();
        item(
            &list,
            "document-open-recent-symbolic",
            tr!("Textverlauf"),
            "",
            &self.retention(tr!("Textverlauf"), "historyDays", &s),
        );
        let modes = ["off", "failures", "all"];
        let active = modes.iter().position(|m| s["audioMode"] == *m).unwrap_or(0);
        item(
            &list,
            "audio-input-microphone-symbolic",
            tr!("Audio aufbewahren"),
            "",
            &select(
                tr!("Audio aufbewahren"),
                &[tr!("Aus"), tr!("Nur bei Fehlern"), tr!("Immer")],
                active,
                move |i| {
                    let patch = if i != 0 && app.settings()["audioDays"] == 0 {
                        json!({"audioMode":modes[i],"audioDays":1})
                    } else {
                        json!({"audioMode":modes[i]})
                    };
                    app.set_retention(patch, i < active)
                },
            ),
        );
        if active > 0 {
            item(
                &list,
                "preferences-system-time-symbolic",
                tr!("Aufbewahrung von Audio"),
                "",
                &self.retention(tr!("Aufbewahrung von Audio"), "audioDays", &s),
            )
        }
        let app = self.clone();
        item(
            &list,
            "view-list-symbolic",
            tr!("Statistik"),
            tr!(
                "Anzahl, Wörter und Dauer. Bei bestätigter Übergabe auch KI-App und Wartezeit je Verlaufseintrag."
            ),
            &switch(tr!("Statistik"), s["stats"] == true, move |v| {
                app.set_retention(json!({"stats":v}), false)
            }),
        );
        list.set_sensitive(!self.busy());
        page.append(&list);
        let app = self.clone();
        let list = panel();
        item(
            &list,
            "user-trash-symbolic",
            tr!("Statistik zurücksetzen"),
            tr!("Verlauf und Notizen bleiben erhalten."),
            &button(tr!("Zurücksetzen"), move || {
                let app = app.clone();
                confirm(
                    &app.window(),
                    tr!("Statistik endgültig zurücksetzen?"),
                    tr!("Alle bisherigen Zähler werden gelöscht."),
                    tr!("Zurücksetzen"),
                    move || match app.call("resetStats", json!({})) {
                        Ok(_) => app.notice(tr!("Statistik zurückgesetzt.")),
                        Err(e) => app.notice(&e),
                    },
                )
            }),
        );
        page.append(&list);
        page
    }
    pub(super) fn background_settings(&self) -> gtk::Box {
        let app = self.clone();
        let list = panel();
        item(
            &list,
            "system-run-symbolic",
            tr!("Im Hintergrund aktiv"),
            "",
            &switch(
                tr!("Im Hintergrund aktiv"),
                self.prefs().background,
                move |v| {
                    if !app.save(|p| p.background = v) {
                        app.refresh()
                    }
                },
            ),
        );
        let app = self.clone();
        item(
            &list,
            "system-log-out-symbolic",
            tr!("Bei Anmeldung starten"),
            "",
            &switch(
                tr!("Bei Anmeldung starten"),
                desktop::autostart_enabled(),
                move |v| {
                    if let Err(e) = desktop::set_autostart(v) {
                        app.refresh();
                        app.notice(&e)
                    }
                },
            ),
        );
        list
    }
    pub(super) fn interface_language_picker(&self) -> gtk::DropDown {
        let languages = &i18n::LANGUAGES;
        let current = &self.0.prefs.borrow().ui_language;
        let selected = languages
            .iter()
            .position(|l| l.code == current)
            .unwrap_or_default();
        let names = languages
            .iter()
            .map(|l| {
                if l.code == "system" {
                    i18n::text(l.name)
                } else {
                    l.name
                }
            })
            .collect::<Vec<_>>();
        let app = self.clone();
        select(tr!("App-Sprache"), &names, selected, move |i| {
            if !app.locked() && i != selected {
                let result = app.try_save(|p| p.ui_language = languages[i].code.into());
                app.refresh();
                if let Err(message) = result {
                    app.notice(&message);
                }
            }
        })
    }
    pub(crate) fn general(&self) -> gtk::Box {
        let page = column(15);
        let card = panel();
        item(
            &card,
            "preferences-desktop-locale-symbolic",
            tr!("App-Sprache"),
            "",
            &self.interface_language_picker(),
        );
        let p = self.prefs();
        let app = self.clone();
        let modes = ["system", "light", "dark"];
        item(
            &card,
            "weather-clear-symbolic",
            tr!("Erscheinungsbild"),
            "",
            &segmented(
                tr!("Erscheinungsbild"),
                &[tr!("System"), tr!("Hell"), tr!("Dunkel")],
                modes.iter().position(|n| *n == p.theme).unwrap_or_default(),
                move |i| {
                    if !app.save(|p| p.theme = modes[i].into()) {
                        app.refresh()
                    }
                },
            ),
        );
        let app = self.clone();
        item(
            &card,
            "audio-volume-high-symbolic",
            tr!("Aufnahmeanzeige"),
            if cfg!(windows) {
                ""
            } else {
                tr!("Benötigt Wayland mit Layer Shell.")
            },
            &switch(tr!("Aufnahmeanzeige"), p.overlay, move |v| {
                app.save(|p| p.overlay = v);
            }),
        );
        let app = self.clone();
        let direct = switch(tr!("Direkt einfügen"), p.insert, move |v| {
            app.save(|p| p.insert = v);
        });
        item(
            &card,
            "edit-paste-symbolic",
            tr!("Direkt einfügen"),
            if cfg!(windows) {
                tr!("Für Windows-Textfelder und erkannte leere Chatfelder.")
            } else {
                tr!("Über die Bedienungshilfen (AT-SPI).")
            },
            &direct,
        );
        #[cfg(windows)]
        {
            let app = self.clone();
            let label = tr!("Im ursprünglichen Textfeld einfügen");
            let keep = switch(label, !p.disable_initial_field, move |v| {
                app.save(|p| p.disable_initial_field = !v);
            });
            direct
                .bind_property("active", &keep, "sensitive")
                .sync_create()
                .build();
            item(
                &card,
                "document-edit-symbolic",
                label,
                tr!(
                    "Du kannst die App wechseln. Hat sich das Feld geändert, bleibt dein Diktat als Entwurf erhalten."
                ),
                &keep,
            );
        }
        let app = self.clone();
        item(
            &card,
            "edit-find-symbolic",
            tr!("Unsichere Korrekturen prüfen"),
            tr!(
                "Bei Zweifeln den Vorschlag als Entwurf prüfen. Sonst bleibt die Erkennung erhalten."
            ),
            &switch(
                tr!("Unsichere Korrekturen prüfen"),
                self.settings()["reviewCorrections"] == true,
                move |value| {
                    app.set_retention(json!({"reviewCorrections":value}), false);
                },
            ),
        );
        let app = self.clone();
        let copy = switch(
            tr!("Auch nach erfolgreichem Einfügen kopieren"),
            p.copy_dictations && !self.private(),
            move |v| {
                app.save(|p| p.copy_dictations = v);
            },
        );
        copy.set_sensitive(!self.private() && !self.busy());
        copy.set_tooltip_text(Some(tr!(
            "Ersetzt nach dem Diktat die Zwischenablage. Im Privatmodus aus."
        )));
        item(
            &card,
            "edit-copy-symbolic",
            tr!("Auch nach erfolgreichem Einfügen kopieren"),
            if self.private() {
                tr!("Im Privatmodus wird nichts automatisch kopiert.")
            } else {
                tr!(
                    "Wenn das Einfügen scheitert oder unklar bleibt, wird das Diktat automatisch kopiert."
                )
            },
            &copy,
        );
        let speed = gtk::SpinButton::with_range(1., 500., 1.);
        speed.set_numeric(true);
        speed.set_width_chars(3);
        speed.set_value(self.settings()["typingWpm"].as_f64().unwrap_or(45.));
        speed.update_property(&[gtk::accessible::Property::Label(tr!(
            "Getippte Wörter pro Minute"
        ))]);
        let app = self.clone();
        speed.connect_value_changed(move |b| {
            if app.locked() || app.private() || app.busy() {
                return;
            }
            if let Err(e) = app.call("setSettings", json!({"typingWpm":b.value_as_int()})) {
                app.notice(&e)
            }
        });
        let controls = row(9);
        controls.append(&speed);
        let app = self.clone();
        controls.append(&button(tr!("Tipptest …"), move || typing::start(&app)));
        controls.set_sensitive(!self.private() && !self.busy());
        item(
            &card,
            "input-keyboard-symbolic",
            tr!("Tippgeschwindigkeit"),
            tr!("Wörter pro Minute"),
            &controls,
        );
        page.append(&card);
        page.append(&self.background_settings());
        page.append(&self.update_panel());
        let list = panel();
        if !self.private() {
            let app = self.clone();
            item(
                &list,
                "dialog-information-symbolic",
                tr!("Diagnosebericht"),
                "",
                &button(tr!("Protokoll öffnen"), move || {
                    library::diagnostic_log(&app)
                }),
            );
        }
        let app = self.clone();
        item(
            &list,
            "preferences-other-symbolic",
            tr!("Einrichtung"),
            "",
            &button(tr!("Erneut öffnen"), move || {
                if app.busy() {
                    app.notice(tr!("Bitte beende zuerst die laufende Aktion."));
                    return;
                }
                app.go(Page::Setup(0))
            }),
        );
        let app = self.clone();
        item(
            &list,
            "application-exit-symbolic",
            tr!("Spokello beenden"),
            &tr!(
                "Version {0} · Build {1}",
                spokello_core::display_version(),
                BUILD
            ),
            &button(tr!("Beenden"), move || app.quit()),
        );
        page.append(&list);
        page
    }
}
