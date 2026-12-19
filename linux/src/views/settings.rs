use super::*;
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
                            "Kein Aufnahmegerät erkannt.".into()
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
        let mut rows = vec![(String::new(), "Systemstandard".to_owned())];
        rows.extend(self.0.devices.borrow().iter().cloned());
        let mut status = self.0.input_error.borrow().clone();
        if !rows.iter().any(|(id, _)| *id == p.input) {
            rows.push((p.input.clone(), "Nicht verfügbar".into()));
            status = "Wähle ein verbundenes Gerät.".into()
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
            "Mikrofon",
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
            "Geräte neu laden",
            move || app.devices(),
        ));
        item(
            &card,
            "audio-input-microphone-symbolic",
            "Mikrofon",
            if self.0.device_query.get() {
                "Geräte werden gesucht …"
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
        let apply = move || match app.call("setSettings", patch.clone()) {
            Ok(_) => {
                if patch["privateMode"] == true {
                    app.disarm()
                }
                app.refresh()
            }
            Err(e) => {
                app.refresh();
                app.notice(&e)
            }
        };
        if reduces {
            self.refresh();
            confirm(
                &self.window(),
                "Aufbewahrung verkürzen?",
                "Ältere Einträge außerhalb der neuen Frist werden jetzt gelöscht. Deine Notizen bleiben erhalten.",
                "Ändern",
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
                0 => "Aus".into(),
                -1 => "Unbegrenzt".into(),
                1 => "Ein Tag".into(),
                n => format!("{n} Tage"),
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
            "Privatmodus",
            "Keine neuen Einträge im Verlauf, keine Statistik und keine App-Anpassung. Der gewählte Anbieter bleibt aktiv.",
            &switch("Privatmodus", self.private(), move |v| {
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
            "Textverlauf",
            "",
            &self.retention("Textverlauf", "historyDays", &s),
        );
        let modes = ["off", "failures", "all"];
        let active = modes.iter().position(|m| s["audioMode"] == *m).unwrap_or(0);
        item(
            &list,
            "audio-input-microphone-symbolic",
            "Audio aufbewahren",
            "",
            &select(
                "Audio aufbewahren",
                &["Aus", "Nur bei Fehlern", "Immer"],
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
                "Aufbewahrung von Audio",
                "",
                &self.retention("Aufbewahrung von Audio", "audioDays", &s),
            )
        }
        let app = self.clone();
        item(
            &list,
            "view-list-symbolic",
            "Statistik",
            "Nur Anzahl, Wortzahl und Dauer.",
            &switch("Statistik", s["stats"] == true, move |v| {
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
            "Statistik zurücksetzen",
            "Verlauf und Notizen bleiben erhalten.",
            &button("Zurücksetzen", move || {
                let app = app.clone();
                confirm(
                    &app.window(),
                    "Statistik endgültig zurücksetzen?",
                    "Alle bisherigen Zähler werden gelöscht.",
                    "Zurücksetzen",
                    move || match app.call("resetStats", json!({})) {
                        Ok(_) => app.notice("Statistik zurückgesetzt."),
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
            "Im Hintergrund aktiv",
            "",
            &switch("Im Hintergrund aktiv", self.prefs().background, move |v| {
                if !app.save(|p| p.background = v) {
                    app.refresh()
                }
            }),
        );
        let app = self.clone();
        item(
            &list,
            "system-log-out-symbolic",
            "Bei Anmeldung starten",
            "",
            &switch(
                "Bei Anmeldung starten",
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
    pub(crate) fn general(&self) -> gtk::Box {
        let page = column(15);
        let card = panel();
        let p = self.prefs();
        let app = self.clone();
        let modes = ["system", "light", "dark"];
        item(
            &card,
            "weather-clear-symbolic",
            "Erscheinungsbild",
            "",
            &segmented(
                "Erscheinungsbild",
                &["System", "Hell", "Dunkel"],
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
            "Aufnahmeanzeige",
            if cfg!(windows) {
                ""
            } else {
                "Benötigt Wayland mit Layer Shell."
            },
            &switch("Aufnahmeanzeige", p.overlay, move |v| {
                app.save(|p| p.overlay = v);
            }),
        );
        let app = self.clone();
        item(
            &card,
            "edit-paste-symbolic",
            "Direkt einfügen",
            if cfg!(windows) {
                "In klassischen Windows-Textfeldern."
            } else {
                "Über die Bedienungshilfen (AT-SPI)."
            },
            &switch("Direkt einfügen", p.insert, move |v| {
                app.save(|p| p.insert = v);
            }),
        );
        let app = self.clone();
        let copy = switch(
            "Diktate automatisch kopieren",
            p.copy_dictations && !self.private(),
            move |v| {
                app.save(|p| p.copy_dictations = v);
            },
        );
        copy.set_sensitive(!self.private() && !self.busy());
        copy.set_tooltip_text(Some(
            "Ersetzt nach dem Diktat die Zwischenablage. Im Privatmodus aus.",
        ));
        item(
            &card,
            "edit-copy-symbolic",
            "Automatisch kopieren",
            "",
            &copy,
        );
        let speed = gtk::SpinButton::with_range(1., 500., 1.);
        speed.set_numeric(true);
        speed.set_width_chars(3);
        speed.set_value(self.settings()["typingWpm"].as_f64().unwrap_or(45.));
        speed.update_property(&[gtk::accessible::Property::Label(
            "Getippte Wörter pro Minute",
        )]);
        let app = self.clone();
        speed.connect_value_changed(move |b| {
            if let Err(e) = app.call("setSettings", json!({"typingWpm":b.value_as_int()})) {
                app.notice(&e)
            }
        });
        item(
            &card,
            "input-keyboard-symbolic",
            "Tippgeschwindigkeit",
            "Wörter pro Minute",
            &speed,
        );
        page.append(&card);
        page.append(&self.background_settings());
        page.append(&self.update_panel());
        let list = panel();
        let app = self.clone();
        item(
            &list,
            "preferences-other-symbolic",
            "Einrichtung",
            "",
            &button("Erneut öffnen", move || {
                if app.busy() {
                    app.notice("Bitte beende zuerst die laufende Aktion.");
                    return;
                }
                app.go(Page::Setup(0))
            }),
        );
        let app = self.clone();
        item(
            &list,
            "application-exit-symbolic",
            "Whisperless beenden",
            &format!("Version {VERSION} · Build {BUILD}"),
            &button("Beenden", move || app.quit()),
        );
        page.append(&list);
        page
    }
}
