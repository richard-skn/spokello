use super::*;
use preferences::{LIVE, model_title, provider};
use whisperless_core::{
    BATCH_MODELS, CHAT_MODELS, LOCAL_MODELS, TEXT_MODELS, text_credential_model,
};

const TASKS: [Task; 3] = [Task::Dictation, Task::Note, Task::Meeting];
const LANGUAGES: &[(&str, &str)] = &[
    ("de", "Deutsch"),
    ("en", "Englisch"),
    ("fr", "Französisch"),
    ("es", "Spanisch"),
    ("it", "Italienisch"),
    ("nl", "Niederländisch"),
    ("pt", "Portugiesisch"),
    ("pl", "Polnisch"),
    ("tr", "Türkisch"),
    ("da", "Dänisch"),
    ("sv", "Schwedisch"),
    ("fi", "Finnisch"),
    ("el", "Griechisch"),
    ("ro", "Rumänisch"),
    ("uk", "Ukrainisch"),
    ("ru", "Russisch"),
    ("ar", "Arabisch"),
    ("hi", "Hindi"),
    ("ja", "Japanisch"),
    ("ko", "Koreanisch"),
    ("zh", "Chinesisch"),
];

fn model_label(id: &str) -> String {
    if id == LIVE {
        return "OpenAI · Live".into();
    }
    let title = model_title(id).trim_start_matches("openai/");
    format!("{} · {title}", i18n::text(provider(id)))
}

fn picker(
    label: &str,
    choices: Vec<(String, String)>,
    active: &str,
    action: impl Fn(&str) + 'static,
) -> gtk::DropDown {
    let selected = choices
        .iter()
        .position(|(id, _)| id == active)
        .unwrap_or_default();
    let (ids, titles): (Vec<_>, Vec<_>) = choices.into_iter().unzip();
    let names = titles.iter().map(String::as_str).collect::<Vec<_>>();
    let menu = select(label, &names, selected, move |i| action(&ids[i]));
    if names.len() > 8 {
        searchable(&menu);
    }
    menu.set_tooltip_text(Some(names[selected]));
    menu
}

impl App {
    pub(crate) fn task_picker(&self) -> gtk::Box {
        let app = self.clone();
        let tasks = segmented(
            tr!("Aufgabe"),
            &[tr!("Diktate"), tr!("Notizen"), tr!("Meetings")],
            self.0.task.get() as usize,
            move |i| {
                app.0.task.set(TASKS[i]);
                app.refresh()
            },
        );
        tasks.set_halign(Align::Start);
        tasks.set_sensitive(!self.busy());
        tasks
    }

    pub(crate) fn audio_page(&self) -> gtk::Box {
        let page = column(14);
        page.append(&self.microphone());
        page.append(&self.meter_controls());
        let toolbar = row(10);
        let tasks = self.task_picker();
        tasks.set_hexpand(true);
        toolbar.append(&tasks);
        let app = self.clone();
        let manage = button(tr!("Anbieter"), move || app.go(Page::Account));
        manage.set_sensitive(!self.busy());
        toolbar.append(&manage);
        page.append(&toolbar);
        let panel = panel();
        self.processing_options(&panel);
        panel.set_sensitive(!self.busy());
        page.append(&panel);
        page
    }

    pub(crate) fn processing_options(&self, panel: &gtk::Box) {
        let task = self.0.task.get();
        let prefs = self.prefs();
        let p = prefs.for_task(task);
        let mut models = Vec::new();
        let mut active = p.model.as_str();
        if let Some(settings) = prefs.options(task) {
            models.push(("".into(), tr!("Wie bei Diktaten").into()));
            if settings.speech.is_none() {
                active = ""
            }
        }
        for id in BATCH_MODELS
            .iter()
            .copied()
            .chain((task != Task::Meeting).then_some(LIVE))
        {
            models.push((id.into(), model_label(id)));
        }
        let catalog = self.call("localModels", Value::Null).unwrap_or_default();
        for m in LOCAL_MODELS {
            if p.model == m.id
                || catalog["models"]
                    .as_array()
                    .into_iter()
                    .flatten()
                    .any(|v| v["id"] == m.id && v["sizeOK"] == true)
            {
                models.push((m.id.into(), model_label(m.id)));
            }
        }
        let app = self.clone();
        let model = picker(tr!("Sprachmodell"), models, active, move |id| {
            app.choose_speech(task, (!id.is_empty()).then_some(id))
        });
        let detail = if active.is_empty() {
            model_label(&p.model)
        } else {
            String::new()
        };
        item(
            panel,
            "audio-input-microphone-symbolic",
            tr!("Sprachmodell"),
            &detail,
            &model,
        );
        self.language_picker(panel, &p, task);
        if provider(&p.model) == "OpenAI" && task != Task::Meeting && !active.is_empty() {
            let app = self.clone();
            let fallback = if task == Task::Note {
                let file = prefs.file_model();
                if provider(file) == "OpenAI" {
                    file.to_owned()
                } else {
                    BATCH_MODELS[0].into()
                }
            } else {
                p.file_model().to_owned()
            };
            item(
                panel,
                "media-record-symbolic",
                tr!("Live-Vorschau"),
                if p.model == LIVE {
                    tr!("Audio wird beim Sprechen übertragen.")
                } else {
                    ""
                },
                &switch(tr!("Live-Vorschau"), p.model == LIVE, move |on| {
                    app.choose_speech(task, Some(if on { LIVE } else { &fallback }))
                }),
            );
        }
        if p.model == LIVE {
            let app = self.clone();
            let delays = ["low", "medium", "high"];
            item(
                panel,
                "preferences-system-time-symbolic",
                tr!("Live-Tempo"),
                "",
                &select(
                    tr!("Live-Tempo"),
                    &[tr!("Schnell"), tr!("Ausgewogen"), tr!("Genau")],
                    delays.iter().position(|d| *d == p.live_delay).unwrap_or(1),
                    move |i| {
                        if !app.save(|p| p.assign_delay(task, delays[i])) {
                            app.refresh()
                        }
                    },
                ),
            );
            if crate::capture::live_recovery_allowed(&self.settings()) {
                let app = self.clone();
                let name = tr!("Live-Diktat bei Fehler retten");
                item(
                    panel,
                    "view-refresh-symbolic",
                    name,
                    tr!(
                        "Bis zu 2 Minuten im Arbeitsspeicher. Erneutes Senden nur nach Bestätigung."
                    ),
                    &switch(name, !p.disable_live_recovery, move |on| {
                        if !app.save(|p| p.disable_live_recovery = !on) {
                            app.refresh();
                        } else if !on {
                            app.discard_live_recovery();
                        }
                    }),
                );
            }
        }
        if task == Task::Dictation && p.local() {
            return;
        }
        let (title, off) = match task {
            Task::Dictation => (tr!("Nachbearbeitung"), tr!("Aus")),
            Task::Note => (tr!("Zusammenfassung"), tr!("Lokale Stichpunkte")),
            Task::Meeting => (tr!("Analyse"), tr!("Lokale Vorschläge")),
        };
        let mut texts = vec![(String::new(), off.into())];
        for id in TEXT_MODELS.iter().chain(CHAT_MODELS) {
            texts.push((id.to_string(), model_label(id)));
        }
        let app = self.clone();
        let selected = prefs.text_for(task);
        item(
            panel,
            "document-edit-symbolic",
            title,
            "",
            &picker(title, texts, selected, move |id| app.choose_text(task, id)),
        );
        if task == Task::Meeting && !selected.is_empty() {
            let app = self.clone();
            let target = provider(selected);
            item(
                panel,
                "system-run-symbolic",
                tr!("Automatisch analysieren"),
                &tr!("Nach der Transkription geht der Text an {0}.", target),
                &switch(
                    tr!("Automatisch analysieren"),
                    prefs.analyze_meetings,
                    move |on| {
                        if !on {
                            if !app.save(|p| p.analyze_meetings = false) {
                                app.refresh()
                            }
                            return;
                        }
                        app.refresh();
                        let confirm_app = app.clone();
                        let epoch = app.0.epoch.get();
                        confirm(
                            &app.window(),
                            tr!("Automatische Analyse aktivieren?"),
                            &tr!(
                                "Künftige Meetingtexte gehen nach deiner Transkriptionsfreigabe an {0}. Es können Kosten entstehen.",
                                target
                            ),
                            tr!("Aktivieren"),
                            move || {
                                if confirm_app.0.epoch.get() == epoch
                                    && !confirm_app.locked()
                                    && !confirm_app.busy()
                                    && confirm_app.save(|p| p.analyze_meetings = true)
                                {
                                    confirm_app.refresh()
                                }
                            },
                        );
                    },
                ),
            );
        }
    }

    fn language_picker(&self, panel: &gtk::Box, p: &Prefs, task: Task) {
        let inherited = p.options(task).is_some_and(|s| s.languages.is_none());
        let mut choices = vec![];
        if task != Task::Dictation {
            choices.push(("inherit".into(), tr!("Wie bei Diktaten").into()));
        }
        choices.push((String::new(), tr!("Automatisch").into()));
        let active = if inherited {
            "inherit".into()
        } else {
            p.recognition_languages().join(",")
        };
        if p.multiple_languages() {
            choices.push(("de,en".into(), tr!("Deutsch & Englisch").into()))
        }
        choices.extend(
            LANGUAGES
                .iter()
                .map(|(id, title)| (id.to_string(), i18n::text(title).to_string())),
        );
        if !choices.iter().any(|(id, _)| id == &active) {
            choices.push((active.clone(), active.clone()));
        }
        let detail = if p.recognition_languages().is_empty() && !p.languages.is_empty() {
            tr!("Automatisch, da dieses Modell nur eine Sprache akzeptiert.")
        } else {
            ""
        };
        let app = self.clone();
        item(
            panel,
            "preferences-desktop-locale-symbolic",
            tr!("Sprache"),
            detail,
            &picker(tr!("Sprache"), choices, &active, move |id| {
                let codes = (id != "inherit").then(|| {
                    id.split(',')
                        .filter(|s| !s.is_empty())
                        .map(String::from)
                        .collect()
                });
                app.save(|p| p.assign_languages(task, codes));
                app.refresh()
            }),
        );
    }

    // A dropdown selection is provisional until the key or local model is ready.
    // A stale result must never change the newly selected page or an active capture.
    fn verify_route(&self, model: &str, change: impl FnOnce(&mut Prefs) + 'static) {
        if self.busy() || self.locked() {
            return;
        }
        let id = model.to_owned();
        let engine = self.engine();
        let app = self.clone();
        let local = id.starts_with("local/");
        let operation = if local { "localReady" } else { "hasKey" };
        let name = provider(&id);
        self.0.checking_key.set(true);
        self.refresh();
        let epoch = self.0.epoch.get();
        if local {
            self.notice(tr!("Modell wird geprüft …"))
        }
        work(
            move || engine.call(operation, json!({"model":id})),
            move |result| {
                app.0.checking_key.set(false);
                if app.locked() || app.busy() {
                    return;
                }
                if app.0.epoch.get() != epoch {
                    return app.capture_redraw();
                }
                let error = match result {
                    Ok(Value::Bool(true)) => app.try_save(change).err(),
                    Ok(_) => Some(tr!(
                        "Verbinde {0} zuerst unter „Anbieter“. Deine Auswahl bleibt erhalten.",
                        name
                    )),
                    Err(reason) => Some(reason),
                };
                app.refresh();
                if let Some(reason) = error {
                    app.notice(&reason)
                }
            },
        )
    }

    pub(crate) fn choose_speech(&self, task: Task, id: Option<&str>) {
        if self.busy() || self.locked() {
            return;
        }
        let current = self.prefs();
        let mut next = current.clone();
        next.assign_speech(task, id);
        let model = next.speech_for(task).to_owned();
        let from = provider(current.speech_for(task));
        let to = provider(&model);
        let choice = id.map(String::from);
        let app = self.clone();
        let consent = from != to && to != "Lokal";
        if consent {
            self.refresh();
        }
        let epoch = self.0.epoch.get();
        let activate = move || {
            if app.0.epoch.get() == epoch {
                app.verify_route(&model, move |p| p.assign_speech(task, choice.as_deref()))
            }
        };
        if consent {
            confirm(
                &self.window(),
                &tr!("Zu {0} wechseln?", to),
                &tr!(
                    "Audio für diese Aufgabe und alle davon abhängigen Einstellungen wird an {0} gesendet.",
                    to
                ),
                tr!("Verwenden"),
                activate,
            );
        } else {
            activate()
        }
    }

    fn choose_text(&self, task: Task, id: &str) {
        if self.busy() || self.locked() {
            return;
        }
        if id.is_empty() {
            self.save(|p| p.assign_text(task, ""));
            self.refresh();
            return;
        }
        let Ok(model) = text_credential_model(id) else {
            return;
        };
        let id = id.to_owned();
        let app = self.clone();
        if task == Task::Dictation {
            self.refresh();
        }
        let epoch = self.0.epoch.get();
        let activate = move || {
            if app.0.epoch.get() == epoch {
                app.verify_route(model, move |p| p.assign_text(task, &id));
            }
        };
        if task == Task::Dictation {
            confirm(
                &self.window(),
                tr!("Diktate nachbearbeiten?"),
                &tr!(
                    "Der erkannte Text wird für die Nachbearbeitung an {0} gesendet. Es können Kosten entstehen.",
                    provider(model)
                ),
                tr!("Aktivieren"),
                activate,
            );
        } else {
            activate()
        }
    }
}
