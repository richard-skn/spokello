//! Shared sizing and appearance. Values follow the shipping macOS InterfaceTone.
use gtk::{Align, Orientation, prelude::*};

pub fn window_content(window: &impl IsA<gtk::Window>, child: &impl IsA<gtk::Widget>) {
    #[cfg(windows)]
    crate::desktop::scale::attach(window.as_ref(), child.as_ref());
    #[cfg(not(windows))]
    window.set_child(Some(child));
}

pub fn column(gap: i32) -> gtk::Box {
    gtk::Box::new(Orientation::Vertical, gap)
}
pub fn row(gap: i32) -> gtk::Box {
    gtk::Box::new(Orientation::Horizontal, gap)
}
pub fn pad(w: &impl IsA<gtk::Widget>, x: i32, y: i32) {
    w.set_margin_start(x);
    w.set_margin_end(x);
    w.set_margin_top(y);
    w.set_margin_bottom(y);
}
pub fn clear(w: &gtk::Box) {
    while let Some(c) = w.first_child() {
        w.remove(&c)
    }
}

pub fn label(text: &str) -> gtk::Label {
    let l = gtk::Label::new(Some(text));
    l.set_xalign(0.0);
    l.set_wrap(true);
    l.set_wrap_mode(gtk::pango::WrapMode::WordChar);
    l
}
pub fn heading(t: &str) -> gtk::Label {
    let l = label(t);
    l.set_accessible_role(gtk::AccessibleRole::Heading);
    l.add_css_class("heading");
    l
}
pub fn hint(t: &str) -> gtk::Label {
    let l = label(t);
    l.add_css_class("hint");
    l
}
pub fn centered(t: &str) -> gtk::Label {
    let l = label(t);
    l.set_xalign(0.5);
    l.set_justify(gtk::Justification::Center);
    l
}
pub fn panel() -> gtk::Box {
    let p = column(0);
    p.add_css_class("panel");
    p
}
pub fn button(text: &str, f: impl Fn() + 'static) -> gtk::Button {
    let b = gtk::Button::with_label(text);
    b.set_valign(Align::Center);
    b.connect_clicked(move |_| f());
    b
}
pub fn primary(text: &str, f: impl Fn() + 'static) -> gtk::Button {
    let b = button(text, f);
    b.add_css_class("primary");
    b
}
pub fn icon_button(symbolic_name: &str, tooltip: &str, f: impl Fn() + 'static) -> gtk::Button {
    let b = button("", f);
    b.set_icon_name(symbolic_name);
    b.set_tooltip_text(Some(tooltip));
    b.update_property(&[gtk::accessible::Property::Label(tooltip)]);
    b.add_css_class("flat");
    b
}
pub fn scroll(w: &impl IsA<gtk::Widget>) -> gtk::ScrolledWindow {
    gtk::ScrolledWindow::builder()
        .child(w)
        .hscrollbar_policy(gtk::PolicyType::Never)
        .vexpand(true)
        .hexpand(true)
        .build()
}
pub fn line(parent: &gtk::Box) {
    let separator = gtk::Separator::new(Orientation::Horizontal);
    pad(&separator, 15, 0);
    parent.append(&separator)
}
pub fn item(
    parent: &gtk::Box,
    icon: &str,
    text: &str,
    detail: &str,
    action: &impl IsA<gtk::Widget>,
) {
    if parent.first_child().is_some() {
        line(parent)
    }
    let r = row(13);
    pad(&r, 16, 10);
    if !icon.is_empty() {
        let image = gtk::Image::from_icon_name(icon);
        image.set_pixel_size(17);
        image.add_css_class("accent");
        r.append(&image)
    }
    let labels = column(3);
    labels.set_hexpand(true);
    labels.set_valign(Align::Center);
    let t = label(text);
    t.add_css_class("label-strong");
    labels.append(&t);
    if !detail.is_empty() {
        labels.append(&hint(detail))
    }
    r.append(&labels);
    action.set_valign(Align::Center);
    r.append(action);
    parent.append(&r)
}
pub fn switch(label: &str, active: bool, f: impl Fn(bool) + 'static) -> gtk::Switch {
    let s = gtk::Switch::builder()
        .active(active)
        .valign(Align::Center)
        .build();
    s.update_property(&[gtk::accessible::Property::Label(label)]);
    s.connect_active_notify(move |s| f(s.is_active()));
    s
}
pub fn searchable(menu: &gtk::DropDown) {
    menu.set_expression(Some(gtk::PropertyExpression::new(
        gtk::StringObject::static_type(),
        None::<gtk::Expression>,
        "string",
    )));
    menu.set_enable_search(true);
}
pub fn select(
    label: &str,
    names: &[&str],
    chosen: usize,
    f: impl Fn(usize) + 'static,
) -> gtk::DropDown {
    let d = gtk::DropDown::from_strings(names);
    d.set_selected(chosen as u32);
    d.set_size_request(174, -1);
    d.update_property(&[gtk::accessible::Property::Label(label)]);
    d.connect_selected_notify(move |d| {
        if d.selected() != gtk::INVALID_LIST_POSITION {
            f(d.selected() as usize)
        }
    });
    d
}
pub fn segmented(
    label: &str,
    choices: &[&str],
    selected: usize,
    f: impl Fn(usize) + 'static,
) -> gtk::Box {
    let bar = row(1);
    bar.set_homogeneous(true);
    bar.add_css_class("segments");
    bar.update_property(&[gtk::accessible::Property::Label(label)]);
    let fun = std::rc::Rc::new(f);
    let mut first = None;
    for (i, name) in choices.iter().enumerate() {
        let b = gtk::ToggleButton::with_label(name);
        if let Some(head) = first.as_ref() {
            b.set_group(Some(head))
        } else {
            first = Some(b.clone())
        }
        if i == selected {
            b.set_active(true)
        }
        let cb = fun.clone();
        b.connect_toggled(move |b| {
            if b.is_active() {
                cb(i)
            }
        });
        bar.append(&b)
    }
    bar
}
pub fn caps(accel: &str) -> gtk::Box {
    let group = row(5);
    let text = if let Some((key, mods)) = gtk::accelerator_parse(accel) {
        gtk::accelerator_get_label(key, mods).to_string()
    } else {
        accel.to_owned()
    };
    for key in text.split('+').filter(|s| !s.is_empty()) {
        let k = label(key);
        k.set_wrap(false);
        k.add_css_class("cap");
        k.set_valign(Align::Center);
        k.set_xalign(0.5);
        group.append(&k)
    }
    group
}
pub fn mark(size: i32) -> gtk::DrawingArea {
    let mark = gtk::DrawingArea::builder()
        .content_width(size)
        .content_height(size)
        .valign(Align::Center)
        .halign(Align::Center)
        .build();
    mark.set_draw_func(|_, cr, w, h| draw_mark(cr, w.min(h), None));
    mark
}

// Use the same five-bar miniature as scripts/icon.swift on small surfaces.
// A second set of closely spaced strokes blurs together at 100% scaling.
pub fn draw_mark(cr: &gtk::cairo::Context, size: i32, voice: Option<f64>) {
    let side = f64::from(size);
    let inset = 0.5;
    let radius = side * 0.267;
    let near = inset + radius;
    let far = side - near;
    let paint = gtk::cairo::LinearGradient::new(0., 0., 0., side);
    if voice.is_some() {
        paint.add_color_stop_rgb(0., 0.51, 0.37, 0.86);
        paint.add_color_stop_rgb(1., 0.26, 0.15, 0.57);
    } else {
        paint.add_color_stop_rgb(0., 73. / 255., 64. / 255., 89. / 255.);
        paint.add_color_stop_rgb(1., 15. / 255., 13. / 255., 25. / 255.);
    }
    let _ = cr.set_source(&paint);
    for (i, (x, y)) in [(far, near), (far, far), (near, far), (near, near)]
        .into_iter()
        .enumerate()
    {
        let a = i as f64 * std::f64::consts::FRAC_PI_2;
        cr.arc(x, y, radius, a - std::f64::consts::FRAC_PI_2, a);
    }
    cr.close_path();
    let _ = cr.fill_preserve();
    cr.set_line_width(0.7);
    cr.set_source_rgba(1., 1., 1., 0.27);
    let _ = cr.stroke();
    // Same 1024-unit grid and round-cap heights as the packaged SVGs.
    let (bars, step, width): (&[f64], f64, f64) = if size <= 32 {
        (&[160., 500., 250., 500., 160.], 128., 80.)
    } else {
        (&[108., 236., 448., 202., 448., 236., 108.], 86., 56.)
    };
    let unit = side / 1024.;
    cr.set_line_width(width * unit);
    cr.set_line_cap(gtk::cairo::LineCap::Round);
    for (i, &height) in bars.iter().enumerate() {
        let x = side / 2. + (i as f64 - (bars.len() / 2) as f64) * step * unit;
        let tall = i.abs_diff(bars.len() / 2) == 1;
        if tall {
            cr.set_source_rgb(229. / 255., 219. / 255., 1.);
        } else {
            cr.set_source_rgb(1., 1., 1.);
        }
        let gain = voice.map_or(1., |v| if tall { 0.8 + v * 0.48 } else { 1.1 - v * 0.38 });
        let half = unit * (height * gain - width) / 2.;
        cr.move_to(x, side / 2. - half);
        cr.line_to(x, side / 2. + half);
        let _ = cr.stroke();
    }
}

pub fn confirm(
    window: &gtk::ApplicationWindow,
    question: &str,
    details: &str,
    ok: &str,
    f: impl FnOnce() + 'static,
) {
    let alert = gtk::AlertDialog::builder()
        .message(question)
        .detail(details)
        .buttons([tr!("Abbrechen"), ok])
        .default_button(0)
        .cancel_button(0)
        .modal(true)
        .build();
    alert.choose(Some(window), None::<&gtk::gio::Cancellable>, move |res| {
        if res == Ok(1) {
            f()
        }
    })
}
// GTK 4.20 added a system color scheme. Keep older Linux runtimes loadable.
fn system_is_dark(settings: &gtk::Settings, name: &str) -> bool {
    if settings.has_property("gtk-interface-color-scheme")
        && let Some((_class, scheme)) =
            gtk::glib::EnumValue::from_value(&settings.property_value("gtk-interface-color-scheme"))
    {
        match scheme.nick() {
            "dark" => return true,
            "light" => return false,
            _ => (),
        }
    }
    name.contains("dark") || settings.property::<bool>("gtk-application-prefer-dark-theme")
}

pub fn theme(provider: &gtk::CssProvider, mode: &str) {
    let settings = gtk::Settings::default().expect("GTK");
    let name = settings
        .gtk_theme_name()
        .map(|s| s.to_lowercase())
        .unwrap_or_default();
    let dark = match mode {
        "dark" => true,
        "light" => false,
        _ => system_is_dark(&settings, &name),
    };
    let contrasting = name.contains("highcontrast") || name.contains("high-contrast");
    let colors = if dark {
        [
            "#18181f", "#212129", "#262530", "#f6f5fa", "#c3c0d2", "#3a3846", "#d5c5ff", "#20182d",
            "#31303b", "#37314f",
        ]
    } else {
        [
            "#f6f6fd", "#ebebf7", "#ffffff", "#232327", "#505063", "#e3e3eb", "#6342b5", "#ffffff",
            "#eeeef5", "#e8e0ff",
        ]
    };
    let tokens = [
        "bg", "nav", "panel", "text", "muted", "line", "accent", "inverse", "subtle", "selected",
    ];
    let mut css = String::new();
    for (name, color) in tokens.iter().zip(colors) {
        let color = if contrasting && *name == "line" {
            if dark { "#969599" } else { "#79777e" }
        } else {
            color
        };
        css.push_str(&format!("@define-color sp_{name} {color};\n"))
    }
    css.push_str(include_str!("desktop.css"));
    provider.load_from_string(&css);
}
