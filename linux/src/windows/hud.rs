//! The GTK Win32 backend maps a normal toplevel with SW_SHOWNORMAL. That
//! activates it even when the widget cannot take keyboard focus. Keep just
//! this small, click-through surface native and share the actual drawing.
use gtk::cairo;
use std::ptr::{null, null_mut};
use windows_sys::Win32::{
    Foundation::{HWND, POINT, RECT, SIZE},
    Graphics::Gdi::*,
    UI::{
        HiDpi::{
            DPI_AWARENESS_CONTEXT, DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2, GetDpiForWindow,
            SetThreadDpiAwarenessContext,
        },
        WindowsAndMessaging::*,
    },
};

fn position(work: RECT, width: i32, height: i32, dpi: u32) -> POINT {
    let gap = (24 * dpi.clamp(96, 960) as i32 + 48) / 96;
    POINT {
        x: work.left + (work.right - work.left - width).max(0) / 2,
        y: (work.bottom - gap - height).max(work.top),
    }
}

// Scope physical coordinates to the native HUD. The GTK thread and every
// other window keep their own DPI policy even on an early return.
struct DpiScope(DPI_AWARENESS_CONTEXT);

impl DpiScope {
    fn enter() -> Self {
        // SAFETY: this thread creates and paints the overlay synchronously.
        Self(unsafe { SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2) })
    }
}
impl Drop for DpiScope {
    fn drop(&mut self) {
        if !self.0.is_null() {
            // SAFETY: restore the thread context returned by the matching call.
            unsafe {
                SetThreadDpiAwarenessContext(self.0);
            }
        }
    }
}

fn work_area(target: HWND, pinned_hud: Option<HWND>) -> Option<(HMONITOR, RECT)> {
    // SAFETY: these queries borrow the foreground window and monitor.
    unsafe {
        let mut monitor = MonitorFromWindow(target, MONITOR_DEFAULTTONULL);
        if monitor.is_null()
            && let Some(hud) = pinned_hud
        {
            // The original window vanished. Stay near its last position, not
            // the cursor, which may already be on a different screen.
            monitor = MonitorFromWindow(hud, MONITOR_DEFAULTTONEAREST);
            if monitor.is_null() {
                return None;
            }
        }
        if monitor.is_null() {
            let mut cursor = POINT::default();
            if GetCursorPos(&mut cursor) == 0 {
                return None;
            }
            monitor = MonitorFromPoint(cursor, MONITOR_DEFAULTTONEAREST);
        }
        let mut info = MONITORINFO {
            cbSize: size_of::<MONITORINFO>() as u32,
            ..Default::default()
        };
        (GetMonitorInfoW(monitor, &mut info) != 0).then_some((monitor, info.rcWork))
    }
}

// All resources are owned by the GTK thread. Keep the small BGRA bitmap for
// the whole recording unless the window moves to a monitor with another DPI.
struct Frame {
    surface: cairo::ImageSurface,
    dc: HDC,
    bitmap: HBITMAP,
    old: HGDIOBJ,
    bits: *mut u8,
    size: SIZE,
    dpi: u32,
}

impl Frame {
    fn new(dpi: u32) -> Option<Self> {
        let scale = f64::from(dpi) / 96.;
        let size = SIZE {
            cx: (164. * scale).round() as i32,
            cy: (58. * scale).round() as i32,
        };
        let surface = cairo::ImageSurface::create(cairo::Format::ARgb32, size.cx, size.cy).ok()?;
        surface.set_device_scale(scale, scale);
        let info = BITMAPINFO {
            bmiHeader: BITMAPINFOHEADER {
                biSize: size_of::<BITMAPINFOHEADER>() as u32,
                biWidth: size.cx,
                biHeight: -size.cy,
                biPlanes: 1,
                biBitCount: 32,
                biCompression: BI_RGB,
                ..Default::default()
            },
            ..Default::default()
        };
        // SAFETY: a top-down, 32-bit DIB has exactly the same layout as the
        // Cairo ARgb32 image on little-endian Windows. Never select it twice.
        unsafe {
            let dc = CreateCompatibleDC(null_mut());
            if dc.is_null() {
                return None;
            }
            let mut bits = null_mut();
            let bitmap = CreateDIBSection(dc, &info, DIB_RGB_COLORS, &mut bits, null_mut(), 0);
            if bitmap.is_null() {
                DeleteDC(dc);
                return None;
            }
            let old = SelectObject(dc, bitmap);
            if old.is_null() || bits.is_null() {
                DeleteDC(dc);
                DeleteObject(bitmap);
                return None;
            }
            Some(Self {
                surface,
                dc,
                bitmap,
                old,
                bits: bits.cast(),
                size,
                dpi,
            })
        }
    }
}

impl Drop for Frame {
    fn drop(&mut self) {
        // SAFETY: deselect our bitmap before releasing both owned handles.
        unsafe {
            SelectObject(self.dc, self.old);
            DeleteObject(self.bitmap);
            DeleteDC(self.dc);
        }
    }
}

pub(crate) struct Overlay {
    hwnd: HWND,
    work: RECT,
    target: HWND,
    pinned: bool,
    frame: Option<Frame>,
    pub meter: f64,
}

impl Overlay {
    pub(crate) fn new(title: &str) -> Option<Self> {
        let _dpi = DpiScope::enter();
        // SAFETY: we use this HWND as a borrowed monitor and icon hint only.
        let target = unsafe { GetForegroundWindow() };
        let (_, work) = work_area(target, None)?;
        let title = title.encode_utf16().chain(Some(0)).collect::<Vec<_>>();
        // SAFETY: STATIC is a system window class. Create hidden, never call
        // ShowWindow or present, and opt out of both activation and hit tests.
        let hwnd = unsafe {
            CreateWindowExW(
                WS_EX_LAYERED | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE | WS_EX_TRANSPARENT,
                windows_sys::w!("STATIC"),
                title.as_ptr(),
                WS_POPUP,
                work.left + 1,
                work.top + 1,
                1,
                1,
                null_mut(),
                null_mut(),
                null_mut(),
                null(),
            )
        };
        (!hwnd.is_null()).then_some(Self {
            hwnd,
            work,
            target,
            pinned: false,
            frame: None,
            meter: 0.,
        })
    }

    // Freeze the indicator with the recipient at key-up. A subsequent
    // Alt+Tab while waiting for the transcript must not change its icon.
    pub(crate) fn pin(&mut self, target: HWND) {
        // A release in another application cannot move a pinned indicator.
        if !self.pinned {
            self.target = target;
            self.pinned = true;
        }
    }

    fn retarget(&mut self) {
        // SAFETY: all positioning uses the overlay we own and never activates it.
        unsafe {
            if !self.pinned {
                self.target = GetForegroundWindow();
            }
            let Some((monitor, work)) = work_area(self.target, self.pinned.then_some(self.hwnd))
            else {
                return;
            };
            if MonitorFromWindow(self.hwnd, MONITOR_DEFAULTTONULL) != monitor {
                // GetDpiForWindow measures the current monitor. Move the
                // surface first, then paint at the new scale in the same tick.
                let pos = self.frame.as_ref().map_or(
                    POINT {
                        x: work.left + 1,
                        y: work.top + 1,
                    },
                    |f| position(work, f.size.cx, f.size.cy, f.dpi),
                );
                if SetWindowPos(
                    self.hwnd,
                    null_mut(),
                    pos.x,
                    pos.y,
                    0,
                    0,
                    SWP_NOZORDER | SWP_NOSIZE | SWP_NOACTIVATE | SWP_NOREDRAW,
                ) == 0
                {
                    return;
                }
            }
            self.work = work;
        }
    }

    pub(crate) fn paint(
        &mut self,
        retarget: bool,
        draw: impl FnOnce(&cairo::Context, &mut f64, bool),
    ) -> bool {
        let _dpi = DpiScope::enter();
        if retarget {
            self.retarget();
        }
        // SAFETY: all handles belong to this instance except the foreground
        // app's borrowed class icon. No code sends a message to that app.
        unsafe {
            let dpi = GetDpiForWindow(self.hwnd).clamp(96, 960);
            if self.frame.as_ref().is_none_or(|f| f.dpi != dpi) {
                self.frame = Frame::new(dpi);
            }
            let Some(frame) = &self.frame else {
                return false;
            };
            let Ok(cr) = cairo::Context::new(&frame.surface) else {
                return false;
            };
            cr.set_operator(cairo::Operator::Clear);
            let _ = cr.paint();
            cr.set_operator(cairo::Operator::Over);
            let icon = GetClassLongPtrW(self.target, GCLP_HICON) as HICON;
            draw(&cr, &mut self.meter, icon.is_null());
            drop(cr);
            // GDI operations on this DIB must complete before the next CPU copy.
            GdiFlush();
            if frame
                .surface
                .with_data(|bytes| {
                    assert_eq!(
                        bytes.len(),
                        frame.size.cx as usize * frame.size.cy as usize * 4
                    );
                    std::ptr::copy_nonoverlapping(bytes.as_ptr(), frame.bits, bytes.len());
                })
                .is_err()
            {
                return false;
            }
            if !icon.is_null() {
                let px = |x: i32| (x * dpi as i32 + 48) / 96;
                DrawIconEx(
                    frame.dc,
                    px(117),
                    px(13),
                    icon,
                    px(32),
                    px(32),
                    0,
                    null_mut(),
                    DI_NORMAL,
                );
            }
            let pos = position(self.work, frame.size.cx, frame.size.cy, dpi);
            let blend = BLENDFUNCTION {
                BlendOp: AC_SRC_OVER as u8,
                BlendFlags: 0,
                SourceConstantAlpha: 255,
                AlphaFormat: AC_SRC_ALPHA as u8,
            };
            if UpdateLayeredWindow(
                self.hwnd,
                null_mut(),
                &pos,
                &frame.size,
                frame.dc,
                &POINT::default(),
                0,
                &blend,
                ULW_ALPHA,
            ) == 0
            {
                return false;
            }
            IsWindowVisible(self.hwnd) != 0
                || SetWindowPos(
                    self.hwnd,
                    HWND_TOPMOST,
                    0,
                    0,
                    0,
                    0,
                    SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_SHOWWINDOW,
                ) != 0
        }
    }
}

impl Drop for Overlay {
    fn drop(&mut self) {
        // SAFETY: on its creating thread, exactly once.
        unsafe {
            if !self.hwnd.is_null() {
                DestroyWindow(self.hwnd);
            }
        }
    }
}
