//! Native Windows desktop adapter. Only the focused standard Unicode editing
//! control can receive a direct insert. Unknown and browser fields stay manual.
#[path = "windows/autostart.rs"]
mod autostart;
#[path = "windows/hotkeys.rs"]
mod hotkeys;
#[path = "desktop/shared.rs"]
mod shared;

pub use autostart::{autostart_enabled, set_autostart};
pub use hotkeys::apply_shortcuts;
pub use shared::{Shortcut, Target, on_shortcut, profile};
pub fn validate(shortcuts: &[Shortcut]) -> crate::Result<()> {
    shared::parse_bindings(shortcuts).map(|_| ())
}

use crate::{Result, audio};
use std::path::Path;
use windows_sys::Win32::{
    Foundation::{CloseHandle, HWND},
    System::Threading::{
        OpenProcess, PROCESS_QUERY_LIMITED_INFORMATION, QueryFullProcessImageNameW,
    },
    UI::{
        Controls::{EM_GETPASSWORDCHAR, EM_GETSEL, EM_REPLACESEL},
        Input::KeyboardAndMouse::IsWindowEnabled,
        WindowsAndMessaging::*,
    },
};
use zeroize::Zeroizing;

const MANUAL: &str = "Kein eindeutiges Windows-Textfeld. Du kannst das Diktat kopieren.";
const UNCERTAIN: &str = "Einfügen nicht bestätigt. Prüfe das Feld vor dem Kopieren.";

pub const fn hyprland() -> bool {
    false
}

fn foreground() -> Option<(Target, HWND, u32)> {
    // SAFETY: the window handles remain owned by Windows. The process handle grants
    // only the right to query its file name. The output count is in UTF-16 units.
    unsafe {
        let window = GetForegroundWindow();
        if window.is_null() {
            return None;
        }
        let mut pid = 0;
        let thread = GetWindowThreadProcessId(window, &mut pid);
        if thread == 0 || pid == std::process::id() {
            return None;
        }
        let process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, pid);
        if process.is_null() {
            return None;
        }
        let mut path = [0u16; 1024];
        let mut n = path.len() as u32;
        let ok = QueryFullProcessImageNameW(process, 0, path.as_mut_ptr(), &mut n);
        CloseHandle(process);
        if ok == 0 || window != GetForegroundWindow() {
            return None;
        }
        let path = String::from_utf16(path.get(..n as usize)?).ok()?;
        let name = Path::new(&path).file_stem()?.to_str()?.replace(' ', "-");
        let target = Target::new(pid, format!("{window:p}"), &name)?;
        Some((target, window, thread))
    }
}

pub fn target() -> Option<Target> {
    foreground().map(|(target, _, _)| target)
}

/// Win32 marshals these built-in messages (< WM_USER) to the other process.
/// No keys, Enter, WM_SETTEXT, clipboard operations or retry are involved.
fn message(hwnd: HWND, msg: u32, replacement: Option<&[u16]>) -> Option<usize> {
    let mut reply = 0;
    let ptr = replacement.map_or(0, |s| s.as_ptr() as isize);
    // SAFETY: replacement, if present, is null-terminated UTF-16 and retained through
    // the synchronous send. The pointer to reply remains valid for this call.
    let ok = unsafe {
        SendMessageTimeoutW(
            hwnd,
            msg,
            usize::from(replacement.is_some()),
            ptr,
            SMTO_ABORTIFHUNG | SMTO_ERRORONEXIT | SMTO_BLOCK,
            140,
            &mut reply,
        )
    };
    (ok != 0).then_some(reply)
}

fn caret(hwnd: HWND) -> Option<usize> {
    let selection = message(hwnd, EM_GETSEL, None)?;
    // The packed return value is -1 when an offset does not fit in a WORD.
    (selection < u32::MAX as usize && (selection & 0xffff) == (selection >> 16))
        .then_some(selection & 0xffff)
}

#[derive(Debug, PartialEq, Eq)]
pub struct Editor {
    target: Target,
    // Numeric identity only. Use the handle returned by a fresh lookup to write.
    control: usize,
    caret: usize,
    length: usize,
    rich: bool,
}

pub fn editor_at_stop() -> Option<Editor> {
    editor(false).map(|(field, _)| field)
}

fn editor(multiline: bool) -> Option<(Editor, HWND)> {
    let (target, window, thread) = foreground()?;
    if target.profile() == "terminal" {
        return None;
    }
    let mut info = GUITHREADINFO {
        cbSize: size_of::<GUITHREADINFO>() as u32,
        ..Default::default()
    };
    // SAFETY: only verified HWNDs and stack output buffers are passed. No target
    // memory or control contents are inspected. Focus is rechecked before writing.
    unsafe {
        if GetGUIThreadInfo(thread, &mut info) == 0
            || info.hwndActive != window
            || info.hwndFocus.is_null()
            || info.flags & !GUI_CARETBLINKING != 0
        {
            return None;
        }
        let control = info.hwndFocus;
        let mut pid = 0;
        if GetWindowThreadProcessId(control, &mut pid) != thread
            || pid != target.pid
            || GetAncestor(control, GA_ROOT) != window
            || IsWindowUnicode(control) == 0
            || IsWindowVisible(control) == 0
            || IsWindowEnabled(control) == 0
        {
            return None;
        }
        let mut buf = [0u16; 96];
        let n = GetClassNameW(control, buf.as_mut_ptr(), buf.len() as i32);
        let class = String::from_utf16(buf.get(..n as usize)?)
            .ok()?
            .to_ascii_lowercase();
        if !matches!(
            class.as_str(),
            "edit" | "richedit20w" | "richedit50w" | "richeditd2dpt"
        ) {
            return None;
        }
        let style = GetWindowLongW(control, GWL_STYLE);
        if style == 0
            || style & (ES_PASSWORD | ES_READONLY | ES_NUMBER) != 0
            || (multiline && style & ES_MULTILINE == 0)
            || message(control, EM_GETPASSWORDCHAR, None)? != 0
        {
            return None;
        }
        let caret = caret(control)?;
        let length = message(control, WM_GETTEXTLENGTH, None)?;
        if caret > length
            || window != GetForegroundWindow()
            || GetGUIThreadInfo(thread, &mut info) == 0
            || info.hwndActive != window
            || info.hwndFocus != control
            || info.flags & !GUI_CARETBLINKING != 0
        {
            return None;
        }
        Some((
            Editor {
                target,
                control: control as usize,
                caret,
                length,
                rich: class != "edit",
            },
            control,
        ))
    }
}

fn replacement(text: &str, rich: bool) -> Zeroizing<Vec<u16>> {
    let mut out = Zeroizing::new(Vec::with_capacity(text.len() + 1));
    let mut units = text.encode_utf16().peekable();
    while let Some(unit) = units.next() {
        if unit == 13 || unit == 10 {
            if unit == 13 {
                units.next_if_eq(&10);
            }
            out.push(13);
            if !rich {
                out.push(10);
            }
        } else {
            out.push(unit);
        }
    }
    out.push(0);
    out
}

pub fn insert(text: &str, session: &str, expected: &Editor) -> Result<()> {
    if text.trim().is_empty()
        || text.contains('\0')
        || text.len() > 1024 * 1024
        || audio::session_id().as_deref().ok() != Some(session)
    {
        return Err(MANUAL.into());
    }
    let multiline = text.contains(['\r', '\n']);
    let (active, control) = editor(multiline).ok_or(MANUAL)?;
    if &active != expected {
        return Err(MANUAL.into());
    }
    let value = replacement(text, active.rich);
    let units = value.len() - 1;
    let expected = active.length.checked_add(units).ok_or(MANUAL)?;
    if audio::session_id().as_deref().ok() != Some(session)
        || editor(multiline).is_none_or(|(field, _)| field != active)
    {
        return Err(MANUAL.into());
    }
    if message(control, EM_REPLACESEL, Some(&value)).is_none() {
        return Err(UNCERTAIN.into());
    }
    // Rich Edit versions may report CRLF lengths while counting each break
    // as a single cursor position. Require a matching caret in that case.
    let length = message(control, WM_GETTEXTLENGTH, None).ok_or(UNCERTAIN)?;
    if length != expected {
        let breaks = value.iter().filter(|&&unit| unit == 13).count();
        if !active.rich
            || expected.checked_add(breaks) != Some(length)
            || caret(control) != Some(active.caret + units)
        {
            return Err(UNCERTAIN.into());
        }
    }
    Ok(())
}
