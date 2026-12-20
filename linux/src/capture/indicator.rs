//! Same 13-bar envelope, positions and repeating processing pulse as macOS VoiceBars.
use super::*;
pub(super) fn pulse(app: &App, serial: u64) {
    let phase = app.0.audio.session.borrow().as_ref().map(|s| s.phase);
    refresh(
        Rc::downgrade(&app.0),
        serial,
        phase == Some(Phase::Stopping),
        None,
    );
}

// One scheduled callback for the HUD and the in-window meter. Retargeting
// the pinned window can be much slower than drawing a single frame.
fn refresh(weak: std::rc::Weak<State>, serial: u64, stopping: bool, last: Option<u64>) {
    let Some(state) = weak.upgrade() else { return };
    let app = App(state);
    let a = &app.0.audio;
    if a.serial.get() != serial {
        return;
    }
    let session = a.session.borrow();
    let Some(s) = session.as_ref().filter(|s| {
        if stopping {
            s.phase == Phase::Stopping
        } else {
            matches!(s.phase, Phase::Transcribing | Phase::Inserting)
        }
    }) else {
        return;
    };
    let moving = app.window().settings().is_gtk_enable_animations();
    let visible = a.hud.borrow().is_some();
    let signal = a.signal.borrow();
    let area = signal.as_ref().filter(|widget| widget.is_mapped());
    if !visible && area.is_none() {
        return;
    }
    let second = s.began.elapsed().as_secs();
    #[cfg(windows)]
    if visible {
        let retarget = last.is_none() || (last != Some(second) && s.released.is_some());
        paint(&app, s, retarget);
    }
    if (moving || last.is_none())
        && let Some(widget) = area
    {
        widget.queue_draw();
    }
    if moving || (cfg!(windows) && visible) {
        let delay = Duration::from_millis(if moving { 33 } else { 1000 });
        glib::timeout_add_local_once(delay, move || refresh(weak, serial, stopping, Some(second)));
    }
}

#[cfg(target_os = "linux")]
pub(super) fn bars(app: &App) -> gtk::DrawingArea {
    let wave = gtk::DrawingArea::builder()
        .content_width(98)
        .content_height(50)
        .build();
    let state = Rc::downgrade(&app.0);
    let meter = Cell::new(0_f64);
    wave.set_draw_func(move |widget, cr, w, h| {
        let Some(state) = state.upgrade() else { return };
        let session = state.audio.session.borrow();
        let Some(s) = session.as_ref() else { return };
        let mut value = meter.get();
        cr.translate(f64::from(w) / 2. - 61., f64::from(h) / 2. - 29.);
        draw(
            cr,
            s,
            widget.settings().is_gtk_enable_animations(),
            widget.color(),
            &mut value,
        );
        meter.set(value);
    });
    wave
}

fn draw(cr: &gtk::cairo::Context, s: &Active, moving: bool, ink: gtk::gdk::RGBA, meter: &mut f64) {
    let mid = 61.;
    let working = matches!(
        s.phase,
        Phase::Stopping | Phase::Transcribing | Phase::Inserting
    );
    let elapsed = s.released.unwrap_or(s.began).elapsed().as_secs_f64();
    let t = if !working {
        0.
    } else if moving {
        (elapsed / 0.16).min(1.)
    } else {
        1.
    };
    let mix = t * t * (3. - 2. * t);
    let progress = (elapsed / 1.3).fract();
    let level = s.sample.clamp(0., 1.);
    let prev = *meter;
    let voice = if !moving {
        0.42
    } else if working {
        prev
    } else {
        prev + (level - prev) * if level > prev { 0.68 } else { 0.20 }
    };
    *meter = voice;
    let rim = if ink.red() < 0.5 { 1. } else { 0. };
    let phase = s.released.map_or(elapsed, |at| {
        at.saturating_duration_since(s.began).as_secs_f64()
    }) * 6.;
    cr.set_line_cap(gtk::cairo::LineCap::Round);
    for offset in -6..=6 {
        let i = f64::from(offset);
        let x = i / 6.;
        let arch = (1. - x * x * 0.93).powf(0.8);
        let motion = if moving && mix < 1. {
            0.86 + 0.10 * (phase - i * 0.75).sin() + 0.08 * (phase * 1.5 + i * 1.4).sin()
        } else {
            0.87
        };
        let peak = if working && moving {
            (0.5 + 0.5 * (std::f64::consts::PI * (x - progress * 2.)).cos()).powi(5)
        } else {
            0.
        };
        let height = (1. - mix) * (3.4 + 2.2 * arch + 36. * voice * motion * arch)
            + mix * (3.8 + 8.5 * peak);
        let width = (1. - mix) * (3.2 + arch * 0.85 + voice * 1.25) + mix * (3.1 + 0.8 * peak);
        let width = width.min(height);
        let half = ((height - width) / 2.).max(0.01);
        let center = mid + 7.2 * i;
        cr.move_to(center, 29. - half);
        cr.line_to(center, 29. + half);
        cr.set_source_rgba(rim, rim, rim, 0.90);
        cr.set_line_width(width + 1.4);
        let _ = cr.stroke_preserve();
        cr.set_source_rgb(ink.red().into(), ink.green().into(), ink.blue().into());
        cr.set_line_width(width);
        let _ = cr.stroke();
    }
}

#[cfg(windows)]
pub(super) fn paint(app: &App, s: &Active, retarget: bool) {
    let window = app.window();
    let moving = window.settings().is_gtk_enable_animations();
    let ink = window.color();
    let mut hud = app.0.audio.hud.borrow_mut();
    let Some(overlay) = hud.as_mut() else { return };
    if !overlay.paint(retarget, |cr, meter, fallback| {
        draw(cr, s, moving, ink, meter);
        if fallback {
            // Keep the same small mark when the foreground has no class icon.
            cr.translate(117., 13.);
            draw_mark(cr, 32, None);
        }
    }) {
        hud.take();
    }
}
