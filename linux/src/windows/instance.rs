//! Win32 GTK may have no session bus. Elect one process per interactive session
//! and forward only fixed UI actions via a message-only window on the GTK thread.
use crate::App;
use gtk::glib;
use std::{
    cell::OnceCell,
    os::windows::io::{FromRawHandle, OwnedHandle},
    ptr::{null, null_mut},
    thread,
    time::Duration,
};
use windows_sys::{
    Win32::{
        Foundation::{ERROR_ALREADY_EXISTS, GetLastError, HWND, LPARAM, LRESULT, WPARAM},
        System::{LibraryLoader::GetModuleHandleW, Threading::CreateMutexW},
        UI::WindowsAndMessaging::*,
    },
    core::w,
};

const CLASS: *const u16 = w!("app.whisperless.Desktop.Instance");
const REQUEST: u32 = WM_APP + 24;
const ACTIONS: [&str; 6] = [
    "",
    "--background",
    "--note",
    "--meetings",
    "--cancel",
    "--quit",
];

thread_local! {
    static RECEIVER: OnceCell<App> = const { OnceCell::new() };
}

/// The primary keeps the mutex handle alive until the GTK loop has ended.
/// A second invocation never falls through into a competing GTK process.
pub fn enter(args: &[String]) -> Result<Option<OwnedHandle>, ()> {
    let action = match args {
        [] => 0,
        [flag] if !flag.is_empty() => ACTIONS.iter().position(|s| s == flag).ok_or(())?,
        _ => return Err(()),
    };
    // SAFETY: constant UTF-16 names. Handles are either null or owned and wrapped once.
    unsafe {
        let raw = CreateMutexW(null(), 0, w!("Local\\app.whisperless.Desktop.Instance"));
        if raw.is_null() {
            return Err(());
        }
        let existing = GetLastError() == ERROR_ALREADY_EXISTS;
        let guard = OwnedHandle::from_raw_handle(raw);
        if !existing {
            return Ok(Some(guard));
        }
        drop(guard);
        if action == 1 {
            return Ok(None);
        }
        // A simultaneous login/start-menu launch can precede construction of the UI.
        for _ in 0..120 {
            let window = FindWindowExW(HWND_MESSAGE, null_mut(), CLASS, null());
            if !window.is_null() {
                let mut accepted = 0;
                let ok = SendMessageTimeoutW(
                    window,
                    REQUEST,
                    action,
                    0,
                    SMTO_ABORTIFHUNG | SMTO_BLOCK,
                    3500,
                    &mut accepted,
                );
                return if ok != 0 && accepted == 1 {
                    Ok(None)
                } else {
                    Err(())
                };
            }
            thread::sleep(Duration::from_millis(40));
        }
    }
    Err(())
}

pub fn listen(app: &App) -> bool {
    // SAFETY: registered once on the GUI thread. No GTK pointers are shared
    // with the OS. Windows destroys the message window when that thread exits.
    unsafe {
        let module = GetModuleHandleW(null());
        let class = WNDCLASSW {
            hInstance: module,
            lpfnWndProc: Some(receive),
            lpszClassName: CLASS,
            ..Default::default()
        };
        if module.is_null() || RegisterClassW(&class) == 0 {
            return false;
        }
        RECEIVER.with(|slot| slot.set(app.clone()).is_ok())
            && !CreateWindowExW(
                0,
                CLASS,
                null(),
                0,
                0,
                0,
                0,
                0,
                HWND_MESSAGE,
                null_mut(),
                module,
                null(),
            )
            .is_null()
    }
}

unsafe extern "system" fn receive(window: HWND, id: u32, action: WPARAM, param: LPARAM) -> LRESULT {
    if id == WM_CLOSE {
        return 0;
    }
    if id != REQUEST {
        // SAFETY: normal Win32 dispatch with the original input for this window.
        return unsafe { DefWindowProcW(window, id, action, param) };
    }
    let Some(&flag) = ACTIONS.get(action) else {
        return 0;
    };
    if param != 0 {
        return 0;
    }
    // Queue after the native callback to avoid re-entering a GTK action.
    // Never accept command strings, microphone activation or pointers over IPC.
    glib::idle_add_local_once(move || {
        RECEIVER.with(|slot| {
            if let Some(app) = slot.get() {
                let args = if flag.is_empty() {
                    vec![]
                } else {
                    vec![flag.to_owned()]
                };
                app.command(&args);
            }
        })
    });
    1
}
