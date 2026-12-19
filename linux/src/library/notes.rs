use super::*;
use crate::{Task, analysis, preferences::provider};

const PAGE_SIZE: usize = 80;

struct Editor {
    app: App,
    active: RefCell<Value>,
    loading: Cell<bool>,
    dirty: Cell<bool>,
    pending: RefCell<Option<glib::SourceId>>,
    revision: Cell<usize>,
    projects: RefCell<Vec<Value>>,
    search: gtk::SearchEntry,
    filter: gtk::DropDown,
    month: gtk::DropDown,
    months: RefCell<Vec<String>>,
    oldest: Cell<bool>,
    list: gtk::Box,
    project: gtk::DropDown,
    title: gtk::Entry,
    body: gtk::TextView,
    placeholder: gtk::Label,
    status: gtk::Label,
    count: gtk::Label,
    discard: gtk::Button,
    remove: gtk::Button,
    actions: gtk::Box,
    summary: gtk::Button,
}

pub fn notes(app: &App) -> gtk::Box {
    styles();
    let page = column(20);
    let editor = Rc::new(Editor {
        app: app.clone(),
        active: RefCell::new(Value::Null),
        loading: Cell::new(false),
        dirty: Cell::new(false),
        pending: RefCell::new(None),
        revision: Cell::new(0),
        projects: RefCell::new(vec![]),
        search: search("Notizen suchen"),
        filter: projects::picker("Notizen nach Projekt filtern"),
        month: projects::picker("Notizen nach Monat filtern"),
        months: RefCell::default(),
        oldest: Cell::default(),
        list: column(3),
        project: projects::picker("Projekt dieser Notiz"),
        title: gtk::Entry::builder()
            .has_frame(false)
            .placeholder_text("Titel")
            .width_chars(1)
            .build(),
        body: editor_view("Notiztext"),
        placeholder: hint("Schreibe oder diktiere deine Notiz …"),
        status: hint("Autosichern aktiv"),
        count: hint(""),
        discard: gtk::Button::with_label("Verwerfen"),
        remove: gtk::Button::from_icon_name("user-trash-symbolic"),
        actions: row(9),
        summary: gtk::Button::with_label("Zusammenfassen"),
    });
    let surface = column(0);
    surface.add_css_class("wl-notebook");
    surface.set_overflow(gtk::Overflow::Hidden);
    surface.set_vexpand(true);
    let split = row(0);
    split.append(&editor.sidebar());
    split.append(&gtk::Separator::new(gtk::Orientation::Vertical));
    split.append(&editor.workspace());
    surface.append(&split);
    page.append(&surface);

    editor.connect(&page);
    editor.reload_projects();
    let request = REQUEST.with(|queue| queue.take());
    match request {
        Some((id, _)) if id.is_empty() => editor.new_note(),
        Some((id, analyze)) => {
            if editor.open(&id) && analyze && editor.active.borrow()["origin"] == "meeting" {
                glib::idle_add_local_once(glib::clone!(
                    #[weak]
                    editor,
                    move || {
                        if editor.active.borrow()["id"] == id {
                            editor.propose("meeting", "Meeting analysieren")
                        }
                    }
                ));
            }
            editor.reload(false);
        }
        None => {
            editor.load(Value::Null);
            editor.reload(true);
        }
    }
    // The app owns this guard only while the editor is on screen. A failed save keeps it alive.
    app.before_leave(move || editor.flush());
    page
}

impl Editor {
    fn sidebar(self: &Rc<Self>) -> gtk::Box {
        let left = column(10);
        left.add_css_class("wl-notelist");
        left.set_width_request(208);
        left.set_hexpand(false);
        self.search.set_width_chars(10);
        self.search.set_max_width_chars(14);
        let header = row(6);
        self.search.set_hexpand(true);
        header.append(&self.search);
        let editor = self;
        header.append(&icon_button(
            "document-new-symbolic",
            "Neue Notiz",
            glib::clone!(
                #[weak]
                editor,
                move || editor.new_note()
            ),
        ));
        left.append(&header);
        let tools = row(5);
        self.filter.set_hexpand(true);
        tools.append(&self.filter);
        let editor = Rc::downgrade(self);
        tools.append(&icon_button(
            "folder-new-symbolic",
            "Projekte verwalten",
            move || {
                if let Some(editor) = editor.upgrade()
                    && editor.flush()
                {
                    projects::manage(
                        &editor.app,
                        glib::clone!(
                            #[weak]
                            editor,
                            move || {
                                editor.reload_projects();
                                editor.reload(false);
                            }
                        ),
                    );
                }
            },
        ));
        left.append(&tools);
        let dates = row(5);
        self.month.set_hexpand(true);
        dates.append(&self.month);
        let editor = self;
        dates.append(&order_button(
            &self.oldest,
            glib::clone!(
                #[weak]
                editor,
                move |oldest| {
                    editor.oldest.set(oldest);
                    editor.reload(false);
                }
            ),
        ));
        left.append(&dates);
        let viewport = scroll(&self.list);
        viewport.set_vexpand(true);
        viewport.set_propagate_natural_height(false);
        viewport.set_min_content_height(150);
        left.append(&viewport);
        left
    }

    fn workspace(self: &Rc<Self>) -> gtk::Box {
        let pane = column(11);
        pad(&pane, 17, 17);
        pane.set_hexpand(true);
        let tools = row(6);
        self.project.add_css_class("wl-project-picker");
        tools.append(&self.project);
        tools.append(&filler());
        tools.append(&self.app.note_mic(&self.body));
        let weak = Rc::downgrade(self);
        tools.append(&icon_button(
            "edit-copy-symbolic",
            "Notiztext oder Auswahl kopieren",
            move || {
                if let Some(editor) = weak.upgrade() {
                    let (text, _) = editor.passage();
                    if !text.is_empty() {
                        editor.app.copy(&text);
                    }
                }
            },
        ));
        self.remove.add_css_class("flat");
        self.remove.set_tooltip_text(Some("Notiz löschen"));
        accessible(&self.remove, "Notiz löschen");
        tools.append(&self.remove);
        pane.append(&tools);
        self.title.add_css_class("wl-note-title");
        accessible(&self.title, "Titel der Notiz");
        pane.append(&self.title);
        let overlay = gtk::Overlay::new();
        let viewport = scroll(&self.body);
        viewport.set_min_content_height(178);
        viewport.set_propagate_natural_height(false);
        viewport.set_vexpand(true);
        overlay.set_child(Some(&viewport));
        self.placeholder.set_halign(gtk::Align::Start);
        self.placeholder.set_valign(gtk::Align::Start);
        self.placeholder.set_can_target(false);
        self.placeholder.add_css_class("wl-note-empty");
        overlay.add_overlay(&self.placeholder);
        pane.append(&overlay);

        let status = row(5);
        self.status.set_hexpand(true);
        self.status.set_wrap(true);
        self.status.set_wrap_mode(pango::WrapMode::WordChar);
        self.status.set_max_width_chars(24);
        status.append(&self.status);
        self.discard.add_css_class("flat");
        self.discard.set_visible(false);
        status.append(&self.discard);
        status.append(&self.count);
        pane.append(&status);
        pane.append(&rule());

        self.actions.set_homogeneous(true);
        self.actions.add_css_class("note-actions");
        self.actions.set_halign(gtk::Align::Center);
        let editor = self;
        self.summary.connect_clicked(glib::clone!(
            #[weak]
            editor,
            move |_| {
                if editor.active.borrow()["origin"] == "meeting" {
                    editor.propose("meeting", "Meeting analysieren")
                } else {
                    editor.propose("summary", "Notiz zusammenfassen")
                }
            }
        ));
        self.actions.append(&self.summary);
        if !self.app.text_model().is_empty() && !self.app.private() {
            self.actions.append(&button(
                "KI-Prompt",
                glib::clone!(
                    #[weak]
                    editor,
                    move || editor.propose("prompt", "KI-Prompt")
                ),
            ));
        }
        pane.append(&self.actions);
        pane
    }

    fn connect(self: &Rc<Self>, page: &gtk::Box) {
        let editor = self;
        self.search.connect_search_changed(glib::clone!(
            #[weak]
            editor,
            move |_| editor.reload(false)
        ));
        self.filter.connect_selected_notify(glib::clone!(
            #[weak]
            editor,
            move |_| {
                if !editor.loading.get() {
                    editor.reload(false)
                }
            }
        ));
        self.month.connect_selected_notify(glib::clone!(
            #[weak]
            editor,
            move |_| {
                if !editor.loading.get() {
                    editor.reload(false)
                }
            }
        ));
        self.project.connect_selected_notify(glib::clone!(
            #[weak]
            editor,
            move |_| editor.changed()
        ));
        self.title.connect_changed(glib::clone!(
            #[weak]
            editor,
            move |_| editor.changed()
        ));
        self.title.connect_activate(glib::clone!(
            #[weak]
            editor,
            move |_| {
                editor.body.grab_focus();
            }
        ));
        let buffer = self.body.buffer();
        buffer.connect_changed(glib::clone!(
            #[weak]
            editor,
            move |_| editor.changed()
        ));
        buffer.connect_cursor_position_notify(glib::clone!(
            #[weak]
            editor,
            move |_| editor.metrics()
        ));
        buffer.connect_has_selection_notify(glib::clone!(
            #[weak]
            editor,
            move |_| editor.metrics()
        ));
        self.discard.connect_clicked(glib::clone!(
            #[weak]
            editor,
            move |_| editor.confirm_remove(true)
        ));
        self.remove.connect_clicked(glib::clone!(
            #[weak]
            editor,
            move |_| editor.confirm_remove(false)
        ));
        let shortcuts = gtk::EventControllerKey::new();
        shortcuts.set_propagation_phase(gtk::PropagationPhase::Capture);
        shortcuts.connect_key_pressed(glib::clone!(
            #[weak]
            editor,
            #[upgrade_or]
            glib::Propagation::Proceed,
            move |_, key, _, state| {
                if !state.contains(gdk::ModifierType::CONTROL_MASK) || editor.app.locked() {
                    return glib::Propagation::Proceed;
                }
                match key {
                    gdk::Key::f => {
                        editor.search.grab_focus();
                    }
                    gdk::Key::n => editor.new_note(),
                    gdk::Key::s => {
                        editor.flush();
                    }
                    _ => return glib::Propagation::Proceed,
                }
                glib::Propagation::Stop
            }
        ));
        page.add_controller(shortcuts);
    }

    fn reload_projects(&self) {
        let list = match projects::all(&self.app) {
            Ok(items) => items,
            Err(message) => {
                self.app.notice(&message);
                return;
            }
        };
        let filter = self
            .filter
            .selected()
            .checked_sub(1)
            .filter(|index| *index < gtk::INVALID_LIST_POSITION - 1)
            .map(|index| projects::selected(&self.projects.borrow(), index));
        self.loading.set(true);
        projects::fill(&self.filter, &list, true);
        projects::fill(&self.project, &list, false);
        self.filter
            .set_selected(filter.map_or(0, |id| projects::selection(&list, &id) + 1));
        let mut note = self.active.borrow_mut();
        let index = projects::selection(&list, &note["projectId"]);
        if !note.is_null() && index == 0 {
            note["projectId"] = Value::Null;
        }
        self.project.set_selected(index);
        self.projects.replace(list);
        self.loading.set(false);
    }

    fn selected_month(&self) -> Option<String> {
        self.month
            .selected()
            .checked_sub(1)
            .and_then(|i| self.months.borrow().get(i as usize).cloned())
    }

    fn update_months(&self, items: &Value, selected: Option<&str>) {
        let mut ids = items
            .as_array()
            .into_iter()
            .flatten()
            .map(|m| field(m, "id").to_string())
            .collect::<Vec<_>>();
        // Keep the active filter available even if typing temporarily yields zero matches.
        if let Some(id) = selected
            && !ids.iter().any(|key| key == id)
        {
            ids.insert(0, id.into());
        }
        let mut titles = vec!["Alle Monate".to_string()];
        titles.extend(ids.iter().map(|key| month_name(key, false)));
        let index = ids
            .iter()
            .position(|m| Some(m.as_str()) == selected)
            .map_or(0, |i| i as u32 + 1);
        self.loading.set(true);
        self.month.set_model(Some(&gtk::StringList::new(
            &titles.iter().map(String::as_str).collect::<Vec<_>>(),
        )));
        self.months.replace(ids);
        self.month.set_selected(index);
        self.loading.set(false);
    }

    fn reload(self: &Rc<Self>, select_first: bool) {
        self.revision.set(self.revision.get() + 1);
        self.query(0, select_first);
    }

    fn query(self: &Rc<Self>, offset: usize, select_first: bool) {
        let filter = self
            .filter
            .selected()
            .checked_sub(1)
            .filter(|index| *index < gtk::INVALID_LIST_POSITION - 1)
            .map(|index| projects::selected(&self.projects.borrow(), index));
        let mut args = json!({"brief":true,"query":self.search.text().as_str(),"oldest":self.oldest.get(),"limit":PAGE_SIZE+1,"offset":offset});
        if let Some(id) = filter {
            args["projectId"] = id;
        }
        let month = self.selected_month();
        if let Some(id) = &month {
            args["month"] = json!(id)
        }
        let engine = self.app.engine();
        let token = self.revision.get();
        let weak = Rc::downgrade(self);
        work(
            move || {
                let months = if offset == 0 {
                    Some(engine.call("noteMonths", args.clone())?)
                } else {
                    None
                };
                Ok((engine.call("notes", args)?, months))
            },
            move |result| {
                let Some(editor) = weak.upgrade() else { return };
                if editor.revision.get() != token || editor.app.locked() {
                    return;
                }
                if offset == 0 {
                    clear(&editor.list);
                }
                let data = match result {
                    Ok((items, months)) => {
                        if let Some(months) = months {
                            editor.update_months(&months, month.as_deref())
                        }
                        items
                    }
                    Err(msg) => {
                        editor.list.append(&hint(&msg));
                        editor.list.append(&button(
                            "Erneut laden",
                            glib::clone!(
                                #[weak]
                                editor,
                                move || editor.reload(false)
                            ),
                        ));
                        return;
                    }
                };
                let Some(items) = data.as_array() else { return };
                let choose_first =
                    select_first && !editor.dirty.get() && editor.active.borrow().is_null();
                if choose_first && let Some(first) = items.first() {
                    editor.open(field(first, "id"));
                }
                if items.is_empty() && offset == 0 {
                    let empty = column(6);
                    pad(&empty, 10, 10);
                    let filtered = month.is_some()
                        || editor.filter.selected() != 0
                        || !editor.search.text().is_empty();
                    empty.append(&heading(if filtered {
                        "Keine Treffer"
                    } else {
                        "Keine Notizen"
                    }));
                    editor.list.append(&empty);
                }
                for item in items.iter().take(PAGE_SIZE) {
                    editor.list.append(&editor.note_row(item));
                }
                if items.len() > PAGE_SIZE {
                    let more = gtk::Button::with_label("Weitere laden");
                    more.connect_clicked(glib::clone!(
                        #[weak]
                        editor,
                        move |b| {
                            editor.list.remove(b);
                            editor.query(offset + PAGE_SIZE, false);
                        }
                    ));
                    editor.list.append(&more);
                }
            },
        );
    }

    fn note_row(self: &Rc<Self>, item: &Value) -> gtk::Button {
        let button = gtk::Button::new();
        let content = column(4);
        let caption = label(field(item, "title"));
        truncate(&caption);
        caption.add_css_class("wl-note-caption");
        let (day, time) = date(&item["updatedAt"]);
        let location = projects::name(&self.projects.borrow(), &item["projectId"]).to_owned();
        let stamp = if location.is_empty() {
            format!("{day} · {time}")
        } else {
            format!("{day} · {location}")
        };
        let detail = hint(&stamp);
        truncate(&detail);
        content.append(&caption);
        content.append(&detail);
        let preview = field(item, "text").trim().lines().next().unwrap_or("");
        if !preview.is_empty() && preview != field(item, "title") {
            let line = hint(&preview.chars().take(180).collect::<String>());
            truncate(&line);
            content.append(&line);
        }
        button.set_child(Some(&content));
        button.add_css_class("flat");
        button.add_css_class("wl-note-row");
        if self.active.borrow()["id"] == item["id"] {
            button.add_css_class("current");
        }
        let weak = Rc::downgrade(self);
        let id = field(item, "id").to_owned();
        button.connect_clicked(move |current| {
            if let Some(editor) = weak.upgrade()
                && editor.open(&id)
            {
                editor.unselect();
                current.add_css_class("current");
            }
        });
        button
    }

    fn unselect(&self) {
        let mut node = self.list.first_child();
        while let Some(child) = node {
            child.remove_css_class("current");
            node = child.next_sibling();
        }
    }

    fn new_note(self: &Rc<Self>) {
        if self.app.locked() || !self.flush() {
            return;
        }
        self.revision.set(self.revision.get() + 1);
        self.search.set_text("");
        self.load(Value::Null);
        self.unselect();
        self.reload(false);
        self.title.grab_focus();
    }

    fn open(self: &Rc<Self>, id: &str) -> bool {
        if self.app.locked() || !self.flush() {
            return false;
        }
        match self.app.call("note", json!({"id":id})) {
            Ok(note) => {
                self.load(note);
                true
            }
            Err(message) => {
                self.app.notice(&message);
                false
            }
        }
    }

    fn load(&self, note: Value) {
        self.app.note_changed();
        self.summary.set_label(if note["origin"] == "meeting" {
            "Meeting analysieren"
        } else {
            "Zusammenfassen"
        });
        self.cancel_timer();
        self.loading.set(true);
        // Never let Ctrl+Z in one note recover the contents of another.
        self.title.set_enable_undo(false);
        self.title.set_text(field(&note, "title"));
        self.title.set_enable_undo(true);
        let buffer = self.body.buffer();
        buffer.set_enable_undo(false);
        buffer.set_text(field(&note, "text"));
        buffer.set_enable_undo(true);
        buffer.place_cursor(&buffer.start_iter());
        let index = if note.is_null() {
            self.filter.selected().saturating_sub(1)
        } else {
            projects::selection(&self.projects.borrow(), &note["projectId"])
        };
        self.project.set_selected(index);
        self.remove.set_sensitive(!note.is_null());
        self.status.set_text(if note.is_null() {
            "Autosichern aktiv"
        } else {
            "Gesichert"
        });
        self.discard.set_visible(false);
        self.dirty.set(false);
        self.active.replace(note);
        self.loading.set(false);
        self.metrics();
    }

    fn metrics(&self) {
        let buffer = self.body.buffer();
        self.placeholder.set_visible(buffer.char_count() == 0);
        let count = match buffer.selection_bounds() {
            Some((start, end)) => format!("Auswahl · {} Zeichen", end.offset() - start.offset()),
            None => format!("{} Zeichen", buffer.char_count()),
        };
        self.count.set_text(&count);
        self.actions.set_sensitive(buffer.char_count() > 0);
    }

    fn cancel_timer(&self) {
        if let Some(timer) = self.pending.take() {
            timer.remove();
        }
    }

    fn changed(self: &Rc<Self>) {
        if self.loading.get() {
            return;
        }
        self.cancel_timer();
        self.metrics();
        self.dirty.set(true);
        self.discard.set_visible(false);
        self.status.set_text("Ungesichert");
        let weak = Rc::downgrade(self);
        self.pending.replace(Some(glib::timeout_add_local_once(
            Duration::from_millis(600),
            move || {
                if let Some(editor) = weak.upgrade() {
                    editor.pending.take();
                    editor.flush();
                }
            },
        )));
    }

    fn save(&self) -> Result<Value, String> {
        let old = self.active.borrow();
        let title = self.title.text();
        let text = all_text(&self.body.buffer());
        if title.trim().is_empty() && text.trim().is_empty() {
            if old.is_null() {
                return Ok(Value::Null);
            }
            return Err("Gib einen Titel oder Text ein. Zum Löschen nutze den Papierkorb.".into());
        }
        if !old.is_null() {
            let stored = self.app.call("note", json!({"id":old["id"]}))?;
            unchanged(&old, &stored)?;
        }
        let project = projects::selected(&self.projects.borrow(), self.project.selected());
        self.app.call(
            "saveNote",
            json!({"id":old["id"],"title":title.as_str(),"text":text,"projectId":project}),
        )
    }

    fn flush(self: &Rc<Self>) -> bool {
        self.cancel_timer();
        if !self.dirty.get() {
            return true;
        }
        match self.save() {
            Ok(note) => {
                self.remove.set_sensitive(!note.is_null());
                self.status.set_text(if note.is_null() {
                    "Autosichern aktiv"
                } else {
                    "Gesichert"
                });
                self.discard.set_visible(false);
                self.active.replace(note);
                self.dirty.set(false);
                self.reload(false);
                true
            }
            Err(message) => {
                self.status.set_text(&message);
                self.discard.set_visible(true);
                false
            }
        }
    }

    fn confirm_remove(self: &Rc<Self>, discard: bool) {
        let note = self.active.borrow().clone();
        let (caption, detail, action) = if discard {
            (
                "Änderungen verwerfen?",
                "Alle ungesicherten Änderungen an dieser Notiz gehen verloren.",
                "Verwerfen",
            )
        } else {
            (
                "Notiz löschen?",
                "Diese Notiz wird einschließlich ungesicherter Änderungen dauerhaft gelöscht.",
                "Löschen",
            )
        };
        let editor = Rc::clone(self);
        confirm(
            &self.app.window(),
            caption,
            detail,
            &["Abbrechen", action],
            move |_| {
                if editor.app.locked() || editor.active.borrow()["id"] != note["id"] {
                    return;
                }
                if discard {
                    editor.load(note);
                    return;
                }
                match editor.app.call("deleteNote", json!({"id":note["id"]})) {
                    Ok(_) => {
                        editor.load(Value::Null);
                        editor.reload(true);
                    }
                    Err(message) => editor.app.notice(&message),
                }
            },
        );
    }
}

fn unchanged(initial: &Value, current: &Value) -> Result<(), String> {
    if initial["id"].is_null()
        || ["id", "title", "text", "projectId"]
            .iter()
            .any(|key| initial[*key] != current[*key])
    {
        Err("Diese Notiz wurde zwischenzeitlich geändert. Kopiere deinen Text, bevor du sie neu öffnest.".into())
    } else {
        Ok(())
    }
}

impl Editor {
    fn passage(&self) -> (String, &'static str) {
        let buffer = self.body.buffer();
        if let Some((from, to)) = buffer.selection_bounds() {
            (
                buffer.text(&from, &to, false).to_string(),
                "Nur deine Auswahl",
            )
        } else {
            (all_text(&buffer), "Ganzer Notiztext")
        }
    }

    fn propose(self: &Rc<Self>, action: &'static str, caption: &str) {
        if self.app.locked() || self.app.busy() || !self.flush() {
            return;
        }
        let (input, scope) = self.passage();
        if input.trim().is_empty() {
            self.app
                .notice("Bitte wähle eine Textstelle aus oder schreibe eine Notiz.");
            return;
        }
        let task = if action == "meeting" {
            Task::Meeting
        } else {
            Task::Note
        };
        let model = self.app.prefs().text_for(task).to_owned();
        let local = model.is_empty() || self.app.private();
        let recipient = provider(&model);
        let source = self.active.borrow().clone();
        let (window, body) = sheet(&self.app.window(), caption, 535);
        if local {
            match analysis::propose(&self.app.engine(), action, "", &input) {
                Ok(output) => {
                    self.result(&window, &body, action, source, &output);
                    window.set_title(Some("Lokaler Vorschlag"));
                    window.present()
                }
                Err(error) => {
                    window.close();
                    self.app.notice(&error)
                }
            }
            return;
        }
        body.append(&heading(&format!(
            "{} · {} Zeichen",
            scope,
            input.chars().count()
        )));
        let preview = editor_view("Vorschau der Auswahl");
        preview.set_editable(false);
        preview.buffer().set_text(&input);
        let view = scroll(&preview);
        view.set_min_content_height(206);
        view.set_propagate_natural_height(false);
        body.append(&view);
        let info = format!(
            "Der angezeigte Text geht an {recipient} ({model}). Es können Kosten entstehen."
        );
        let hint = hint(&info);
        hint.set_wrap(true);
        hint.set_max_width_chars(58);
        body.append(&hint);
        let actions = row(8);
        actions.append(&dismiss(&window, "Abbrechen"));
        actions.append(&filler());
        let editor = Rc::downgrade(self);
        let send = primary(
            &format!("An {recipient} senden"),
            glib::clone!(
                #[weak]
                window,
                #[weak]
                body,
                #[weak]
                actions,
                #[weak]
                hint,
                move || {
                    let Some(editor) = editor.upgrade() else {
                        return;
                    };
                    if editor.app.locked()
                        || editor.app.busy()
                        || editor.app.private()
                        || editor.app.prefs().text_for(task) != model
                    {
                        hint.set_text("Bitte prüfe deine Einstellungen und versuche es erneut.");
                        return;
                    }
                    let engine = editor.app.engine();
                    let model = model.clone();
                    let input = input.clone();
                    actions.set_sensitive(false);
                    hint.set_text(&format!("{recipient} verarbeitet den Text …"));
                    let original = source.clone();
                    work(
                        move || analysis::propose(&engine, action, &model, &input),
                        glib::clone!(
                            #[weak]
                            window,
                            #[weak]
                            editor,
                            #[weak]
                            body,
                            #[weak]
                            actions,
                            #[weak]
                            hint,
                            move |response: Result<String, String>| {
                                if !window.is_visible() || editor.app.locked() {
                                    window.close();
                                    return;
                                }
                                actions.set_sensitive(true);
                                match response {
                                    Ok(value) => {
                                        editor.result(&window, &body, action, original, &value)
                                    }
                                    Err(msg) => hint.set_text(&msg),
                                }
                            }
                        ),
                    );
                }
            ),
        );
        actions.append(&send);
        body.append(&actions);
        window.present();
    }

    fn result(
        self: &Rc<Self>,
        window: &gtk::Window,
        body: &gtk::Box,
        action: &'static str,
        source: Value,
        result: &str,
    ) {
        clear(body);
        window.set_title(Some("Entwurf bearbeiten"));
        let info = hint("Prüfe das Ergebnis. Deine ursprüngliche Notiz ist unverändert.");
        info.set_wrap(true);
        info.set_max_width_chars(56);
        body.append(&info);
        let preview = editor_view("Bearbeitbarer Entwurf");
        preview.buffer().set_text(result);
        let view = scroll(&preview);
        view.set_min_content_height(224);
        view.set_propagate_natural_height(false);
        body.append(&view);
        let actions = row(8);
        actions.append(&dismiss(window, "Schließen"));
        actions.append(&filler());
        let editor = self;
        actions.append(&button(
            "Kopieren",
            glib::clone!(
                #[weak]
                editor,
                #[weak]
                preview,
                move || {
                    if !editor.app.locked() {
                        editor.app.copy(&all_text(&preview.buffer()))
                    }
                }
            ),
        ));
        for append in [true, false] {
            let source = source.clone();
            let accept = glib::clone!(
                #[weak]
                editor,
                #[weak]
                window,
                #[weak]
                preview,
                #[weak]
                info,
                move || {
                    if editor.app.locked() {
                        return;
                    }
                    let proposal = all_text(&preview.buffer());
                    match editor.accept(&source, action, &proposal, append) {
                        Ok(()) => window.close(),
                        Err(message) => info.set_text(&message),
                    }
                }
            );
            let save = if append {
                button("Anhängen", accept)
            } else {
                primary("Als neue Notiz", accept)
            };
            actions.append(&save);
        }
        body.append(&actions);
        preview.grab_focus();
    }

    fn accept(
        self: &Rc<Self>,
        source: &Value,
        action: &str,
        proposal: &str,
        append: bool,
    ) -> Result<(), String> {
        if self.dirty.get() {
            return Err("Die Notiz hat sich geändert. Bitte kopiere deinen Entwurf.".into());
        }
        unchanged(source, &self.active.borrow())?;
        let saved = self.app.call("note", json!({"id":source["id"]}))?;
        unchanged(source, &saved)?;
        let origin = if action == "meeting" {
            "summary"
        } else {
            action
        };
        let args = proposal_fields(source, origin, proposal, append)?;
        let item = self.app.call("saveNote", args)?;
        self.load(item);
        self.reload(false);
        Ok(())
    }
}

fn proposal_fields(
    source: &Value,
    action: &str,
    proposal: &str,
    append: bool,
) -> Result<Value, String> {
    if proposal.trim().is_empty() || !matches!(action, "summary" | "prompt") {
        return Err("Bitte prüfe deinen Entwurf.".into());
    }
    let id = note_id(source)?;
    if append {
        Ok(json!({"id":id,"text":format!("{}\n\n{}",field(source,"text"),proposal)}))
    } else {
        Ok(json!({"origin":action,"sourceId":id,"text":proposal,"projectId":source["projectId"]}))
    }
}
