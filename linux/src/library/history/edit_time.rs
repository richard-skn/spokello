use super::*;
use std::time::Instant;

#[derive(Clone, Copy, Default)]
struct EditingTime {
    last: Option<Instant>,
    total: Duration,
}

impl EditingTime {
    fn gap(self, now: Instant) -> Duration {
        self.last
            .map(|last| now.saturating_duration_since(last))
            .filter(|&gap| gap <= Duration::from_secs(10))
            .unwrap_or_default()
    }

    fn changed(&mut self, now: Instant) {
        self.total += self.gap(now);
        self.last = Some(now);
    }

    fn pause(&mut self) {
        self.last = None;
    }

    fn milliseconds(self, now: Instant) -> u64 {
        (self.total + self.gap(now)).as_millis().min(86400000) as u64
    }
}

// The opt-in lasts for this editor only. Timings contain no text or list of
// input events. A focus change ends the current interval immediately.
pub(super) fn selector(
    window: &gtk::Window,
    body: &gtk::Box,
    buffer: &gtk::TextBuffer,
) -> impl Fn() -> Option<u64> + use<> {
    let include = gtk::CheckButton::with_label(tr!("Bearbeitungszeit in „KI-Apps“ abziehen"));
    let detail = hint(tr!(
        "Ab der nächsten Änderung bis zum Speichern. Pausen über 10 Sekunden und Zeit außerhalb dieses Fensters zählen nicht."
    ));
    detail.set_visible(false);
    body.append(&include);
    body.append(&detail);
    let timer = Rc::new(Cell::new(EditingTime::default()));
    include.connect_toggled(glib::clone!(
        #[strong]
        timer,
        move |include| {
            timer.set(EditingTime::default());
            detail.set_visible(include.is_active());
        }
    ));
    buffer.connect_changed(glib::clone!(
        #[weak]
        window,
        #[weak]
        include,
        #[strong]
        timer,
        move |_| {
            if include.is_active() && window.is_active() {
                let mut clock = timer.get();
                clock.changed(Instant::now());
                timer.set(clock);
            }
        }
    ));
    window.connect_is_active_notify(glib::clone!(
        #[strong]
        timer,
        move |window| {
            if !window.is_active() {
                let mut clock = timer.get();
                clock.pause();
                timer.set(clock);
            }
        }
    ));
    move || {
        include
            .is_active()
            .then(|| timer.get().milliseconds(Instant::now()))
    }
}
