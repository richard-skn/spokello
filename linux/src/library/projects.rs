use super::*;

pub(super) fn all(app: &App) -> Result<Vec<Value>, String> {
    let items = app.call("projects", json!({}))?;
    items
        .as_array()
        .cloned()
        .ok_or_else(|| tr!("Projekte nicht verfügbar.").into())
}

pub(super) fn name<'a>(projects: &'a [Value], id: &Value) -> &'a str {
    projects
        .iter()
        .find(|item| item["id"] == *id)
        .map(|item| field(item, "name"))
        .unwrap_or_default()
}

pub(super) fn picker(description: &str) -> gtk::DropDown {
    let picker = gtk::DropDown::from_strings(&[]);
    let factory = gtk::SignalListItemFactory::new();
    factory.connect_setup(|_, item| {
        let name = label("");
        truncate(&name);
        item.downcast_ref::<gtk::ListItem>()
            .unwrap()
            .set_child(Some(&name));
    });
    factory.connect_bind(|_, item| {
        let item = item.downcast_ref::<gtk::ListItem>().unwrap();
        let Some(name) = item.child().and_downcast::<gtk::Label>() else {
            return;
        };
        if let Some(value) = item.item().and_downcast::<gtk::StringObject>() {
            name.set_text(&value.string());
            name.set_tooltip_text(Some(&value.string()));
        }
    });
    crate::ui::searchable(&picker);
    picker.set_factory(Some(&factory));
    accessible(&picker, description);
    picker
}

pub(super) fn fill(picker: &gtk::DropDown, list: &[Value], filter: bool) {
    let mut entries = Vec::with_capacity(list.len() + 2);
    if filter {
        entries.push(tr!("Alle Notizen"));
    }
    entries.push(tr!("Eingang"));
    entries.extend(list.iter().map(|p| field(p, "name")));
    picker.set_model(Some(&gtk::StringList::new(&entries)));
}

pub(super) fn selection(list: &[Value], id: &Value) -> u32 {
    list.iter()
        .position(|project| project["id"] == *id)
        .map_or(0, |i| i as u32 + 1)
}

// Zero is the inbox. A missing filter means all notes, which must stay distinct.
pub(super) fn selected(list: &[Value], index: u32) -> Value {
    index
        .checked_sub(1)
        .and_then(|i| list.get(i as usize))
        .map_or(Value::Null, |project| project["id"].clone())
}

struct Manager {
    app: App,
    window: glib::WeakRef<gtk::Window>,
    name: gtk::Entry,
    id: RefCell<Value>,
    save: gtk::Button,
    cancel: gtk::Button,
    error: gtk::Label,
    items: gtk::Box,
}

pub(super) fn manage(app: &App, changed: impl Fn() + 'static) {
    let (window, body) = sheet(&app.window(), tr!("Projekte"), 490);
    let form = row(8);
    let input = gtk::Entry::builder()
        .placeholder_text(tr!("Projektname"))
        .hexpand(true)
        .build();
    accessible(&input, tr!("Projektname"));
    let editor = Rc::new(Manager {
        app: app.clone(),
        window: window.downgrade(),
        name: input,
        id: RefCell::new(Value::Null),
        save: gtk::Button::with_label(tr!("Anlegen")),
        cancel: gtk::Button::with_label(tr!("Abbrechen")),
        error: hint(""),
        items: column(4),
    });
    editor.save.add_css_class("wl-project-save");
    editor.save.connect_clicked(glib::clone!(
        #[weak]
        editor,
        move |_| editor.submit()
    ));
    editor.name.connect_activate(glib::clone!(
        #[weak]
        editor,
        move |_| editor.submit()
    ));
    editor.cancel.connect_clicked(glib::clone!(
        #[weak]
        editor,
        move |_| editor.edit(&Value::Null)
    ));
    editor.cancel.set_visible(false);
    form.append(&editor.name);
    form.append(&editor.cancel);
    form.append(&editor.save);
    body.append(&form);
    editor.error.set_visible(false);
    body.append(&editor.error);
    let files = scroll(&editor.items);
    files.set_min_content_height(190);
    body.append(&files);
    let end = row(8);
    end.append(&filler());
    end.append(&dismiss(&window, tr!("Fertig")));
    body.append(&end);
    editor.reload();
    window.connect_close_request(move |_| {
        if !editor.app.locked() {
            changed();
        }
        glib::Propagation::Proceed
    });
    window.present();
}

impl Manager {
    fn report(&self, msg: &str) {
        self.error.set_text(msg);
        self.error.set_visible(!msg.is_empty());
    }

    fn edit(&self, item: &Value) {
        let editing = !item.is_null();
        self.id.replace(item["id"].clone());
        self.name.set_text(field(item, "name"));
        self.save.set_label(if editing {
            tr!("Umbenennen")
        } else {
            tr!("Anlegen")
        });
        self.cancel.set_visible(editing);
        self.report("");
        self.name.grab_focus();
    }

    fn submit(self: &Rc<Self>) {
        if self.app.locked() {
            return;
        }
        let name = self.name.text();
        if name.trim().is_empty() || name.len() > 192 {
            self.report(tr!("Bitte gib einen kurzen Namen ein."));
            return;
        }
        let id = self.id.borrow().clone();
        match self
            .app
            .call("saveProject", json!({"id":id,"name":name.trim()}))
        {
            Ok(_) => {
                self.edit(&Value::Null);
                self.reload();
            }
            Err(message) => self.report(&message),
        }
    }

    fn remove(self: &Rc<Self>, item: &Value) {
        let Some(window) = self.window.upgrade() else {
            return;
        };
        let id = item["id"].clone();
        let prompt = tr!("Projekt „{0}“ löschen?", field(item, "name"));
        let editor = Rc::clone(self);
        confirm(
            &window,
            &prompt,
            tr!(
                "Die Notizen bleiben im Eingang. Die übrigen Daten dieses Projekts werden dauerhaft gelöscht."
            ),
            &[tr!("Abbrechen"), tr!("Projekt löschen")],
            move |_| {
                if editor.app.locked() || editor.window.upgrade().is_none() {
                    return;
                }
                match editor.app.call("deleteProject", json!({"id":id})) {
                    Ok(_) => {
                        dictionary::forget(&id);
                        editor.edit(&Value::Null);
                        editor.reload();
                    }
                    Err(message) => editor.report(&message),
                }
            },
        );
    }

    fn reload(self: &Rc<Self>) {
        clear(&self.items);
        let projects = match all(&self.app) {
            Ok(list) => list,
            Err(message) => {
                self.report(&message);
                return;
            }
        };
        if projects.is_empty() {
            self.items.append(&hint(tr!(
                "Mit Projekten kannst du zusammengehörige Notizen gruppieren."
            )));
        }
        for project in projects {
            let entry = row(6);
            let name = label(field(&project, "name"));
            truncate(&name);
            entry.append(&name);
            let editor = Rc::downgrade(self);
            let edit = project.clone();
            entry.append(&icon_button(
                "document-edit-symbolic",
                tr!("Projekt umbenennen"),
                move || {
                    if let Some(manager) = editor.upgrade() {
                        manager.edit(&edit)
                    }
                },
            ));
            let editor = Rc::downgrade(self);
            entry.append(&icon_button(
                "user-trash-symbolic",
                tr!("Projekt löschen"),
                move || {
                    if let Some(manager) = editor.upgrade() {
                        manager.remove(&project)
                    }
                },
            ));
            self.items.append(&entry);
        }
    }
}
