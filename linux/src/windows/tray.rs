//! A small second recording indicator. Explorer can be slow or absent, so
//! neither the GTK thread nor audio capture waits for the notification area.
use std::{
    cell::RefCell,
    ptr::{null, null_mut},
    sync::{
        Arc,
        atomic::{AtomicBool, AtomicU8, Ordering},
        mpsc::{Receiver, RecvTimeoutError, SyncSender, sync_channel},
    },
    thread,
    time::{Duration, Instant},
};
use windows_sys::Win32::{
    Foundation::{HWND, LPARAM},
    System::LibraryLoader::GetModuleHandleW,
    UI::{Shell::*, WindowsAndMessaging::*},
};

pub const MESSAGE: u32 = WM_APP + 25;
const ID: u32 = 1;
const EXIT: u8 = u8::MAX;

pub fn selected(param: LPARAM) -> bool {
    let event = param as u32 & 0xffff;
    match (param as u32) >> 16 {
        ID => event == NIN_SELECT || event == (NIN_SELECT | NINF_KEY),
        0 => event == WM_LBUTTONUP, // Shells without NOTIFYICON_VERSION_4
        _ => false,
    }
}

#[derive(Default)]
struct State {
    frame: AtomicU8,
    restore: AtomicBool,
}

struct Meter {
    state: Arc<State>,
    updated: Instant,
    wake: SyncSender<()>,
    done: Receiver<()>,
}

thread_local! {
    static METER: RefCell<Option<Meter>> = const { RefCell::new(None) };
}

pub fn start(window: HWND) {
    let hwnd = window as usize;
    let state = Arc::new(State::default());
    let current = state.clone();
    let (wake, requests) = sync_channel(1);
    let (finished, done) = sync_channel(1);
    if thread::Builder::new()
        .name("notification-area".into())
        .spawn(move || {
            run(hwnd as HWND, &current, requests);
            let _ = finished.send(());
        })
        .is_ok()
    {
        METER.set(Some(Meter {
            state,
            updated: Instant::now(),
            wake,
            done,
        }));
    }
}

pub(super) fn restore() {
    METER.with_borrow(|slot| {
        if let Some(meter) = slot {
            // A pending level update may already occupy the wake channel.
            meter.state.restore.store(true, Ordering::Release);
            let _ = meter.wake.try_send(());
        }
    });
}

pub fn recording(level: Option<f64>) {
    METER.with_borrow_mut(|slot| {
        let Some(meter) = slot else { return };
        let old = meter.state.frame.load(Ordering::Relaxed);
        let frame = level.map_or(0, |v| 1 + (v.clamp(0., 1.) * 4.).round() as u8);
        if old == frame
            || (old != 0 && frame != 0 && meter.updated.elapsed() < Duration::from_millis(125))
        {
            return;
        }
        meter.updated = Instant::now();
        meter.state.frame.store(frame, Ordering::Release);
        // An outstanding request already picks up the latest level.
        let _ = meter.wake.try_send(());
    });
}

pub fn stop() {
    if let Some(meter) = METER.take() {
        meter.state.frame.store(EXIT, Ordering::Release);
        let _ = meter.wake.try_send(());
        let _ = meter.done.recv_timeout(Duration::from_millis(250));
    }
}

fn run(window: HWND, state: &State, requests: Receiver<()>) {
    let mut icons: [HICON; 6] = [null_mut(); 6];
    let mut data = NOTIFYICONDATAW {
        cbSize: size_of::<NOTIFYICONDATAW>() as u32,
        hWnd: window,
        uID: ID,
        uFlags: NIF_ICON | NIF_MESSAGE | NIF_TIP | NIF_SHOWTIP,
        uCallbackMessage: MESSAGE,
        ..Default::default()
    };
    let mut installed = false;
    let mut shown = EXIT;
    let mut retry_at: Option<Instant> = None;
    loop {
        let next = state.frame.load(Ordering::Acquire);
        if next == EXIT {
            break;
        }
        if state.restore.swap(false, Ordering::AcqRel) {
            // Explorer may have lost the icon even if the level is unchanged.
            shown = EXIT;
        } else if let Some(wait) = retry_at.and_then(|at| at.checked_duration_since(Instant::now()))
        {
            // Do not retry on every microphone sample while Explorer is absent.
            if let Err(RecvTimeoutError::Disconnected) = requests.recv_timeout(wait) {
                break;
            }
            continue;
        }
        retry_at = None;
        if shown != next {
            let icon = &mut icons[usize::from(next)];
            if icon.is_null() {
                *icon = draw(next);
            }
            if !icon.is_null() {
                data.hIcon = *icon;
                let tip = if next == 0 {
                    "Spokello".to_owned()
                } else {
                    format!("Spokello · {}", tr!("Hört zu"))
                };
                let mut label = [0u16; 128];
                for (out, unit) in label[..127].iter_mut().zip(tip.encode_utf16()) {
                    *out = unit;
                }
                data.szTip = label;
                // SAFETY: all data and icons remain valid throughout each call.
                // The callback window belongs to the application's GUI thread.
                unsafe {
                    if !installed || Shell_NotifyIconW(NIM_MODIFY, &data) == 0 {
                        installed = Shell_NotifyIconW(NIM_ADD, &data) != 0;
                        if installed {
                            data.Anonymous.uVersion = NOTIFYICON_VERSION_4;
                            Shell_NotifyIconW(NIM_SETVERSION, &data);
                        }
                    }
                }
                shown = if installed { next } else { EXIT };
            }
        }
        if shown != next {
            retry_at = Some(Instant::now() + Duration::from_secs(5));
        } else if requests.recv().is_err() {
            break;
        }
    }
    // SAFETY: this worker owns every successfully created icon until shutdown.
    unsafe {
        if installed {
            Shell_NotifyIconW(NIM_DELETE, &data);
        }
        for icon in icons {
            if !icon.is_null() {
                DestroyIcon(icon);
            }
        }
    }
}

fn draw(frame: u8) -> HICON {
    use gtk::cairo::{Context, Format, ImageSurface};
    let Ok(surface) = ImageSurface::create(Format::ARgb32, 32, 32) else {
        return null_mut();
    };
    let Ok(cr) = Context::new(&surface) else {
        return null_mut();
    };
    crate::ui::draw_mark(&cr, 32, (frame > 0).then(|| f64::from(frame - 1) / 4.));
    drop(cr);
    let mut icon = null_mut();
    let _ = surface.with_data(|bytes| {
        if bytes.len() != 32 * 32 * 4 {
            return;
        }
        let mut mask = [0u8; 128];
        for (index, pixel) in bytes.as_chunks::<4>().0.iter().enumerate() {
            if pixel[3] == 0 {
                mask[index / 8] |= 0x80 >> (index % 8);
            }
        }
        // SAFETY: CreateIcon copies our 32x32, 1-bit mask and little-endian
        // premultiplied BGRA bitmap. No widget or GTK object crosses threads.
        icon = unsafe {
            CreateIcon(
                GetModuleHandleW(null()),
                32,
                32,
                1,
                32,
                mask.as_ptr(),
                bytes.as_ptr(),
            )
        };
    });
    icon
}
