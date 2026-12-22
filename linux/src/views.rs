use super::*;
use gtk::Align;
mod processing;
mod settings;

fn duration(seconds: u64) -> String {
    match seconds {
        0..=59 => format!("{seconds} s"),
        60..=3599 => format!("{} min {} s", seconds / 60, seconds % 60),
        3600..=3599999 => format!("{} h {} min", seconds / 3600, (seconds / 60) % 60),
        _ => format!("{} h", words(seconds / 3600)),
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
        .join(i18n::thousands_separator())
}
fn chart(stats: &Value) -> gtk::Box {
    let chart = column(9);
    chart.set_hexpand(true);
    let header = hint(tr!("Wörter der letzten 7 Tage"));
    chart.append(&header);
    let bars = row(3);
    bars.set_homogeneous(true);
    let Ok(now) = glib::DateTime::now_local() else {
        return chart;
    };
    let counts: Vec<_> = (-6..=0)
        .filter_map(|n| {
            let d = now.add_days(n).ok()?;
            let date = d.format("%Y-%m-%d").ok()?;
            let day = [
                tr!("Mo"),
                tr!("Di"),
                tr!("Mi"),
                tr!("Do"),
                tr!("Fr"),
                tr!("Sa"),
                tr!("So"),
            ][(d.day_of_week() - 1) as usize];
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
        bar.set_height_request((60. * total as f64 / max as f64).max(5.) as i32);
        bar.set_visible(total != 0);
        bar.set_valign(Align::End);
        bar.set_vexpand(true);
        let day = hint(name);
        day.set_wrap(false);
        day.set_xalign(0.5);
        let caption = if total == 1 {
            tr!("{0} · 1 Wort", name)
        } else {
            tr!("{0} · {1} Wörter", name, words(total))
        };
        stack.set_tooltip_text(Some(&caption));
        bar.update_property(&[gtk::accessible::Property::Label(&caption)]);
        track.append(&bar);
        stack.append(&track);
        stack.append(&day);
        bars.append(&stack)
    }
    bars.set_height_request(82);
    chart.append(&bars);
    chart
}
fn copy_from_overview(app: &App, id: Option<&str>) {
    if app.locked() || app.private() || app.busy() {
        return;
    }
    let result = match id {
        Some(id) => app.call("dictationText", json!({"id":id})),
        None => app.call("latestDictation", json!({})),
    };
    match result {
        Ok(Value::String(text)) if !text.is_empty() => app.copy(&text),
        Ok(_) => {
            app.refresh();
            app.notice(tr!("Kein Diktat zum Kopieren vorhanden."))
        }
        Err(error) => app.notice(&error),
    }
}

fn metrics(app: &App, stats: &Value) -> gtk::Box {
    let card = panel();
    card.set_vexpand(false);
    let top = row(22);
    pad(&top, 20, 13);
    top.set_homogeneous(true);
    let figure = column(5);
    let number = label("0");
    number.add_css_class("total");
    number.set_ellipsize(gtk::pango::EllipsizeMode::End);
    let tiles = row(8);
    pad(&tiles, 20, 11);
    tiles.set_homogeneous(true);
    let indices = [
        ("audio-input-microphone-symbolic", tr!("Diktate")),
        ("audio-volume-medium-symbolic", tr!("Gesprochen")),
        ("document-open-recent-symbolic", tr!("Gespart · ca.")),
    ]
    .map(|(symbol, t)| {
        let group = column(5);
        let title = row(6);
        let image = gtk::Image::from_icon_name(symbol);
        image.add_css_class("muted");
        image.set_pixel_size(14);
        title.append(&image);
        title.append(&hint(t));
        group.append(&title);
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
    let tabs = segmented(tr!("Zeitraum"), &[tr!("Gesamt"), tr!("Heute")], 0, show);
    tabs.set_halign(Align::Start);
    let actions = row(10);
    pad(&actions, 20, 0);
    actions.set_margin_top(14);
    tabs.set_hexpand(true);
    actions.append(&tabs);
    if !app.private() {
        if let Some(rows) = stats["assistants"]
            .as_array()
            .filter(|rows| !rows.is_empty())
        {
            let apps = gtk::MenuButton::builder().label(tr!("KI-Apps")).build();
            let popover = gtk::Popover::new();
            let list = column(10);
            pad(&list, 12, 12);
            list.append(&heading(tr!("Bestätigte Übergaben")));
            for record in rows {
                let line = row(14);
                let target = record["app"].as_str().unwrap_or_default().to_owned();
                let name = column(2);
                name.set_hexpand(true);
                name.append(&label(&target));
                let count = record["dictations"].as_u64().unwrap_or_default();
                name.append(&hint(&format!(
                    "{count} {}",
                    if count == 1 {
                        tr!("Diktat")
                    } else {
                        tr!("Diktate")
                    }
                )));
                line.append(&name);
                let word_count = record["words"].as_u64().unwrap_or_default();
                let word_text = if word_count == 1 {
                    tr!("1 Wort").to_owned()
                } else {
                    tr!("{0} Wörter", words(word_count))
                };
                let saved = duration(record["savedSeconds"].as_u64().unwrap_or_default());
                for value in [word_text, format!("≈ {saved}")] {
                    let metric = label(&value);
                    metric.set_wrap(false);
                    line.append(&metric);
                }
                line.append(&gtk::Image::from_icon_name("go-next-symbolic"));
                let model = app.clone();
                let action = button(
                    "",
                    glib::clone!(
                        #[weak]
                        popover,
                        move || {
                            popover.popdown();
                            library::open_handoffs(&model, &target);
                        }
                    ),
                );
                action.add_css_class("flat");
                action.set_child(Some(&line));
                action.set_tooltip_text(Some(tr!("Zum Verlauf")));
                list.append(&action);
            }
            let detail = hint(tr!(
                "Diktate im Verlauf. Geschätzte Tippzeit abzüglich Aufnahme, Wartezeit und freiwillig einbezogener Bearbeitungszeit."
            ));
            detail.set_max_width_chars(42);
            list.append(&detail);
            if let Some(ms) = stats["assistantEditMs"].as_u64().filter(|&ms| ms > 0) {
                let time = if ms < 1000 {
                    format!("{ms} ms")
                } else {
                    duration(ms / 1000)
                };
                let editing = label(&tr!("Einbezogene Bearbeitungszeit · {0}", time));
                editing.set_max_width_chars(42);
                list.append(&editing);
            }
            let model = app.clone();
            let export = button(
                tr!("Zahlen als JSON sichern …"),
                glib::clone!(
                    #[weak]
                    popover,
                    move || {
                        popover.popdown();
                        library::export_usage(&model)
                    }
                ),
            );
            export.set_tooltip_text(Some(tr!(
                "Für Codex oder Claude über MCP. Enthält keine Texte."
            )));
            list.append(&export);
            popover.set_child(Some(&list));
            apps.set_popover(Some(&popover));
            actions.append(&apps);
        }
        let model = app.clone();
        let copy = button("", move || copy_from_overview(&model, None));
        let content = row(7);
        content.append(&gtk::Image::from_icon_name("edit-copy-symbolic"));
        content.append(&label(tr!("Letztes Diktat kopieren")));
        copy.set_child(Some(&content));
        copy.set_sensitive(stats["hasLatest"] == true && !app.busy());
        copy.update_property(&[gtk::accessible::Property::Label(tr!(
            "Letztes Diktat kopieren"
        ))]);
        actions.append(&copy);
    }
    card.append(&actions);
    figure.append(&number);
    figure.append(&heading(tr!("Wörter diktiert")));
    top.append(&figure);
    top.append(&chart(stats));
    card.append(&top);
    line(&card);
    card.append(&tiles);
    tiles.set_tooltip_text(Some(&tr!(
        "Tippdauer bei {0} Wörtern pro Minute abzüglich der Diktierzeit. Wartezeit und Korrekturen sind nicht enthalten.",
        stats["typingWpm"].as_u64().unwrap_or(45)
    )));
    card
}
// Keep active recordings, problems and all key bindings reachable even on small screens.
// Fill the remaining space with complete recent rows, never a clipped fragment.
fn fit_home(
    page: &gtk::Box,
    viewport: &gtk::ScrolledWindow,
    keys: &gtk::Box,
    recent: &gtk::Box,
    items: &gtk::Box,
) {
    let size = Cell::new(0);
    viewport.vadjustment().connect_changed(glib::clone!(
        #[weak]
        page,
        #[weak]
        recent,
        #[weak]
        items,
        #[weak]
        keys,
        move |a| {
            let height = a.page_size() as i32;
            if height == 0 || size.replace(height) == height {
                return;
            }
            glib::idle_add_local_once(glib::clone!(
                #[weak]
                page,
                #[weak]
                recent,
                #[weak]
                items,
                #[weak]
                keys,
                move || {
                    let compact = height < 590;
                    let mut key = keys.first_child();
                    while let Some(child) = key {
                        if child.is::<gtk::Box>() {
                            let y = if compact { 3 } else { 10 };
                            child.set_margin_top(y);
                            child.set_margin_bottom(y)
                        }
                        key = child.next_sibling();
                    }
                    let mut row = items.first_child();
                    recent.set_visible(true);
                    while let Some(child) = row {
                        child.set_visible(true);
                        row = child.next_sibling()
                    }
                    let mut last = items.last_child();
                    while page.measure(gtk::Orientation::Vertical, page.width()).0 > height {
                        let Some(child) = last else { break };
                        if let Some(separator) = child.prev_sibling() {
                            child.set_visible(false);
                            separator.set_visible(false);
                            last = separator.prev_sibling();
                        } else {
                            recent.set_visible(false);
                            break;
                        }
                    }
                }
            ));
        }
    ));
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

fn local_issue(catalog: &Value, id: &str) -> Option<&'static str> {
    if catalog["runtime"] == false {
        return Some(tr!("Helfer fehlt"));
    }
    let row = catalog["models"]
        .as_array()
        .into_iter()
        .flatten()
        .find(|m| m["id"] == id);
    match row {
        Some(m) if m["downloading"] == true => Some(tr!("Modell lädt")),
        Some(m) if m["installed"] == false => Some(tr!("Modell fehlt")),
        Some(m) if m["sizeOK"] == true => None,
        _ => Some(tr!("Modell prüfen")),
    }
}

impl App {
    fn dictation_action(&self, prefs: &Prefs) -> gtk::Button {
        let app = self.clone();
        let action = button(tr!("Diktat starten"), move || {
            if app.0.local_issue.get().is_some() {
                app.0.task.set(Task::Dictation);
                app.go(Page::Account);
            } else {
                app.begin_dictation("standard", false, false);
            }
        });
        if prefs.local() {
            // Metadata only. The audio worker still verifies the file before capture.
            action.set_sensitive(false);
            let button = action.downgrade();
            let engine = self.engine();
            let model = prefs.model.clone();
            let epoch = self.0.epoch.get();
            let app = self.clone();
            work(
                move || engine.call("localModels", Value::Null),
                move |result| {
                    let Some(button) = button.upgrade() else {
                        return;
                    };
                    if app.0.epoch.get() != epoch || app.locked() || app.busy() {
                        return;
                    }
                    let issue = match result {
                        Ok(catalog) => local_issue(&catalog, &model),
                        Err(_) => Some(tr!("Modell prüfen")),
                    };
                    if let Some(message) = issue {
                        button.set_label(tr!("Zum Modell"));
                        button.set_tooltip_text(Some(&format!(
                            "{} · {message}",
                            preferences::model_title(&model)
                        )));
                    }
                    button.set_sensitive(true);
                    app.0.local_issue.set(issue);
                    app.refresh_status();
                },
            );
        }
        action
    }

    pub(super) fn home(&self) -> gtk::ScrolledWindow {
        let page = column(14);
        if let Some(panel) = self.live_panel() {
            page.append(&panel)
        }
        self.release_details(&page, true);
        let p = self.prefs();
        if !self.0.key_error.borrow().is_empty() {
            let card = panel();
            let app = self.clone();
            item(
                &card,
                "dialog-warning-symbolic",
                tr!("Kürzel nicht aktiv"),
                tr!("Prüfe die Freigabe deines Desktops."),
                &button(tr!("Prüfen"), move || app.go(Page::Shortcuts)),
            );
            page.append(&card)
        }
        match self.call("stats", json!({})) {
            Ok(stats) => page.append(&metrics(self, &stats)),
            Err(e) => page.append(&label(&e)),
        }
        let app = self.clone();
        let group = column(6);
        if let Some(draft) = self.draft_panel() {
            page.append(&draft)
        }
        let header = section(tr!("Tastenkürzel"), tr!("Anpassen"), move || {
            app.go(Page::Shortcuts)
        });
        if !self.busy() {
            header.append(&self.dictation_action(&p));
        }
        group.append(&header);
        let shortcuts = panel();
        let style = match p.style.as_str() {
            "toggle" => tr!("Umschalten"),
            "hybrid" => tr!("Kombiniert"),
            _ => tr!("Halten"),
        };
        for i in p.visible_keys() {
            let binding = row(12);
            let gesture = hint(style);
            gesture.set_wrap(false);
            binding.append(&gesture);
            binding.append(&caps(&p.keys[i]));
            item(
                &shortcuts,
                "audio-input-microphone-symbolic",
                i18n::text(MODES[i].1),
                "",
                &binding,
            )
        }
        group.append(&shortcuts);
        page.append(&group);
        let app = self.clone();
        let group = column(6);
        group.append(&section(
            tr!("Zuletzt diktiert"),
            tr!("Zum Verlauf"),
            move || app.go(Page::History),
        ));
        let latest = panel();
        if !self.private()
            && let Ok(records) = self.call("recentDictations", json!({}))
            && let Some(rows) = records.as_array()
        {
            for record in rows {
                let (Some(id), Some(text)) = (record["id"].as_str(), record["text"].as_str())
                else {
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
                let (day, time) = library::date(&record["createdAt"]);
                let stamp = hint(&format!("{day}, {time}"));
                stamp.set_wrap(false);
                r.append(&stamp);
                let app = self.clone();
                let id = id.to_owned();
                let copy = icon_button("edit-copy-symbolic", tr!("Diktat kopieren"), move || {
                    copy_from_overview(&app, Some(&id))
                });
                copy.set_sensitive(!self.busy());
                r.append(&copy);
                latest.append(&r)
            }
        }
        if latest.first_child().is_none() {
            let t = if self.private() {
                tr!("Privatmodus ist aktiv.")
            } else if self.settings()["historyDays"] == 0 {
                tr!("Dein Verlauf ist ausgeschaltet.")
            } else {
                tr!("Hier erscheinen deine nächsten Diktate.")
            };
            let app = self.clone();
            item(
                &latest,
                "document-open-recent-symbolic",
                t,
                "",
                &button(tr!("Datenschutz"), move || app.go(Page::Privacy)),
            )
        }
        group.append(&latest);
        page.append(&group);
        pad(&page, 26, 15);
        page.set_vexpand(true);
        page.update_property(&[gtk::accessible::Property::Label(tr!("Übersicht"))]);
        let viewport = scroll(&page);
        fit_home(&page, &viewport, &shortcuts, &group, &latest);
        viewport
    }
}
impl App {
    pub(super) fn setup(&self, step: u8) -> gtk::Box {
        let canvas = column(0);
        let header = row(8);
        pad(&header, 25, 10);
        header.append(&mark(28));
        let brand = label("Spokello");
        brand.add_css_class("wordmark");
        brand.set_hexpand(true);
        header.append(&brand);
        if step == 0 {
            header.append(&self.interface_language_picker());
        }
        let app = self.clone();
        let skip = button(tr!("Überspringen"), move || app.complete_setup());
        skip.add_css_class("flat");
        header.append(&skip);
        canvas.append(&header);
        let inner = column(22);
        inner.set_halign(Align::Center);
        inner.set_valign(Align::Center);
        inner.set_width_request(564);
        pad(&inner, 26, 29);
        let heading = centered(match step {
            0 => tr!("Sprich, was du schreiben willst."),
            1 => tr!("Welches Mikrofon nutzt du?"),
            2 => tr!("Wie möchtest du diktieren?"),
            3 => tr!("Sag einen Satz."),
            _ => tr!("Bereit für dein erstes Diktat."),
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
                let prompt = centered(tr!(
                    "Drücke das Kürzel zum Ausprobieren. Dein Mikrofon bleibt aus."
                ));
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
                    tr!("Globale Kürzel"),
                    tr!("Damit du auch in anderen Apps diktieren kannst."),
                    &switch(tr!("Globale Kürzel"), p.shortcuts, move |v| {
                        app.save(|p| p.shortcuts = v);
                    }),
                );
                let app = self.clone();
                item(
                    &list,
                    "document-open-recent-symbolic",
                    tr!("Diktate aufbewahren"),
                    tr!("30 Tage auf diesem Gerät, ohne neue Audioaufnahmen."),
                    &switch(
                        tr!("Diktate aufbewahren"),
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
            next.append(&button(tr!("Zurück"), move || {
                app.go(Page::Setup(step - 1))
            }))
        }
        let app = self.clone();
        let start = primary(
            if step == 4 {
                tr!("Spokello öffnen")
            } else {
                tr!("Weiter")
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
            tr!("Bedienung"),
            &[tr!("Halten"), tr!("Umschalten"), tr!("Kombiniert")],
            styles.iter().position(|s| *s == p.style).unwrap_or(0),
            move |i| app.change_keys(|p| p.style = styles[i].into()),
        )
    }
    pub(super) fn shortcuts(&self) -> gtk::Box {
        let page = column(15);
        let p = self.prefs();
        let toolbar = row(10);
        let standard = heading(tr!("Standardbedienung"));
        standard.set_hexpand(true);
        toolbar.append(&standard);
        toolbar.append(&label(tr!("Erweitert")));
        let app = self.clone();
        toolbar.append(&switch(tr!("Erweitert"), p.advanced, move |v| {
            app.change_keys(|p| p.advanced = v)
        }));
        toolbar.set_sensitive(!self.busy());
        page.append(&toolbar);
        let style = self.style_picker();
        style.set_sensitive(!self.busy());
        page.append(&style);
        let card = panel();
        let app = self.clone();
        item(
            &card,
            "input-keyboard-symbolic",
            tr!("Globale Kürzel"),
            "",
            &switch(tr!("Globale Kürzel"), p.shortcuts, move |v| {
                app.change_keys(|p| p.shortcuts = v)
            }),
        );
        let app = self.clone();
        item(
            &card,
            "document-edit-symbolic",
            tr!("Schnelle Notiz"),
            "",
            &switch(tr!("Schnelle Notiz"), p.note, move |v| {
                app.change_keys(|p| p.note = v)
            }),
        );
        card.set_sensitive(!self.busy());
        page.append(&card);
        page.append(&heading(tr!("Belegung")));
        let list = panel();
        for i in p.visible_keys() {
            let app = self.clone();
            let b = button("", move || {
                app.0.bind_editor.set(Some(i));
                app.notice(tr!("Drücke jetzt dein neues Kürzel. Esc bricht ab."))
            });
            b.set_child(Some(&caps(&p.keys[i])));
            b.add_css_class("flat");
            b.set_tooltip_text(Some(tr!("Tastenkürzel ändern")));
            b.update_property(&[gtk::accessible::Property::Label(&tr!(
                "{0} ändern",
                i18n::text(MODES[i].1)
            ))]);
            item(&list, "", i18n::text(MODES[i].1), "", &b)
        }
        list.set_sensitive(!self.busy());
        page.append(&list);
        if self.0.registering.get() || !self.0.key_error.borrow().is_empty() {
            page.append(&self.binding_status());
        }
        page
    }
    fn binding_status(&self) -> gtk::Box {
        let list = panel();
        let app = self.clone();
        let p = self.prefs();
        let active = self.0.key_active.get();
        let checking = self.0.registering.get();
        let message = if checking {
            tr!("Einrichtung läuft …").into()
        } else if !p.shortcuts {
            tr!("Nur in Spokello").into()
        } else if active {
            tr!("Globale Kürzel sind aktiv.").into()
        } else {
            i18n::error(self.0.key_error.borrow().clone())
        };
        let try_again = button(
            if p.shortcuts {
                tr!("Erneut verbinden")
            } else {
                tr!("Einrichten")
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
                tr!("Desktop-Portal")
            },
            &message,
            &try_again,
        );
        list
    }
}
