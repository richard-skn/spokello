use super::*;

fn current(app: &App, window: &gtk::Window, epoch: u64) -> bool {
    window.is_visible() && app.0.epoch.get() == epoch && allowed(app)
}

fn pick(app: &App, window: &gtk::Window, json_only: bool, done: impl FnOnce(String) + 'static) {
    let app = app.clone();
    let window = window.clone();
    let epoch = app.0.epoch.get();
    glib::spawn_future_local(async move {
        let picker = gtk::FileDialog::builder()
            .title(tr!("Datei wählen …"))
            .modal(true)
            .build();
        let filter = gtk::FileFilter::new();
        filter.add_suffix("json");
        if !json_only {
            filter.add_suffix("txt");
            filter.add_suffix("tsv");
        }
        filter.set_name(Some(tr!("Wortliste")));
        let filters = gio::ListStore::new::<gtk::FileFilter>();
        filters.append(&filter);
        picker.set_filters(Some(&filters));
        let file = picker.open_future(Some(&window)).await;
        if !current(&app, &window, epoch) {
            return;
        }
        match file {
            Ok(file)
                if file.is_native()
                    && let Some(path) = file
                        .path()
                        .and_then(|p| p.into_os_string().into_string().ok()) =>
            {
                done(path)
            }
            Err(e)
                if e.matches(gtk::DialogError::Dismissed)
                    || e.matches(gtk::DialogError::Cancelled) => {}
            _ => gtk::AlertDialog::builder()
                .message(tr!("Die Datei konnte nicht geöffnet werden."))
                .build()
                .show(Some(&window)),
        }
    });
}

pub(super) fn import(list: &Rc<List>) {
    if !allowed(&list.app) {
        return;
    }
    let (window, body) = sheet(&list.app.window(), tr!("Wortliste importieren"), 560);
    window.set_default_height(418);
    body.append(&heading(&list.name()));
    let tip = hint(tr!(
        "Eine Schreibweise je Zeile oder „Spokelo, Spo kello => Spokello“. Du kannst auch JSON von MCP einfügen."
    ));
    tip.set_max_width_chars(58);
    body.append(&tip);
    let source = editor_view(tr!("Wortliste"));
    source.set_monospace(true);
    let area = scroll(&source);
    area.set_min_content_height(128);
    body.append(&area);
    let message = hint(tr!(
        "TXT, TSV oder JSON · bis 500 Zeilen und 256 KiB. Pro Projekt sind mit den allgemeinen Begriffen bis zu 256 Ersetzungen möglich."
    ));
    message.set_max_width_chars(56);
    body.append(&message);
    let actions = row(8);
    actions.append(&dismiss(&window, tr!("Abbrechen")));
    actions.append(&filler());
    let preview = glib::clone!(
        #[weak]
        window,
        #[weak]
        list,
        #[weak]
        message,
        move |op: &str, mut data: Value| {
            if !window.is_visible() || !allowed(&list.app) {
                return;
            }
            data["projectId"] = list.project();
            match list.app.call(op, data) {
                Ok(rows) => review(&list, rows, Some(&window)),
                Err(e) => message.set_text(&e),
            }
        }
    );
    let open = preview.clone();
    actions.append(&button(
        tr!("Datei wählen …"),
        glib::clone!(
            #[weak]
            list,
            #[weak]
            window,
            move || {
                let open = open.clone();
                pick(&list.app, &window, false, move |path| {
                    open("dictionaryFile", json!({"path":path}))
                })
            }
        ),
    ));
    actions.append(&primary(tr!("Vorschau"), move || {
        preview(
            "dictionaryPreview",
            json!({"source":all_text(&source.buffer())}),
        );
    }));
    body.append(&actions);
    window.present();
}

impl List {
    fn name(&self) -> String {
        let id = self.project();
        if id.is_null() {
            tr!("Allgemein").to_owned()
        } else {
            projects::name(&self.projects, &id).to_owned()
        }
    }
}

pub(super) fn export(list: &Rc<List>) {
    if !allowed(&list.app) {
        return;
    }
    match list.words(0, list.offset.get().clamp(1, 500)) {
        Err(e) => list.app.notice(&e),
        Ok(mut values) => {
            values.retain(|item| {
                item["origin"] == "manual" && item["enabled"] == true && item["blocked"] == false
            });
            review(list, Value::Array(values), None)
        }
    }
}

fn pair(word: &Value) -> String {
    let alias = field(word, "alias");
    let term = field(word, "term");
    if alias.is_empty() {
        term.to_owned()
    } else {
        format!("{alias} → {term}")
    }
}

fn review(list: &Rc<List>, words: Value, parent: Option<&gtk::Window>) {
    let exporting = parent.is_none();
    let caption = if exporting {
        tr!("Für MCP exportieren")
    } else {
        tr!("Wortliste importieren")
    };
    let (window, body) = if let Some(window) = parent {
        sheet(window, caption, 560)
    } else {
        sheet(&list.app.window(), caption, 560)
    };
    window.set_default_height(440);
    let words = words.as_array().cloned().unwrap_or_default();
    body.append(&heading(&list.name()));
    let detail = hint(if words.is_empty() {
        tr!("Keine aktiven Begriffe in dieser Ansicht.")
    } else if exporting {
        tr!(
            "Wähle aktive Begriffe aus. Die Datei enthält nur die Schreibweisen und ihre erkannten Formen."
        )
    } else {
        tr!("Nur markierte Zeilen werden aktiv. Prüfe abweichende Projektbegriffe einzeln.")
    });
    detail.set_max_width_chars(56);
    body.append(&detail);
    let items = column(0);
    let mut choices = Vec::new();
    let go = gtk::Button::new();
    go.add_css_class("primary");
    let count = Rc::new(Cell::new(0usize));
    let update = glib::clone!(
        #[weak]
        go,
        #[strong]
        count,
        move || {
            let n = count.get();
            go.set_label(&if exporting {
                tr!("Exportieren ({0}) …", n)
            } else {
                tr!("Übernehmen ({0})", n)
            });
            go.set_sensitive(n > 0)
        }
    );
    for (i, word) in words.iter().enumerate() {
        let kind = field(word, "status");
        let enabled = kind == "new";
        let allowed = exporting || enabled || kind == "override";
        let action = gtk::CheckButton::builder()
            .active(enabled)
            .sensitive(allowed)
            .build();
        let title = if kind == "invalid" {
            tr!("Zeile {0}", i + 1)
        } else {
            pair(word)
        };
        accessible(&action, &title);
        let inner = row(10);
        let texts = column(3);
        texts.set_hexpand(true);
        texts.append(&label(&title));
        if kind == "override" {
            texts.append(&hint(&tr!("Allgemein gilt „{0}“.", pair(&word["general"]))));
        }
        inner.append(&texts);
        if !exporting {
            inner.append(&hint(match kind {
                "new" => tr!("Neu"),
                "existing" => tr!("Schon vorhanden"),
                "override" => tr!("Nur im Projekt"),
                "duplicate" => tr!("Doppelt"),
                "conflict" => tr!("Konflikt"),
                "blocked" => tr!("Gesperrt"),
                _ => tr!("Ungültig"),
            }));
        }
        action.set_child(Some(&inner));
        pad(&action, 4, 7);
        if i > 0 {
            items.append(&rule())
        }
        items.append(&action);
        if allowed {
            if enabled {
                count.set(count.get() + 1);
            }
            let update = update.clone();
            action.connect_toggled(glib::clone!(
                #[strong]
                count,
                move |s| {
                    count.set(if s.is_active() {
                        count.get() + 1
                    } else {
                        count.get().saturating_sub(1)
                    });
                    update()
                }
            ));
            choices.push((i, action))
        }
    }
    update();
    body.append(&scroll(&items));
    let controls = row(8);
    controls.append(&dismiss(
        &window,
        if exporting {
            tr!("Abbrechen")
        } else {
            tr!("Zurück")
        },
    ));
    controls.append(&filler());
    let parent = parent.map(gtk::Window::downgrade);
    go.connect_clicked(glib::clone!(
        #[weak]
        window,
        #[weak]
        list,
        move |_| {
            if !allowed(&list.app) || !window.is_visible() {
                return;
            }
            let chosen = choices
                .iter()
                .filter(|(_, c)| c.is_active())
                .map(|(i, _)| words[*i].clone())
                .collect::<Vec<_>>();
            if chosen.is_empty() {
                return;
            }
            if exporting {
                save(&list, &window, chosen);
            } else {
                match list.app.call(
                    "dictionaryApply",
                    json!({"rows":chosen, "projectId":list.project()}),
                ) {
                    Ok(_) => {
                        window.close();
                        if let Some(original) = parent.as_ref().and_then(|p| p.upgrade()) {
                            original.close()
                        }
                        list.search.set_text("");
                        list.reload()
                    }
                    Err(e) => detail.set_text(&e),
                }
            }
        }
    ));
    controls.append(&go);
    body.append(&controls);
    window.present();
}

fn save(list: &List, window: &gtk::Window, choices: Vec<Value>) {
    let app = list.app.clone();
    let window = window.clone();
    let epoch = app.0.epoch.get();
    let project = list.project();
    glib::spawn_future_local(async move {
        let picker = gtk::FileDialog::builder()
            .modal(true)
            .title(tr!("Für MCP exportieren"))
            .initial_name("Spokello.json")
            .build();
        let result = picker.save_future(Some(&window)).await;
        if !current(&app, &window, epoch) {
            return;
        }
        let failed = || {
            gtk::AlertDialog::builder()
                .message(tr!("Die Wortliste konnte nicht exportiert werden."))
                .build()
                .show(Some(&window))
        };
        let destination = match result {
            Ok(file)
                if file.is_native()
                    && file.path().is_some_and(|p| {
                        p.extension()
                            .is_some_and(|x| x.eq_ignore_ascii_case("json"))
                    }) =>
            {
                file
            }
            Err(e)
                if e.matches(gtk::DialogError::Dismissed)
                    || e.matches(gtk::DialogError::Cancelled) =>
            {
                return;
            }
            _ => return failed(),
        };
        let ids = choices.iter().map(|w| &w["id"]).collect::<Vec<_>>();
        let Ok(data) = app.call("dictionaryExport", json!({"projectId":project,"ids":ids})) else {
            return failed();
        };
        let Some(entries) = data["entries"].as_array() else {
            return failed();
        };
        if entries.len() != choices.len()
            || entries.iter().any(|e| {
                !choices
                    .iter()
                    .any(|w| w["term"] == e["term"] && w["alias"] == e["alias"])
            })
        {
            return failed();
        }
        let flags = gio::FileCreateFlags::PRIVATE | gio::FileCreateFlags::REPLACE_DESTINATION;
        let saved = destination
            .replace_contents_future(data.to_string().into_bytes(), None, false, flags)
            .await;
        if !current(&app, &window, epoch) {
            return;
        }
        if saved.is_ok() {
            window.close()
        } else {
            failed()
        }
    });
}

pub(super) fn configure(app: &App) {
    if !allowed(app) {
        return;
    }
    let (window, body) = sheet(&app.window(), tr!("MCP einrichten"), 540);
    window.set_default_height(424);
    let intro = hint(tr!(
        "MCP kann Wortlisten vorschlagen. Einträge prüfst und bestätigst du hier beim Import."
    ));
    intro.set_max_width_chars(57);
    body.append(&intro);
    let config = editor_view("Codex · config.toml");
    config.set_monospace(true);
    config.set_editable(false);
    let info = hint(tr!(
        "Mit einer Liste kann der Client die Datei durchsuchen und Treffer an seinen Anbieter senden. Kein Zugriff auf Verlauf oder Notizen."
    ));
    info.set_max_width_chars(57);
    let error = hint("");
    error.set_max_width_chars(58);
    let copy = primary(
        tr!("Konfiguration kopieren"),
        glib::clone!(
            #[strong]
            app,
            #[weak]
            config,
            move || {
                if allowed(&app) {
                    app.copy(&all_text(&config.buffer()))
                }
            }
        ),
    );
    let show = glib::clone!(
        #[weak]
        config,
        #[weak]
        error,
        #[weak]
        copy,
        #[strong]
        app,
        move |request: Value| {
            if !allowed(&app) {
                return;
            }
            match app.call("dictionaryConfig", request) {
                Ok(text) => {
                    config.buffer().set_text(text.as_str().unwrap_or(""));
                    error.set_visible(false);
                    copy.set_sensitive(text.is_string())
                }
                Err(e) => {
                    config.buffer().set_text("");
                    error.set_text(&e);
                    error.set_visible(true);
                    copy.set_sensitive(false)
                }
            }
        }
    );
    show(json!({}));
    let select = row(8);
    let reset = show.clone();
    select.append(&button(tr!("Nur Vorschläge"), move || reset(json!({}))));
    select.append(&button(
        tr!("Exportierte Liste wählen …"),
        glib::clone!(
            #[weak]
            window,
            #[strong]
            app,
            move || {
                let show = show.clone();
                pick(&app, &window, true, move |path| show(json!({"path":path})))
            }
        ),
    ));
    body.append(&select);
    body.append(&info);
    body.append(&heading("Codex · config.toml"));
    body.append(&scroll(&config));
    body.append(&error);
    let actions = row(8);
    actions.append(&dismiss(&window, tr!("Abbrechen")));
    actions.append(&filler());
    actions.append(&copy);
    body.append(&actions);
    window.present();
}
