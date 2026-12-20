//! Win32 GTK may have no session bus. Elect one process per interactive session
//! and forward only fixed UI actions via a message-only window on the GTK thread.
use crate::App;
use gtk::glib;
use std::{
    cell::{Cell, OnceCell},
    os::windows::io::{FromRawHandle, OwnedHandle},
    ptr::{null, null_mut},
    thread,
    time::Duration,
};
use windows_sys::{
    Win32::{
        Foundation::{ERROR_ALREADY_EXISTS, GetLastError, HWND, LPARAM, LRESULT, WPARAM},
        System::{
            LibraryLoader::GetModuleHandleW,
            RemoteDesktop::{
                NOTIFY_FOR_THIS_SESSION, ProcessIdToSessionId, WTSRegisterSessionNotification,
                WTSUnRegisterSessionNotification,
            },
            Threading::CreateMutexW,
        },
        UI::WindowsAndMessaging::*,
    },
    core::w,
};

#[path = "tray.rs"]
pub(crate) mod tray;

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
    static SESSION: Cell<Option<(HWND, Option<u32>)>> = const { Cell::new(None) };
    static CHANGE: Cell<Option<bool>> = const { Cell::new(None) };
    static TASKBAR: Cell<Option<(HWND, u32)>> = const { Cell::new(None) };
}

pub fn revocation_pending() -> bool {
    CHANGE.get() == Some(true)
}

fn session_changed(window: HWND, action: WPARAM, param: LPARAM) {
    let Ok(session) = u32::try_from(param) else {
        return;
    };
    if SESSION.get() != Some((window, Some(session))) {
        return;
    }
    let suspend = match u32::try_from(action) {
        Ok(
            WTS_SESSION_LOCK
            | WTS_SESSION_LOGOFF
            | WTS_CONSOLE_DISCONNECT
            | WTS_REMOTE_DISCONNECT
            | WTS_SESSION_TERMINATE,
        ) => true,
        Ok(WTS_SESSION_UNLOCK | WTS_SESSION_LOGON | WTS_CONSOLE_CONNECT | WTS_REMOTE_CONNECT) => {
            false
        }
        _ => return,
    };
    // These messages can revoke access, never grant it. Coalesce bursts,
    // retaining a lock even if the unlock arrives in the same message batch.
    if suspend && !revocation_pending() {
        crate::audio::revoke_session();
    }
    if CHANGE
        .replace(Some(suspend || revocation_pending()))
        .is_some()
    {
        return;
    }
    glib::idle_add_local_once(|| {
        let suspend = CHANGE.take() == Some(true);
        RECEIVER.with(|slot| {
            if let Some(app) = slot.get()
                && !app.0.terminating.get()
            {
                if suspend {
                    app.suspend_session();
                }
                app.check_session();
            }
        });
    });
}

/// Session services may not be ready at login. Retry on a verified session,
/// without polling the registration after the first successful subscription.
pub fn watch_session() {
    let Some((hwnd, None)) = SESSION.get() else {
        return;
    };
    let mut id = 0;
    // SAFETY: the message window belongs to this GTK thread until shutdown.
    unsafe {
        if ProcessIdToSessionId(std::process::id(), &mut id) != 0
            && WTSRegisterSessionNotification(hwnd, NOTIFY_FOR_THIS_SESSION) != 0
        {
            SESSION.set(Some((hwnd, Some(id))));
        }
    }
}

pub fn stop() {
    if let Some((window, _)) = TASKBAR.take() {
        // SAFETY: this hidden window belongs to the GTK thread.
        unsafe { DestroyWindow(window) };
    }
    if let Some((hwnd, Some(_))) = SESSION.take() {
        // SAFETY: called on GTK shutdown, before the message window is destroyed.
        unsafe {
            WTSUnRegisterSessionNotification(hwnd);
        }
    }
    tray::stop();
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
        if !RECEIVER.with(|slot| slot.set(app.clone()).is_ok()) {
            return false;
        }
        let hwnd = CreateWindowExW(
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
        );
        if hwnd.is_null() {
            return false;
        }
        SESSION.set(Some((hwnd, None)));
        watch_session();
        // HWND_MESSAGE cannot receive broadcasts. Keep the shell listener
        // invisible and separate from the IPC and session window above.
        let created = RegisterWindowMessageW(w!("TaskbarCreated"));
        let listener = WNDCLASSW {
            hInstance: module,
            lpfnWndProc: Some(taskbar_event),
            lpszClassName: w!("app.whisperless.Desktop.Taskbar"),
            ..Default::default()
        };
        if created != 0 && RegisterClassW(&listener) != 0 {
            let shell = CreateWindowExW(
                WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE,
                listener.lpszClassName,
                null(),
                WS_POPUP,
                0,
                0,
                0,
                0,
                null_mut(),
                null_mut(),
                module,
                null(),
            );
            if !shell.is_null() {
                TASKBAR.set(Some((shell, created)));
            }
        }
        tray::start(hwnd);
        true
    }
}

unsafe extern "system" fn taskbar_event(
    window: HWND,
    id: u32,
    action: WPARAM,
    param: LPARAM,
) -> LRESULT {
    if TASKBAR.get() == Some((window, id)) {
        tray::restore();
        return 0;
    }
    if id == WM_CLOSE {
        return 0;
    }
    // SAFETY: normal Win32 dispatch. This class never accepts IPC commands.
    unsafe { DefWindowProcW(window, id, action, param) }
}

unsafe extern "system" fn receive(window: HWND, id: u32, action: WPARAM, param: LPARAM) -> LRESULT {
    if id == WM_CLOSE {
        return 0;
    }
    if id == WM_WTSSESSION_CHANGE {
        session_changed(window, action, param);
        return 0;
    }
    if id == tray::MESSAGE {
        if tray::selected(param) {
            // Opening the app while dictating would take focus from the editor.
            glib::idle_add_local_once(|| {
                RECEIVER.with(|slot| {
                    if let Some(app) = slot.get()
                        && !app.0.audio.active()
                        && !app.locked()
                    {
                        app.command(&[]);
                    }
                })
            });
        }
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
