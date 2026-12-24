use super::*;

// The field alone contains the typed text. Only the fixed sample and total
// elapsed time reach the local word counter when the strings match.
#[derive(Clone, Copy, Default)]
struct Attempt {
    start: Option<Instant>,
    count: usize,
    mismatch: Option<usize>,
    speed: Option<u64>,
    invalid: bool,
}

impl Attempt {
    fn done(self) -> bool {
        self.invalid || self.speed.is_some()
    }

    fn change(
        &mut self,
        text: &str,
        sample: &str,
        now: Instant,
        rate: impl FnOnce(&str, u64) -> Option<u64>,
    ) {
        if self.done() || (text.is_empty() && self.start.is_none()) {
            return;
        }
        // Allow IME commits while rejecting whole-sentence insertions.
        if text.len() > 1024 || text.chars().count() > self.count + 12 {
            self.invalid = true;
            return;
        }
        let start = *self.start.get_or_insert(now);
        self.count = text.chars().count();
        self.mismatch = (!sample.starts_with(text)).then(|| {
            sample
                .chars()
                .zip(text.chars())
                .take_while(|(a, b)| a == b)
                .count()
                + 1
        });
        if text == sample {
            let ms = now.saturating_duration_since(start).as_millis();
            if (2000..=86400000).contains(&ms) {
                self.speed = rate(sample, ms as u64).filter(|wpm| (1..=500).contains(wpm));
            }
            self.invalid = self.speed.is_none();
        }
    }

    fn interrupt(&mut self) {
        if self.start.is_some() && !self.done() {
            self.invalid = true;
        }
    }

    fn feedback(self, sample: &str) -> String {
        if let Some(speed) = self.speed {
            tr!("Dein Tempo · {0} Wörter/Min.", speed)
        } else if self.invalid {
            tr!("Bitte starte neu und tippe den Satz ohne Einfügen ab.").to_owned()
        } else if let Some(position) = self.mismatch {
            tr!("Prüfe Zeichen {0}.", position)
        } else {
            tr!("{0} von {1} Zeichen", self.count, sample.chars().count())
        }
    }
}

fn blocked(app: &App) -> bool {
    app.locked() || app.0.terminating.get() || app.busy() || app.private()
}

pub(super) fn start(app: &App) {
    if blocked(app) {
        return;
    }
    let sample = tr!(
        "Nach der Besprechung schicke ich dir die Notizen und trage unseren nächsten Termin in den Kalender ein."
    );
    let epoch = app.0.epoch.get();
    let (window, body) = library::sheet(&app.window(), tr!("Tipptest"), 505);
    body.append(&hint(tr!("Tippe den Satz ab. Die Zeit läuft ab dem ersten Zeichen. Nur dein bestätigtes Tempo wird gespeichert.")));
    let prompt = label(sample);
    prompt.add_css_class("heading");
    body.append(&prompt);
    let editor = gtk::TextView::builder()
        .wrap_mode(gtk::WrapMode::WordChar)
        .accepts_tab(false)
        .input_hints(gtk::InputHints::PRIVATE | gtk::InputHints::NO_SPELLCHECK)
        .build();
    editor.add_css_class("sp-editor-body");
    editor.update_property(&[gtk::accessible::Property::Label(tr!("Deine Eingabe"))]);
    editor.connect_paste_clipboard(|view| view.stop_signal_emission_by_name("paste-clipboard"));
    // On Linux the middle button can paste the primary selection directly.
    let middle = gtk::GestureClick::new();
    middle.set_button(gtk::gdk::BUTTON_MIDDLE);
    middle.set_propagation_phase(gtk::PropagationPhase::Capture);
    middle.connect_pressed(|gesture, _, _, _| {
        gesture.set_state(gtk::EventSequenceState::Claimed);
    });
    editor.add_controller(middle);
    let buffer = editor.buffer();
    buffer.set_enable_undo(false);
    let view = scroll(&editor);
    view.set_min_content_height(96);
    body.append(&view);

    let run = Rc::new(Cell::new(Attempt::default()));
    let feedback = label(&run.get().feedback(sample));
    body.append(&feedback);
    let actions = row(8);
    let apply = primary(
        tr!("Übernehmen"),
        glib::clone!(
            #[weak]
            window,
            #[weak]
            feedback,
            #[strong]
            run,
            #[strong]
            app,
            move || {
                let Some(speed) = run.get().speed else { return };
                if !window.is_visible() || epoch != app.0.epoch.get() || blocked(&app) {
                    window.close();
                    return;
                }
                if app.settings()["typingWpm"] != speed
                    && let Err(error) = app.call("setSettings", json!({"typingWpm": speed}))
                {
                    feedback.set_text(&error);
                    return;
                }
                window.close();
                app.refresh();
            }
        ),
    );
    apply.set_sensitive(false);
    actions.append(&button(
        tr!("Neu starten"),
        glib::clone!(
            #[weak]
            editor,
            #[weak]
            feedback,
            #[weak]
            apply,
            #[strong]
            run,
            move || {
                run.set(Attempt::default());
                editor.buffer().set_text("");
                editor.set_editable(true);
                feedback.set_text(&run.get().feedback(sample));
                apply.set_sensitive(false);
                editor.grab_focus();
            }
        ),
    ));
    let space = row(0);
    space.set_hexpand(true);
    actions.append(&space);
    actions.append(&button(
        tr!("Abbrechen"),
        glib::clone!(
            #[weak]
            window,
            move || window.close()
        ),
    ));
    actions.append(&apply);
    body.append(&actions);

    buffer.connect_changed(glib::clone!(
        #[weak]
        window,
        #[weak]
        editor,
        #[weak]
        feedback,
        #[weak]
        apply,
        #[strong]
        app,
        #[strong]
        run,
        move |buffer| {
            let mut attempt = run.get();
            if attempt.done() || !window.is_visible() {
                return;
            }
            if app.locked() || app.0.terminating.get() || app.busy() || epoch != app.0.epoch.get() {
                window.close();
                return;
            }
            if buffer.char_count() > 1024 {
                attempt.invalid = true;
            } else {
                let (start, end) = buffer.bounds();
                let input = glib::normalize(
                    buffer.text(&start, &end, false),
                    glib::NormalizeMode::DefaultCompose,
                );
                attempt.change(&input, sample, Instant::now(), |sample, ms| {
                    app.call("typingRate", json!({"sample":sample,"elapsedMs":ms}))
                        .ok()?
                        .as_u64()
                });
            }
            run.set(attempt);
            feedback.set_text(&attempt.feedback(sample));
            apply.set_sensitive(attempt.speed.is_some());
            if attempt.done() {
                editor.set_editable(false);
            }
        }
    ));
    window.connect_is_active_notify(glib::clone!(
        #[weak]
        editor,
        #[weak]
        feedback,
        move |window| {
            if window.is_active() {
                return;
            }
            let mut attempt = run.get();
            attempt.interrupt();
            run.set(attempt);
            if attempt.invalid {
                feedback.set_text(&attempt.feedback(sample));
                editor.set_editable(false);
            }
        }
    ));
    window.present();
    editor.grab_focus();
}
