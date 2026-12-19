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
    format!("{} · {title}", provider(id))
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
            "Aufgabe",
            &["Diktate", "Notizen", "Meetings"],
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
        let manage = button("Anbieter", move || app.go(Page::Account));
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
            models.push(("".into(), "Wie bei Diktaten".into()));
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
        let model = picker("Sprachmodell", models, active, move |id| {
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
            "Sprachmodell",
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
                "Live-Vorschau",
                if p.model == LIVE {
                    "Audio wird beim Sprechen übertragen."
                } else {
                    ""
                },
                &switch("Live-Vorschau", p.model == LIVE, move |on| {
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
                "Live-Tempo",
                "",
                &select(
                    "Live-Tempo",
                    &["Schnell", "Ausgewogen", "Genau"],
                    delays.iter().position(|d| *d == p.live_delay).unwrap_or(1),
                    move |i| {
                        if !app.save(|p| p.assign_delay(task, delays[i])) {
                            app.refresh()
                        }
                    },
                ),
            );
        }
        if task == Task::Dictation && p.local() {
            return;
        }
        let (title, off) = match task {
            Task::Dictation => ("Nachbearbeitung", "Aus"),
            Task::Note => ("Zusammenfassung", "Lokale Stichpunkte"),
            Task::Meeting => ("Analyse", "Lokale Vorschläge"),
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
                "Automatisch analysieren",
                &format!("Nach der Transkription geht der Text an {target}."),
                &switch(
                    "Automatisch analysieren",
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
                            "Automatische Analyse aktivieren?",
                            &format!(
                                "Künftige Meetingtexte gehen nach deiner Transkriptionsfreigabe an {target}. Es können Kosten entstehen."
                            ),
                            "Aktivieren",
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
            choices.push(("inherit".into(), "Wie bei Diktaten".into()));
        }
        choices.push((String::new(), "Automatisch".into()));
        let active = if inherited {
            "inherit".into()
        } else {
            p.recognition_languages().join(",")
        };
        if p.multiple_languages() {
            choices.push(("de,en".into(), "Deutsch & Englisch".into()))
        }
        choices.extend(
            LANGUAGES
                .iter()
                .map(|(id, title)| (id.to_string(), title.to_string())),
        );
        if !choices.iter().any(|(id, _)| id == &active) {
            choices.push((active.clone(), active.clone()));
        }
        let detail = if p.recognition_languages().is_empty() && !p.languages.is_empty() {
            "Automatisch, da dieses Modell nur eine Sprache akzeptiert."
        } else {
            ""
        };
        let app = self.clone();
        item(
            panel,
            "preferences-desktop-locale-symbolic",
            "Sprache",
            detail,
            &picker("Sprache", choices, &active, move |id| {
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
            self.notice("Modell wird geprüft …")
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
                    Ok(_) => Some(format!(
                        "Verbinde {name} zuerst unter „Anbieter“. Deine Auswahl bleibt erhalten."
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
                &format!("Zu {to} wechseln?"),
                &format!(
                    "Audio für diese Aufgabe und alle davon abhängigen Einstellungen wird an {to} gesendet."
                ),
                "Verwenden",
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
                "Diktate nachbearbeiten?",
                &format!(
                    "Der erkannte Text wird für die Nachbearbeitung an {} gesendet. Es können Kosten entstehen.",
                    provider(model)
                ),
                "Aktivieren",
                activate,
            );
        } else {
            activate()
        }
    }
}
