use super::*;
use gtk::Align;
mod settings;

fn duration(seconds: u64) -> String {
    match seconds {
        0..=59 => format!("{seconds} Sek."),
        60..=3599 => format!("{} Min. {} Sek.", seconds / 60, seconds % 60),
        _ => format!("{} Std. {} Min.", seconds / 3600, (seconds / 60) % 60),
    }
}
fn words(n: u64) -> String {
    let digits = n.to_string();
    digits
        .as_bytes()
        .rchunks(3)
        .rev()
        .map(|s| std::str::from_utf8(s).unwrap_or_default())
        .collect::<Vec<_>>()
        .join(".")
}
fn chart(stats: &Value) -> gtk::Box {
    let chart = column(9);
    chart.set_hexpand(true);
    let header = hint("Wörter der letzten 7 Tage");
    chart.append(&header);
    let bars = row(7);
    bars.set_homogeneous(true);
    let Ok(now) = glib::DateTime::now_local() else {
        return chart;
    };
    let counts: Vec<_> = (-6..=0)
        .filter_map(|n| {
            let d = now.add_days(n).ok()?;
            let date = d.format("%Y-%m-%d").ok()?;
            let day = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"][(d.day_of_week() - 1) as usize];
            let total = stats["daily"]
                .as_array()
                .into_iter()
                .flatten()
                .find(|r| r["date"] == date.as_str())
                .and_then(|r| r["words"].as_u64())
                .unwrap_or(0);
            Some((day, total))
        })
        .collect();
    let max = counts
        .iter()
        .map(|(_, count)| *count)
        .max()
        .unwrap_or(0)
        .max(1);
    for (i, (name, total)) in counts.into_iter().enumerate() {
        let stack = column(6);
        let track = column(0);
        track.add_css_class("track");
        track.set_halign(Align::Center);
        track.set_vexpand(true);
        let bar = column(0);
        bar.add_css_class("bar");
        if i == 6 {
            bar.add_css_class("last")
        }
        bar.set_height_request(5 + (82. * total as f64 / max as f64) as i32);
        bar.set_valign(Align::End);
        bar.set_vexpand(true);
        let day = hint(name);
        day.set_xalign(0.5);
        let caption = format!("{name} · {} Wörter", words(total));
        stack.set_tooltip_text(Some(&caption));
        bar.update_property(&[gtk::accessible::Property::Label(&caption)]);
        track.append(&bar);
        stack.append(&track);
        stack.append(&day);
        bars.append(&stack)
    }
    bars.set_height_request(112);
    chart.append(&bars);
    chart
}
fn metrics(stats: &Value) -> gtk::Box {
    let card = panel();
    let top = row(22);
    pad(&top, 21, 20);
    top.set_homogeneous(true);
    let figure = column(5);
    let number = label("0");
    number.add_css_class("total");
    number.set_ellipsize(gtk::pango::EllipsizeMode::End);
    let tiles = row(8);
    pad(&tiles, 21, 16);
    tiles.set_homogeneous(true);
    let indices = ["Diktate", "Gesprochen", "Gespart · ca."].map(|t| {
        let group = column(5);
        group.append(&hint(t));
        let v = label("0");
        v.add_css_class("figure");
        group.append(&v);
        tiles.append(&group);
        v
    });
    let all = stats.clone();
    let output = number.clone();
    let show = move |index| {
        let selected = if index == 0 { &all } else { &all["today"] };
        let n = |k: &str| selected[k].as_u64().unwrap_or(0);
        let value = words(n("words"));
        output.set_text(&value);
        output.set_tooltip_text(Some(&value));
        indices[0].set_text(&words(n("dictations")));
        indices[1].set_text(&duration(n("durationMs") / 1000));
        indices[2].set_text(&duration(n("savedSeconds")));
    };
    show(0);
    let tabs = segmented("Zeitraum", &["Gesamt", "Heute"], 0, show);
    tabs.set_halign(Align::Start);
    figure.append(&tabs);
    figure.append(&number);
    figure.append(&heading("Wörter diktiert"));
    top.append(&figure);
    top.append(&chart(stats));
    card.append(&top);
    line(&card);
    card.append(&tiles);
    let detail = hint(&format!(
        "Schätzung bei {} getippten Wörtern pro Minute, abzüglich deiner Sprechzeit.",
        stats["typingWpm"].as_u64().unwrap_or(45)
    ));
    pad(&detail, 21, 0);
    detail.set_margin_bottom(14);
    tiles.set_margin_bottom(7);
    card.append(&detail);
    card
}
fn section(name: &str, action: &str, go: impl Fn() + 'static) -> gtk::Box {
    let header = row(9);
    let label = heading(name);
    label.set_hexpand(true);
    header.append(&label);
    let b = button(action, go);
    b.add_css_class("flat");
    b.add_css_class("text-action");
    header.append(&b);
    header
}

impl App {
    pub(super) fn home(&self) -> gtk::Box {
        let page = column(14);
        let head = row(9);
        head.append(&title("Übersicht"));
        let app = self.clone();
        if !self.busy() {
            head.append(&primary("Diktat starten", move || {
                app.begin_dictation("standard", false, false)
            }))
        }
        page.append(&head);
        if let Some(panel) = self.live_panel() {
            page.append(&panel)
        }
        if let Some(draft) = self.draft_panel() {
            page.append(&draft)
        }
        let p = self.prefs();
        if !self.0.key_error.borrow().is_empty() {
            let card = panel();
            let app = self.clone();
            item(
                &card,
                "dialog-warning-symbolic",
                "Kürzel nicht aktiv",
                "Prüfe die Freigabe deines Desktops.",
                &button("Prüfen", move || app.go(Page::Permissions)),
            );
            page.append(&card)
        }
        match self.call("stats", json!({})) {
            Ok(stats) => page.append(&metrics(&stats)),
            Err(e) => page.append(&label(&e)),
        }
        let app = self.clone();
        let group = column(6);
        group.append(&section("Deine Kürzel", "Bearbeiten", move || {
            app.go(Page::Shortcuts)
        }));
        let shortcuts = panel();
        for i in p.visible_keys() {
            let detail = if !p.shortcuts {
                "Nur im Fenster"
            } else {
                match p.style.as_str() {
                    "toggle" => "Zum Starten und Beenden drücken",
                    "hybrid" => "Halten oder doppelt drücken",
                    _ => "Zum Sprechen halten",
                }
            };
            item(
                &shortcuts,
                "audio-input-microphone-symbolic",
                MODES[i].1,
                detail,
                &caps(&p.keys[i]),
            )
        }
        group.append(&shortcuts);
        page.append(&group);
        let app = self.clone();
        let group = column(6);
        group.append(&section("Zuletzt diktiert", "Verlauf", move || {
            app.go(Page::History)
        }));
        let latest = panel();
        if !self.private()
            && let Ok(records) = self.call("history", json!({"limit":3}))
            && let Some(rows) = records.as_array()
        {
            for record in rows {
                let Some(text) = record["text"].as_str().filter(|t| !t.is_empty()) else {
                    continue;
                };
                if latest.first_child().is_some() {
                    line(&latest)
                }
                let r = row(8);
                pad(&r, 14, 6);
                let preview = label(&text.replace('\n', " "));
                preview.set_ellipsize(gtk::pango::EllipsizeMode::End);
                preview.set_single_line_mode(true);
                preview.set_hexpand(true);
                r.append(&preview);
                let app = self.clone();
                let text = text.to_string();
                r.append(&icon_button(
                    "edit-copy-symbolic",
                    "Diktat kopieren",
                    move || app.copy(&text),
                ));
                latest.append(&r)
            }
        }
        if latest.first_child().is_none() {
            let t = if self.private() {
                "Privatmodus ist aktiv."
            } else if self.settings()["historyDays"] == 0 {
                "Dein Verlauf ist ausgeschaltet."
            } else {
                "Hier erscheinen deine nächsten Diktate."
            };
            let app = self.clone();
            item(
                &latest,
                "document-open-recent-symbolic",
                t,
                "",
                &button("Datenschutz", move || app.go(Page::Privacy)),
            )
        }
        group.append(&latest);
        page.append(&group);
        page
    }
}
impl App {
    pub(super) fn setup(&self, step: u8) -> gtk::Box {
        let canvas = column(0);
        let header = row(8);
        pad(&header, 25, 10);
        header.append(&mark(28));
        let brand = label("Whisperless");
        brand.add_css_class("wordmark");
        brand.set_hexpand(true);
        header.append(&brand);
        let app = self.clone();
        let skip = button("Überspringen", move || app.complete_setup());
        skip.add_css_class("flat");
        header.append(&skip);
        canvas.append(&header);
        let inner = column(22);
        inner.set_halign(Align::Center);
        inner.set_valign(Align::Center);
        inner.set_width_request(564);
        pad(&inner, 26, 29);
        let heading = centered(match step {
            0 => "Sprich, was du schreiben willst.",
            1 => "Welches Mikrofon nutzt du?",
            2 => "Wie möchtest du diktieren?",
            3 => "Sag einen Satz.",
            _ => "Bereit für dein erstes Diktat.",
        });
        heading.add_css_class("setup-title");
        inner.append(&heading);
        match step {
            0 => {
                let practice = column(18);
                practice.add_css_class("practice");
                pad(&practice, 8, 14);
                let p = self.prefs();
                let key = caps(&p.keys[p.visible_keys()[0]]);
                key.set_halign(Align::Center);
                practice.append(&key);
                let prompt =
                    centered("Drücke das Kürzel zum Ausprobieren. Dein Mikrofon bleibt aus.");
                self.0.practice.replace(Some(prompt.clone()));
                practice.append(&prompt);
                let choices = self.style_picker();
                choices.set_halign(Align::Center);
                practice.append(&choices);
                inner.append(&practice)
            }
            1 => {
                inner.append(&self.microphone());
                inner.append(&self.meter_controls())
            }
            2 => inner.append(&self.account(true)),
            3 => inner.append(&self.speech_test()),
            _ => {
                inner.append(&mark(66));
                inner.append(&self.background_settings());
                let list = panel();
                let app = self.clone();
                let p = self.prefs();
                item(
                    &list,
                    "input-keyboard-symbolic",
                    "Globale Kürzel",
                    "Damit du auch in anderen Apps diktieren kannst.",
                    &switch("Globale Kürzel", p.shortcuts, move |v| {
                        app.save(|p| p.shortcuts = v);
                    }),
                );
                let app = self.clone();
                item(
                    &list,
                    "document-open-recent-symbolic",
                    "Diktate aufbewahren",
                    "30 Tage auf diesem Gerät, ohne neue Audioaufnahmen.",
                    &switch(
                        "Diktate aufbewahren",
                        self.settings()["historyDays"] != 0,
                        move |v| app.set_retention(json!({"historyDays":if v{30}else{0}}), !v),
                    ),
                );
                inner.append(&list);
            }
        }
        canvas.append(&scroll(&inner));
        let next = row(10);
        next.set_halign(Align::Center);
        pad(&next, 25, 28);
        if step > 0 {
            let app = self.clone();
            next.append(&button("Zurück", move || app.go(Page::Setup(step - 1))))
        }
        let app = self.clone();
        let start = primary(
            if step == 4 {
                "Whisperless öffnen"
            } else {
                "Weiter"
            },
            move || {
                if step == 4 {
                    app.complete_setup()
                } else {
                    app.go(Page::Setup(step + 1))
                }
            },
        );
        start.add_css_class("control-pad");
        next.append(&start);
        canvas.append(&next);
        canvas
    }
    fn complete_setup(&self) {
        self.cancel_test();
        self.0.audio.clear_probe();
        if self.save(|p| p.setup = false) {
            self.go(Page::Home);
            if self.prefs().shortcuts {
                self.register_bindings()
            }
        }
    }
    fn style_picker(&self) -> gtk::Box {
        let styles = ["hold", "toggle", "hybrid"];
        let p = self.prefs();
        let app = self.clone();
        segmented(
            "Bedienung",
            &["Halten", "Umschalten", "Beides"],
            styles.iter().position(|s| *s == p.style).unwrap_or(0),
            move |i| app.change_keys(|p| p.style = styles[i].into()),
        )
    }
    pub(super) fn shortcuts(&self) -> gtk::Box {
        let page = column(15);
        page.append(&title("Tastenkürzel"));
        let p = self.prefs();
        let card = panel();
        let app = self.clone();
        item(
            &card,
            "input-keyboard-symbolic",
            "Globale Kürzel",
            "Auch bei geschlossenem Fenster.",
            &switch("Globale Kürzel", p.shortcuts, move |v| {
                app.change_keys(|p| p.shortcuts = v)
            }),
        );
        item(
            &card,
            "",
            "Bedienung",
            match p.style.as_str() {
                "toggle" => "Drücken zum Starten und Beenden.",
                "hybrid" => "Halten oder doppelt drücken für freihändiges Diktieren.",
                _ => "Loslassen beendet die Aufnahme.",
            },
            &self.style_picker(),
        );
        let app = self.clone();
        item(
            &card,
            "",
            "Drei Modi",
            "Eigene Kürzel für Original, Korrektur und Prompt.",
            &switch("Drei Modi", p.advanced, move |v| {
                app.change_keys(|p| p.advanced = v)
            }),
        );
        let app = self.clone();
        item(
            &card,
            "",
            "Schnelle Notiz",
            "Direkt als Notiz speichern.",
            &switch("Schnelle Notiz", p.note, move |v| {
                app.change_keys(|p| p.note = v)
            }),
        );
        card.set_sensitive(!self.busy());
        page.append(&card);
        page.append(&heading("Belegung"));
        let list = panel();
        for i in p.visible_keys() {
            let app = self.clone();
            let b = button("", move || {
                app.0.bind_editor.set(Some(i));
                app.notice("Drücke jetzt dein neues Kürzel. Esc bricht ab.")
            });
            b.set_child(Some(&caps(&p.keys[i])));
            b.add_css_class("flat");
            b.set_tooltip_text(Some("Tastenkürzel ändern"));
            b.update_property(&[gtk::accessible::Property::Label(&format!(
                "{} ändern",
                MODES[i].1
            ))]);
            let details = [
                "Wortlaut und Struktur passend zur App.",
                "Gibt den gesprochenen Wortlaut wieder.",
                "Korrigiert Versprecher und gliedert Absätze.",
                "Strukturiert Arbeitsaufträge für KI-Chats.",
                "Speichert den Text in deinen Notizen.",
            ];
            item(&list, "", MODES[i].1, details[i], &b)
        }
        list.set_sensitive(!self.busy());
        page.append(&list);
        page.append(&hint("Wähle ein Kürzel zum Ändern. Nutze Strg, Alt oder Super zusammen mit einer Taste oder eine Funktionstaste."));
        page.append(&self.binding_status());
        page
    }
    fn binding_status(&self) -> gtk::Box {
        let list = panel();
        let app = self.clone();
        let p = self.prefs();
        let active = self.0.key_active.get();
        let checking = self.0.registering.get();
        let message = if checking {
            "Einrichtung läuft …".into()
        } else if !p.shortcuts {
            "Nur in Whisperless".into()
        } else if active {
            "Globale Kürzel sind aktiv.".into()
        } else {
            self.0.key_error.borrow().clone()
        };
        let try_again = button(
            if p.shortcuts {
                "Erneut verbinden"
            } else {
                "Einrichten"
            },
            move || {
                if app.prefs().shortcuts {
                    app.register_bindings()
                } else {
                    app.go(Page::Shortcuts)
                }
            },
        );
        try_again.set_sensitive(!self.busy() && !checking);
        item(
            &list,
            "input-keyboard-symbolic",
            if cfg!(windows) {
                "Windows"
            } else if desktop::hyprland() {
                "Hyprland · Lua"
            } else {
                "Desktop-Portal"
            },
            &message,
            &try_again,
        );
        list
    }
}
