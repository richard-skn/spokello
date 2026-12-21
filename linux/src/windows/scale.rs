//! GDK Win32 4.24.2 uses whole-number surface scales. Apply the remaining
//! fraction once, to layout, painting and pointer coordinates together.
use gtk::{glib, prelude::*, subclass::prelude::*};
use std::cell::Cell;
use windows_sys::Win32::{Foundation::HWND, UI::HiDpi::GetDpiForWindow};

fn extra_scale(dpi: u32, surface: f64) -> f32 {
    if !(96..=960).contains(&dpi) || !surface.is_finite() || surface < 1.0 {
        return 1.0;
    }
    (f64::from(dpi) / (96.0 * surface)).max(1.0) as f32
}

fn scaled(size: i32, scale: f32) -> i32 {
    if size < 0 {
        size
    } else {
        (size as f32 * scale).round() as i32
    }
}

// GTK widget allocations carry the transform for picking and accessibility.
// A CSS font override alone would leave the icons and pointer targets small.
mod imp {
    use super::*;
    #[derive(Default)]
    pub struct Content {
        pub scale: Cell<f32>,
    }

    #[glib::object_subclass]
    impl ObjectSubclass for Content {
        const NAME: &'static str = "SpokelloScaledContent";
        type Type = super::Content;
        type ParentType = gtk::Widget;
    }

    impl ObjectImpl for Content {
        fn dispose(&self) {
            if let Some(child) = self.obj().first_child() {
                child.unparent();
            }
        }
    }

    impl WidgetImpl for Content {
        fn request_mode(&self) -> gtk::SizeRequestMode {
            self.obj()
                .first_child()
                .map_or(gtk::SizeRequestMode::ConstantSize, |v| v.request_mode())
        }
        fn measure(&self, orientation: gtk::Orientation, for_size: i32) -> (i32, i32, i32, i32) {
            let Some(child) = self.obj().first_child() else {
                return (0, 0, -1, -1);
            };
            let scale = self.scale.get();
            let (min, natural, first, last) =
                child.measure(orientation, scaled(for_size, 1.0 / scale));
            (
                scaled(min, scale),
                scaled(natural, scale),
                scaled(first, scale),
                scaled(last, scale),
            )
        }
        fn size_allocate(&self, width: i32, height: i32, _: i32) {
            let Some(child) = self.obj().first_child() else {
                return;
            };
            let scale = self.scale.get();
            let transform = (scale != 1.0).then(|| gtk::gsk::Transform::new().scale(scale, scale));
            child.allocate(
                scaled(width, 1.0 / scale),
                scaled(height, 1.0 / scale),
                -1,
                transform,
            );
        }
    }
}

glib::wrapper! {
    pub struct Content(ObjectSubclass<imp::Content>)
        @extends gtk::Widget,
        @implements gtk::Accessible, gtk::Buildable, gtk::ConstraintTarget;
}

// GDK measures the work area in logical pixels, excluding the taskbar.
fn monitor_area(monitor: &gtk::gdk::Monitor) -> gtk::gdk::Rectangle {
    use gtk::{gdk::ffi, glib::translate::ToGlibPtrMut, prelude::*};
    unsafe extern "C" {
        fn gdk_win32_monitor_get_workarea(
            monitor: *mut ffi::GdkMonitor,
            area: *mut ffi::GdkRectangle,
        );
    }
    let mut area = monitor.geometry();
    // SAFETY: GDK Win32 owns the live monitor. The rectangle is local writable storage.
    unsafe {
        gdk_win32_monitor_get_workarea(monitor.as_ptr(), area.to_glib_none_mut().0);
    }
    area
}

pub(crate) fn attach(window: &gtk::Window, child: &gtk::Widget) {
    let content: Content = glib::Object::new();
    content.imp().scale.set(1.0);
    child.set_parent(&content);
    window.set_child(Some(&content));
    let minimum = window.size_request();
    let weak = content.downgrade();
    let apply = move |window: &gtk::Window, first: bool| {
        let (Some(surface), Some(content)) = (window.surface(), weak.upgrade()) else {
            return;
        };
        let Some(monitor) = surface.display().monitor_at_surface(&surface) else {
            return;
        };
        let area = monitor_area(&monitor);
        if area.width() <= 0 || area.height() <= 0 {
            return;
        }
        unsafe extern "C" {
            fn gdk_win32_surface_get_handle(surface: *mut gtk::gdk::ffi::GdkSurface) -> HWND;
        }
        // SAFETY: this is our realized Win32 surface. The handle is borrowed
        // for the duration of the query and never retained across events.
        let dpi = unsafe { GetDpiForWindow(gdk_win32_surface_get_handle(surface.as_ptr())) };
        let scale = extra_scale(dpi, surface.scale());
        let previous = content.imp().scale.replace(scale);
        let min_w = scaled(minimum.0, scale).min(area.width());
        let min_h = scaled(minimum.1, scale).min(area.height());
        window.set_size_request(min_w, min_h);
        if previous != scale {
            content.queue_resize();
        }
        if (!first && previous == scale) || window.is_maximized() || window.is_fullscreen() {
            return;
        }
        let (w, h) = window.default_size();
        let (available_w, available_h) = ((area.width() - 48).max(1), (area.height() - 48).max(1));
        if available_w < min_w || available_h < min_h {
            window.maximize();
        } else {
            window.set_default_size(
                scaled(w, scale / previous).min(available_w),
                scaled(h, scale / previous).min(available_h),
            );
        }
    };
    let active = apply.clone();
    window.connect_is_active_notify(move |w| {
        if w.is_active() {
            active(w, false);
        }
    });
    window.connect_realize(move |window| {
        let Some(surface) = window.surface() else {
            return;
        };
        apply(window, true);
        let owner = window.downgrade();
        let refresh = apply.clone();
        let schedule = move || {
            // The monitor event can precede WM_DPICHANGED. Query the current
            // HWND after dispatch, including 125% → 150% at identical GDK scale.
            let (owner, refresh) = (owner.clone(), refresh.clone());
            glib::idle_add_local_once(move || {
                if let Some(window) = owner.upgrade() {
                    refresh(&window, false);
                }
            });
        };
        let enter = schedule.clone();
        surface.connect_enter_monitor(move |_, _| enter());
        surface.connect_scale_notify(move |_| schedule());
    });
}
