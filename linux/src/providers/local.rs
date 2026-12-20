use super::*;

const FEATURED: [&str; 6] = [
    "local/tiny",
    "local/base",
    "local/small",
    "local/medium",
    "local/turbo",
    "local/large-v3",
];

#[derive(Clone, Copy)]
struct Device {
    memory_mb: u64,
    cpus: usize,
    disk: Option<u64>,
}

impl Device {
    fn current(dir: &std::path::Path) -> Self {
        #[cfg(target_os = "linux")]
        let memory_mb = {
            // SAFETY: sysconf only reads numeric kernel limits.
            let (pages, size) = unsafe {
                (
                    libc::sysconf(libc::_SC_PHYS_PAGES),
                    libc::sysconf(libc::_SC_PAGESIZE),
                )
            };
            if pages > 0 && size > 0 {
                (pages as u64).saturating_mul(size as u64) / 1_048_576
            } else {
                0
            }
        };
        #[cfg(windows)]
        let memory_mb = {
            use windows_sys::Win32::System::SystemInformation::{
                GlobalMemoryStatusEx, MEMORYSTATUSEX,
            };
            let mut memory = MEMORYSTATUSEX {
                dwLength: std::mem::size_of::<MEMORYSTATUSEX>() as u32,
                ..Default::default()
            };
            // SAFETY: the supplied, initialized buffer has the advertised size.
            if unsafe { GlobalMemoryStatusEx(&mut memory) } != 0 {
                memory.ullTotalPhys / 1_048_576
            } else {
                0
            }
        };
        let cpus = std::thread::available_parallelism().map_or(1, usize::from);
        let disk = gio::File::for_path(dir)
            .query_filesystem_info("filesystem::free", gio::Cancellable::NONE)
            .ok()
            .filter(|info| info.has_attribute("filesystem::free"))
            .map(|info| info.attribute_uint64("filesystem::free"));
        Self {
            memory_mb,
            cpus,
            disk,
        }
    }
    fn fits(self, size: u64) -> bool {
        self.disk
            .is_none_or(|free| free >= size.saturating_add(100_000_000))
    }
    fn advice(self, id: &str) -> &'static str {
        let estimate = match id.trim_start_matches("local/").split('-').next() {
            Some("tiny") => 273,
            Some("base") => 388,
            Some("small") => 852,
            Some("medium") => 2100,
            _ => 3900,
        };
        if self.memory_mb == 0 {
            tr!("Leistung unbekannt")
        } else if estimate * 3 > self.memory_mb || (estimate > 2000 && self.cpus < 6) {
            tr!("Kann langsam sein")
        } else if id == "local/small" {
            tr!("Empfohlen")
        } else if estimate > 2000 {
            tr!("Rechenintensiv")
        } else {
            tr!("Gut geeignet")
        }
    }
}

fn compatible(repo: &str) -> Option<&'static str> {
    // Results never supply download URLs. Use only the pinned GGML catalog.
    match repo.strip_prefix("openai/whisper-")? {
        "large-v3-turbo" => Some("local/turbo"),
        family => FEATURED
            .into_iter()
            .find(|id| id.strip_prefix("local/") == Some(family)),
    }
}

fn matches_query(model: &Value, term: &str, all: bool) -> bool {
    if term.trim().is_empty() {
        return all
            || model["installed"] == true
            || FEATURED.contains(&model["id"].as_str().unwrap_or_default());
    }
    let haystack = format!("{} {} {}", model["name"], model["file"], model["id"])
        .to_lowercase()
        .replace('-', " ");
    term.to_lowercase()
        .replace("openai/", "")
        .replace("ggerganov/whisper.cpp", "whisper")
        .replace('-', " ")
        .split_whitespace()
        .all(|word| haystack.contains(word))
}

impl App {
    pub(super) fn local_models(&self, page: &gtk::Box, task: Task) {
        let mut catalog = match self.call("localModels", Value::Null) {
            Ok(c) => c,
            Err(e) => {
                page.append(&label(&e));
                return;
            }
        };
        let current = self.prefs().speech_for(task).to_owned();
        // A profile can reference a missing model outside the six recommendations.
        if let Some(models) = catalog["models"].as_array_mut() {
            models.sort_by_key(|m| m["id"] != current);
        }
        let catalog = Rc::new(catalog);
        let device = Device::current(&self.0.dir);
        let runtime = catalog["runtime"] == true;
        if !runtime {
            let message = if cfg!(windows) {
                tr!("whisper-cli.exe fehlt im Programmordner.")
            } else {
                tr!("Für lokale Erkennung fehlt whisper-cli.")
            };
            let l = label(message);
            l.add_css_class("callout");
            page.append(&l)
        }
        let tools = row(8);
        let search = gtk::SearchEntry::builder()
            .placeholder_text(tr!("Modell suchen"))
            .hexpand(true)
            .build();
        search.update_property(&[gtk::accessible::Property::Label(tr!("Modell suchen"))]);
        tools.append(&search);
        let online = gtk::Button::new();
        let content = row(7);
        content.append(&logo("Hugging Face"));
        let name = label("Hugging Face");
        name.set_wrap(false);
        content.append(&name);
        online.set_child(Some(&content));
        online.set_tooltip_text(Some(tr!("Den Suchbegriff an Hugging Face senden")));
        online.set_sensitive(false);
        tools.append(&online);
        page.append(&tools);

        let hub = column(7);
        hub.set_visible(false);
        page.append(&hub);
        let info = row(10);
        let memory = if device.memory_mb > 0 {
            tr!("{0} GB RAM · ", device.memory_mb.div_ceil(1024))
        } else {
            String::new()
        };
        let hardware = hint(&tr!("{0}{1} CPU-Threads · Schätzung", memory, device.cpus));
        hardware.set_hexpand(true);
        info.append(&hardware);
        let app = self.clone();
        let all = self.0.show_all_models.get();
        info.append(&button(
            if all {
                tr!("Empfehlungen")
            } else {
                tr!("Alle Modelle")
            },
            move || {
                app.0.show_all_models.set(!all);
                app.refresh()
            },
        ));
        page.append(&info);

        let area = column(9);
        page.append(&area);
        let app = self.clone();
        let rows = catalog.clone();
        let draw = move |area: &gtk::Box, query: &str| {
            clear(area);
            let grid = gtk::Grid::builder()
                .column_homogeneous(true)
                .column_spacing(10)
                .row_spacing(10)
                .build();
            let mut count = 0;
            for m in rows["models"].as_array().into_iter().flatten() {
                if m["downloading"] != true && !matches_query(m, query, all || m["id"] == current) {
                    continue;
                }
                let card = app.model_card(m, device, task, runtime);
                grid.attach(&card, count % 2, count / 2, 1, 1);
                count += 1;
            }
            if count == 0 {
                area.append(&hint(tr!("Kein passendes Whisper-Modell im Katalog.")))
            } else {
                area.append(&grid)
            }
        };
        draw(&area, "");
        let request = Rc::new(Cell::new(0u64));
        let pending = Rc::new(Cell::new(false));
        let generation = request.clone();
        let busy = pending.clone();
        let area = area.downgrade();
        let hub_list = hub.downgrade();
        let submit = online.downgrade();
        search.connect_search_changed(move |s| {
            generation.set(generation.get().wrapping_add(1));
            if let (Some(area), Some(hub), Some(button)) =
                (area.upgrade(), hub_list.upgrade(), submit.upgrade())
            {
                clear(&hub);
                hub.set_visible(false);
                let value = s.text();
                button.set_sensitive(!busy.get() && (2..=80).contains(&value.trim().len()));
                draw(&area, value.as_str());
            }
        });
        let click = online.downgrade();
        search.connect_activate(move |_| {
            if let Some(b) = click.upgrade()
                && b.is_sensitive()
            {
                b.emit_clicked()
            }
        });
        let field = search.downgrade();
        let dest = hub.downgrade();
        let app = self.clone();
        online.connect_clicked(move |button| {
            let (Some(search), Some(hub)) = (field.upgrade(), dest.upgrade()) else {
                return;
            };
            if app.locked() || pending.replace(true) {
                return;
            }
            let term = search.text().trim().to_string();
            let orig = term.clone();
            let seq = request.get();
            let request = request.clone();
            let pending = pending.clone();
            let engine = app.engine();
            let app = app.clone();
            let catalog = catalog.clone();
            let dest = dest.clone();
            let field = field.clone();
            button.set_sensitive(false);
            let weak = button.downgrade();
            clear(&hub);
            hub.set_visible(true);
            hub.append(&hint(tr!("Suche auf Hugging Face …")));
            work(
                move || engine.call("searchHub", json!({"query":term})),
                move |result| {
                    pending.set(false);
                    let (Some(button), Some(hub), Some(search)) =
                        (weak.upgrade(), dest.upgrade(), field.upgrade())
                    else {
                        return;
                    };
                    button.set_sensitive((2..=80).contains(&search.text().trim().len()));
                    if app.locked() || request.get() != seq || search.text().trim() != orig {
                        return;
                    }
                    clear(&hub);
                    let list = panel();
                    match result {
                        Err(error) => hub.append(&hint(&error)),
                        Ok(data) => {
                            for x in data.as_array().into_iter().flatten() {
                                let Some(repo) = x["id"].as_str() else {
                                    continue;
                                };
                                let action = row(6);
                                let link = gtk::LinkButton::with_label(
                                    &format!("https://huggingface.co/{repo}"),
                                    tr!("Details"),
                                );
                                action.append(&link);
                                let mut detail = tr!("Anderes Format").to_owned();
                                if let Some(id) = compatible(repo)
                                    && let Some(model) = catalog["models"]
                                        .as_array()
                                        .into_iter()
                                        .flatten()
                                        .find(|v| v["id"] == id)
                                {
                                    let size = model["bytes"].as_u64().unwrap_or_default();
                                    if model["installed"] == true {
                                        detail = tr!("Installiert").into()
                                    } else {
                                        detail = format!("GGML · {} MB", size / 1_000_000);
                                        let app = app.clone();
                                        let load = button_for_download(
                                            &app,
                                            id,
                                            runtime && device.fits(size),
                                        );
                                        action.append(&load);
                                    }
                                }
                                item(&list, "", repo, &detail, &action);
                            }
                            if list.first_child().is_none() {
                                hub.append(&hint(tr!("Keine weiteren Treffer auf Hugging Face.")))
                            } else {
                                hub.append(&list)
                            }
                        }
                    }
                },
            )
        });
    }

    fn model_card(&self, m: &Value, device: Device, task: Task, runtime: bool) -> gtk::Box {
        let card = panel();
        card.set_hexpand(true);
        let content = column(6);
        pad(&content, 14, 12);
        card.append(&content);
        let id = m["id"].as_str().unwrap_or_default();
        let title = label(model_title(id));
        title.add_css_class("label-strong");
        title.set_ellipsize(gtk::pango::EllipsizeMode::End);
        title.set_tooltip_text(Some(model_title(id)));
        content.append(&title);
        let size = m["bytes"].as_u64().unwrap_or_default();
        let installed = m["installed"] == true;
        let p = self.prefs();
        let active = p.speech_for(task) == id;
        let assigned = [Task::Dictation, Task::Note, Task::Meeting]
            .into_iter()
            .any(|t| p.speech_for(t) == id);
        let advice = if installed && m["sizeOK"] != true {
            tr!("Datei unvollständig")
        } else if !installed && !device.fits(size) {
            tr!("Zu wenig Speicher")
        } else {
            device.advice(id)
        };
        content.append(&hint(&format!("{} MB · {advice}", size / 1_000_000)));
        let actions = row(6);
        let model = id.to_owned();
        let app = self.clone();
        if installed {
            let use_model = button(
                if active {
                    tr!("Aktiv · Prüfen")
                } else {
                    tr!("Verwenden")
                },
                move || app.choose_speech(task, Some(&model)),
            );
            use_model.set_sensitive(runtime && m["sizeOK"] == true);
            actions.append(&use_model);
            let app = self.clone();
            let model = id.to_owned();
            let remove = icon_button("user-trash-symbolic", tr!("Modell entfernen"), move || {
                let app = app.clone();
                let id = model.clone();
                let epoch = app.0.epoch.get();
                confirm(
                    &app.window(),
                    tr!("Lokales Modell entfernen?"),
                    tr!("Ein erneuter Download ist jederzeit möglich."),
                    tr!("Entfernen"),
                    move || {
                        if app.busy() || app.locked() || app.0.epoch.get() != epoch {
                            return;
                        }
                        match app.call("removeLocalModel", json!({"model":id})) {
                            Ok(_) => app.refresh(),
                            Err(e) => app.notice(&e),
                        }
                    },
                )
            });
            if assigned && m["sizeOK"] == true {
                remove.set_sensitive(false);
                remove.set_tooltip_text(Some(tr!(
                    "Wähle zuerst für alle Aufgaben ein anderes Modell."
                )));
            }
            actions.append(&remove);
        } else if self.0.downloaded.borrow().as_str() == id {
            let progress = hint(tr!("Lädt …"));
            progress.set_wrap(false);
            actions.append(&progress);
            let model_id = model.clone();
            let weak = progress.downgrade();
            let state = Rc::downgrade(&self.0);
            glib::timeout_add_local(Duration::from_millis(650), move || {
                let (Some(state), Some(label)) = (state.upgrade(), weak.upgrade()) else {
                    return glib::ControlFlow::Break;
                };
                if let Ok(c) = state.engine.call("localModels", Value::Null)
                    && let Some(file) = c["models"]
                        .as_array()
                        .into_iter()
                        .flatten()
                        .find(|x| x["id"] == model_id)
                {
                    label.set_text(&format!(
                        "{} MB",
                        file["received"].as_u64().unwrap_or(0) / 1_000_000
                    ));
                }
                glib::ControlFlow::Continue
            });
            actions.append(&button(tr!("Abbrechen"), move || {
                let _ = app.call("cancelDownload", json!({"model":model}));
            }))
        } else {
            actions.append(&button_for_download(self, id, runtime && device.fits(size)));
            if active {
                let selected = hint(tr!("Ausgewählt"));
                selected.set_wrap(false);
                actions.append(&selected);
            }
        }
        actions.set_sensitive(!self.busy());
        content.append(&actions);
        card
    }
}
fn button_for_download(app: &App, id: &str, enabled: bool) -> gtk::Button {
    let model = id.to_owned();
    let start = app.clone();
    let download = button(tr!("Laden"), move || start.download(&model));
    download.set_sensitive(enabled && !app.busy() && app.0.downloaded.borrow().is_empty());
    download
}
