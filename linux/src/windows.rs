//! Native Windows desktop adapter. Direct insertion into Unicode editing
//! controls or an explicitly identified, empty UI Automation composer.
#[path = "windows/autostart.rs"]
mod autostart;
#[path = "windows/composer.rs"]
mod composer;
#[path = "windows/hotkeys.rs"]
mod hotkeys;
#[path = "windows/hud.rs"]
pub(crate) mod hud;
#[path = "windows/scale.rs"]
pub(crate) mod scale;
#[path = "desktop/shared.rs"]
mod shared;

pub use autostart::{autostart_enabled, set_autostart};
pub use hotkeys::apply_shortcuts;
pub(crate) use hotkeys::resume_shortcuts;
pub(crate) use shared::KeyEdge;
pub use shared::{Shortcut, Target, UNCERTAIN, on_shortcut, profile};
pub fn validate(shortcuts: &[Shortcut]) -> crate::Result<()> {
    shared::parse_bindings(shortcuts).map(|_| ())
}

use crate::{Result, audio};
use std::{path::Path, sync::mpsc, time::Instant};
use windows_sys::Win32::{
    Foundation::{CloseHandle, HWND},
    System::Threading::{
        OpenProcess, PROCESS_QUERY_LIMITED_INFORMATION, QueryFullProcessImageNameW,
    },
    UI::{
        Controls::{EM_GETPASSWORDCHAR, EM_GETSEL, EM_REPLACESEL},
        Input::KeyboardAndMouse::{GetLastInputInfo, IsWindowEnabled, LASTINPUTINFO},
        WindowsAndMessaging::*,
    },
};
use zeroize::Zeroizing;

const MANUAL: &str = "Kein eindeutiges Windows-Textfeld. Du kannst das Diktat kopieren.";

pub const fn hyprland() -> bool {
    false
}

fn foreground() -> Option<(Target, HWND, u32)> {
    // SAFETY: compare borrowed handles, never take ownership of a foreign window.
    unsafe {
        let window = GetForegroundWindow();
        let found = window_target(window)?;
        (window == GetForegroundWindow()).then_some(found)
    }
}

fn window_target(window: HWND) -> Option<(Target, HWND, u32)> {
    // SAFETY: the window handles remain owned by Windows. The process handle grants
    // only the right to query its file name. The output count is in UTF-16 units.
    unsafe {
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
        if ok == 0 {
            return None;
        }
        let path = String::from_utf16(path.get(..n as usize)?).ok()?;
        let name = Path::new(&path).file_stem()?.to_str()?.replace(' ', "-");
        let target = Target::new(pid, format!("{window:p}"), &name)?;
        Some((target, window, thread))
    }
}

/// Chromium and Firefox may record in a separate process. A shared filename
/// is insufficient: require the same binary and a short, intact parent chain.
/// This is only used for suggestions, never to authorize recording.
pub(crate) fn browser_helper(root: u32, mut child: u32) -> bool {
    use windows_sys::Win32::{Foundation::INVALID_HANDLE_VALUE, System::Diagnostics::ToolHelp::*};
    fn executable(pid: u32) -> Option<Vec<u16>> {
        // SAFETY: bounded UTF-16 buffer; the query handle is closed on all paths.
        unsafe {
            let h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, pid);
            if h.is_null() {
                return None;
            }
            let mut buf = vec![0; 1024];
            let mut n = buf.len() as u32;
            let ok = QueryFullProcessImageNameW(h, 0, buf.as_mut_ptr(), &mut n);
            CloseHandle(h);
            buf.truncate(n as usize);
            (ok != 0 && !buf.is_empty()).then_some(buf)
        }
    }
    let Some(binary) = executable(root) else {
        return false;
    };
    if executable(child).as_ref() != Some(&binary) {
        return false;
    }
    // SAFETY: copy only process and parent IDs from one local snapshot.
    let mut parents = std::collections::HashMap::new();
    unsafe {
        let snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
        if snapshot == INVALID_HANDLE_VALUE {
            return false;
        }
        let mut entry = PROCESSENTRY32W {
            dwSize: size_of::<PROCESSENTRY32W>() as u32,
            ..Default::default()
        };
        let mut ok = Process32FirstW(snapshot, &mut entry);
        while ok != 0 {
            parents.insert(entry.th32ProcessID, entry.th32ParentProcessID);
            ok = Process32NextW(snapshot, &mut entry);
        }
        CloseHandle(snapshot);
    }
    for _ in 0..3 {
        let Some(&parent) = parents.get(&child) else {
            return false;
        };
        if parent == root {
            return true;
        }
        if parent <= 1 || executable(parent).as_ref() != Some(&binary) {
            return false;
        }
        child = parent;
    }
    false
}

pub(crate) use composer::meeting_platform;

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

// Length and caret alone cannot distinguish two edits of the same size.
// Only fingerprint the already checked, focused, ordinary Unicode edit.
// Discard the temporary UTF-16 immediately. Never pass it to a model or UI.
fn snapshot(hwnd: HWND, length: usize) -> Option<Zeroizing<Vec<u16>>> {
    if length > 65_535 {
        return None;
    }
    if length == 0 {
        return Some(Zeroizing::new(Vec::new()));
    }
    let mut buffer = Zeroizing::new(vec![0u16; length + 2]);
    let mut read = 0;
    // SAFETY: WM_GETTEXT is marshalled by Windows. The writable buffer
    // includes the terminator and an extra unit to detect concurrent growth.
    let ok = unsafe {
        SendMessageTimeoutW(
            hwnd,
            WM_GETTEXT,
            buffer.len(),
            buffer.as_mut_ptr() as isize,
            SMTO_ABORTIFHUNG | SMTO_ERRORONEXIT | SMTO_BLOCK,
            140,
            &mut read,
        )
    };
    if ok == 0 || read != length {
        return None;
    }
    buffer.truncate(read);
    Some(buffer)
}

fn fingerprint(units: &[u16]) -> u64 {
    use std::{
        hash::{BuildHasher, RandomState},
        sync::OnceLock,
    };
    static STATE: OnceLock<RandomState> = OnceLock::new();
    STATE.get_or_init(RandomState::new).hash_one(units)
}

fn caret(hwnd: HWND) -> Option<usize> {
    let selection = message(hwnd, EM_GETSEL, None)?;
    // The packed return value is -1 when an offset does not fit in a WORD.
    (selection < u32::MAX as usize && (selection & 0xffff) == (selection >> 16))
        .then_some(selection & 0xffff)
}

#[derive(Debug, PartialEq, Eq)]
struct Snapshot {
    pub(crate) target: Target,
    // Numeric identity only. Use the handle returned by a fresh lookup to write.
    control: usize,
    field: Field,
}

#[derive(Debug, PartialEq, Eq)]
enum Field {
    Native {
        caret: usize,
        crlf_offset: Option<usize>,
        length: usize,
        rich: bool,
        stamp: u64,
    },
    Composer(Vec<i32>),
}

#[derive(Debug, Clone, Copy, Eq, PartialEq)]
pub(crate) struct Focus {
    window: usize,
    control: usize,
    pid: u32,
    thread: u32,
}

impl Focus {
    // Hotkey path: no process open, UI Automation, messages or text access.
    pub(crate) fn capture() -> Self {
        let mut pid = 0;
        // SAFETY: obtain borrowed identifiers only. A changing window is
        // ineligible for delivery, but its monitor can still anchor the HUD.
        let (window, thread) = unsafe {
            let hwnd = GetForegroundWindow();
            (hwnd, GetWindowThreadProcessId(hwnd, &mut pid))
        };
        let control = if thread != 0 && pid > 1 && pid != std::process::id() {
            focused_control(window, thread, pid, None).unwrap_or_default()
        } else {
            std::ptr::null_mut()
        };
        Self {
            window: window as usize,
            control: control as usize,
            pid,
            thread,
        }
    }

    pub(crate) fn profile(self) -> (Option<Target>, &'static str) {
        let target = window_target(self.hwnd())
            .filter(|(target, _, thread)| target.pid == self.pid && *thread == self.thread)
            .map(|(target, _, _)| target);
        let style = target.as_ref().map_or("standard", Target::profile);
        (target, style)
    }

    pub(crate) fn hwnd(self) -> HWND {
        self.window as HWND
    }

    pub(crate) fn matches(self, other: Self) -> bool {
        self.control != 0 && self == other
    }
    pub(crate) fn own_window(self) -> bool {
        self.pid == std::process::id()
    }
}

// A window/control pair is useful only together with its original GUI thread,
// process, current ownership and unchanged document. Never persist a caption.
#[derive(Clone, Copy)]
struct Pin {
    start: Focus,
    caption: Option<u64>,
}

fn caption(window: HWND, after_edit: bool) -> Option<u64> {
    let mut buffer = Zeroizing::new([0u16; 1024]);
    // SAFETY: read the top-level caption only, into a bounded local buffer.
    let len = unsafe { GetWindowTextW(window, buffer.as_mut_ptr(), buffer.len() as i32) } as usize;
    if len == 0 || len >= buffer.len() - 1 {
        return None;
    }
    let title = &buffer[..len];
    // After a native edit, Notepad can prefix the unchanged caption with '*'.
    let name = if after_edit {
        title.strip_prefix(&[u16::from(b'*')]).unwrap_or(title)
    } else {
        title
    };
    Some(fingerprint(name))
}

impl Pin {
    fn background(self) -> Option<bool> {
        // A different field/window of the same app is not a background app.
        // SAFETY: only the foreground window's owner ID is queried.
        unsafe {
            let front = GetForegroundWindow();
            if front == self.start.hwnd() {
                return Some(false);
            }
            let mut pid = 0;
            (self.caption.is_some()
                && GetWindowThreadProcessId(front, &mut pid) != 0
                && pid > 1
                && pid != self.start.pid)
                .then_some(true)
        }
    }
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum Activity {
    Foreground(u32),
    Background,
}

struct Access<'a> {
    pin: Option<Pin>,
    source: Option<composer::Source<'a>>,
}

impl Access<'_> {
    fn background(&self) -> Option<bool> {
        self.pin.map_or(Some(false), Pin::background)
    }

    fn activity(&self) -> Option<Activity> {
        if self.background()? {
            Some(Activity::Background)
        } else {
            last_input().map(Activity::Foreground)
        }
    }
}

// Release validation and the single write run on the original worker. This
// keeps the actual UI Automation object in its COM apartment for the entire
// dictation. Dropping the last sender (cancel, timeout, draft) ends the worker.
type Operation = Box<dyn FnOnce(&Snapshot, &Access<'_>) + Send>;
type EditorProbe = mpsc::Receiver<(Instant, Editor)>;

#[derive(Debug)]
pub struct Editor {
    pub(crate) target: Target,
    pub(crate) keep_initial: bool,
    worker: mpsc::Sender<Operation>,
}

impl Editor {
    fn run<T: Send + 'static>(
        &self,
        request: impl FnOnce(&Snapshot, &Access<'_>) -> T + Send + 'static,
    ) -> Option<T> {
        let (reply, result) = mpsc::channel();
        self.worker
            .send(Box::new(move |snapshot, access| {
                let _ = reply.send(request(snapshot, access));
            }))
            .ok()?;
        result.recv().ok()
    }
}

fn native(class: &str) -> bool {
    matches!(
        class,
        "edit" | "richedit20w" | "richedit50w" | "richeditd2dpt"
    )
}

pub(crate) fn editor_at_start(
    start: Focus,
    keep_initial: bool,
    permitted: impl Fn() -> bool + Send + 'static,
) -> Option<EditorProbe> {
    if !start.matches(Focus::capture()) {
        return None;
    }
    let (ready, probe) = mpsc::channel();
    std::thread::Builder::new()
        .name("dictation-editor".into())
        .spawn(move || {
            let current = || permitted() && start.matches(Focus::capture());
            if !current() {
                return None;
            }
            let (target, control, class) = focus(None, false)?;
            if control as usize != start.control || target.pid != start.pid {
                return None;
            }
            let pin = keep_initial.then(|| Pin {
                start,
                caption: caption(start.hwnd(), false),
            });
            let serve = |observed, snapshot: Snapshot, access: Access<'_>| {
                if !current() || focus(access.pin, false)?.1 != control {
                    return None;
                }
                let (worker, requests) = mpsc::channel();
                let editor = Editor {
                    target: snapshot.target.clone(),
                    keep_initial,
                    worker,
                };
                ready.send((observed, editor)).ok()?;
                for request in requests {
                    request(&snapshot, &access);
                }
                Some(())
            };
            if native(&class) {
                let access = Access { pin, source: None };
                let (field, _) = editor(&access, false, None, current)?;
                serve(Instant::now(), field, access)
            } else {
                composer::with_source(&target, |observed, id, source| {
                    let access = Access {
                        pin,
                        source: Some(source),
                    };
                    if keep_initial {
                        // SetValue replaces everything. A cleared or submitted
                        // pre-existing draft must not become eligible on release.
                        composer::capture(&access, &target, &id, current)?;
                    }
                    let snapshot = Snapshot {
                        target: target.clone(),
                        control: start.control,
                        field: Field::Composer(id),
                    };
                    serve(observed, snapshot, access)
                })
            }
        })
        .ok()?;
    Some(probe)
}

pub(crate) fn editor_at_stop(
    release: KeyEdge,
    probe: Option<EditorProbe>,
    first_sample: Instant,
    permitted: impl Fn() -> bool + Send + 'static,
) -> Option<Editor> {
    let (observed, recipient) = probe?.try_recv().ok()?;
    if observed > first_sample || observed > release.at || !permitted() {
        return None;
    }
    let valid = recipient.run(move |initial, access| {
        let expected = release.focus;
        let current =
            || permitted() && (access.pin.is_some() || expected.matches(Focus::capture()));
        if !current() {
            return false;
        }
        let id = match &initial.field {
            Field::Native { .. } => None,
            Field::Composer(id) => Some(id.as_slice()),
        };
        editor(access, false, id, current).is_some_and(|(field, _)| {
            field == *initial
                && current()
                && (access.pin.is_some()
                    || (field.control == expected.control && field.target.pid == expected.pid))
        })
    })?;
    valid.then_some(recipient)
}

fn focused_control(
    window: HWND,
    thread: u32,
    owner: u32,
    background: Option<Focus>,
) -> Option<HWND> {
    let mut info = GUITHREADINFO {
        cbSize: size_of::<GUITHREADINFO>() as u32,
        ..Default::default()
    };
    // SAFETY: only verified HWNDs and stack output buffers are passed. No target
    // memory or control contents are inspected. Focus is rechecked before writing.
    unsafe {
        if GetGUIThreadInfo(thread, &mut info) == 0
            || (info.hwndActive != window && !(background.is_some() && info.hwndActive.is_null()))
            || info.flags & !GUI_CARETBLINKING != 0
        {
            return None;
        }
        let control = if info.hwndFocus.is_null() {
            background?.control as HWND
        } else {
            info.hwndFocus
        };
        let mut pid = 0;
        if GetWindowThreadProcessId(control, &mut pid) != thread
            || pid != owner
            || GetAncestor(control, GA_ROOT) != window
            || (background.is_none() && GetForegroundWindow() != window)
        {
            return None;
        }
        Some(control)
    }
}

fn focus(pin: Option<Pin>, after_edit: bool) -> Option<(Target, HWND, String)> {
    let (target, window, thread, background) = if let Some(pin) = pin {
        let start = pin.start;
        let (target, window, thread) = window_target(start.hwnd())?;
        let background = pin.background()?;
        // SAFETY: the handles are borrowed. Reject hidden, disabled or minimized owners.
        if target.pid != start.pid
            || thread != start.thread
            || unsafe {
                IsWindowVisible(window) == 0
                    || IsWindowEnabled(window) == 0
                    || IsIconic(window) != 0
            }
            || (pin.caption != caption(window, false)
                && (!after_edit || pin.caption != caption(window, true)))
        {
            return None;
        }
        (target, window, thread, background.then_some(start))
    } else {
        let (target, window, thread) = foreground()?;
        (target, window, thread, None)
    };
    if target.profile() == "terminal" {
        return None;
    }
    let control = focused_control(window, thread, target.pid, background)?;
    if pin.is_some_and(|p| {
        p.start.control != control as usize || p.background() != Some(background.is_some())
    }) {
        return None;
    }
    // SAFETY: inspect only the current control and use a bounded class buffer.
    unsafe {
        if IsWindowUnicode(control) == 0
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
        Some((target, control, class))
    }
}

fn editable(control: HWND, multiline: bool) -> bool {
    // SAFETY: the style query uses a borrowed handle; no pointer is retained.
    let style = unsafe { GetWindowLongW(control, GWL_STYLE) };
    style != 0
        && style & (ES_PASSWORD | ES_READONLY | ES_NUMBER) == 0
        && (!multiline || style & ES_MULTILINE != 0)
        && message(control, EM_GETPASSWORDCHAR, None) == Some(0)
}

fn editor(
    access: &Access<'_>,
    multiline: bool,
    composer_id: Option<&[i32]>,
    permitted: impl Fn() -> bool,
) -> Option<(Snapshot, HWND)> {
    let (target, control, class) = focus(access.pin, false)?;
    let field = if native(&class) {
        if composer_id.is_some() || !editable(control, multiline) {
            return None;
        }
        let caret = caret(control)?;
        let length = message(control, WM_GETTEXTLENGTH, None)?;
        // The target may have become protected during a blocking window message.
        if caret > length || !permitted() || !editable(control, multiline) {
            return None;
        }
        let original = snapshot(control, length)?;
        let rich = class != "edit";
        Field::Native {
            caret,
            crlf_offset: if rich {
                expanded_offset(&original, caret)
            } else {
                None
            },
            length,
            rich,
            stamp: fingerprint(&original),
        }
    } else {
        Field::Composer(composer::capture(access, &target, composer_id?, permitted)?)
    };
    let (now, handle, kind) = focus(access.pin, false)?;
    if now != target || control != handle || class != kind {
        return None;
    }
    Some((
        Snapshot {
            target,
            control: control as usize,
            field,
        },
        control,
    ))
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

// RichEdit may return CRLF through WM_GETTEXT but count each break as one
// position in EM_GETSEL. Derive the second possible offset from the original.
fn expanded_offset(original: &[u16], caret: usize) -> Option<usize> {
    let mut offset = 0;
    for _ in 0..caret {
        let unit = *original.get(offset)?;
        offset += 1;
        if unit == 13 && original.get(offset) == Some(&10) {
            offset += 1;
        }
    }
    (offset != caret).then_some(offset)
}

// The user can move the caret or select text immediately after insertion.
// Only an exact insertion into the unchanged draft at one offset is proof.
fn confirmed_edit(field: &Field, actual: &[u16], value: &[u16], after: Option<usize>) -> bool {
    let Field::Native {
        caret,
        crlf_offset,
        length,
        rich,
        stamp,
    } = *field
    else {
        return false;
    };
    let Some(growth) = actual.len().checked_sub(length) else {
        return false;
    };
    if growth < value.len() || growth - value.len() > value.iter().filter(|&&c| c == 13).count() {
        return false;
    }
    let confirms = |start: usize| {
        let end = start + growth;
        let Some(inserted) = actual.get(start..end) else {
            return false;
        };
        if inserted != value && !(rich && composer::same_lines(inserted, value)) {
            return false;
        }
        // A raw offset inside a CRLF or surrogate pair cannot be a valid
        // alternative to RichEdit's logical position.
        if start > 0
            && end < actual.len()
            && matches!(
                (actual[start - 1], actual[end]),
                (13, 10) | (0xd800..=0xdbff, 0xdc00..=0xdfff)
            )
        {
            return false;
        }
        let mut original = Zeroizing::new(Vec::with_capacity(length));
        original.extend_from_slice(&actual[..start]);
        original.extend_from_slice(&actual[end..]);
        fingerprint(&original) == stamp
    };
    let raw = confirms(caret);
    let Some(expanded) = crlf_offset else {
        return raw;
    };
    // If both conventions are possible, a correct substring at one offset
    // could be a misplaced insertion at the other. Require a matching end
    // position too, and reject repeated text that fits at both offsets.
    raw != confirms(expanded) && after == Some(caret + if raw { growth } else { value.len() })
}

// A field inspection can block on the other application. Compare the last
// input tick only across the final check, never record key or mouse data.
fn last_input() -> Option<u32> {
    let mut input = LASTINPUTINFO {
        cbSize: size_of::<LASTINPUTINFO>() as u32,
        dwTime: 0,
    };
    // SAFETY: initialized, correctly sized output buffer on this thread.
    (unsafe { GetLastInputInfo(&mut input) } != 0).then_some(input.dwTime)
}

pub fn insert(
    text: &str,
    session: &str,
    recipient: &Editor,
    permitted: impl Fn() -> bool + Send + 'static,
) -> Result<()> {
    let text = Zeroizing::new(text.to_owned());
    let session = session.to_owned();
    recipient
        .run(move |snapshot, access| write(access, &text, &session, snapshot, permitted))
        .unwrap_or_else(|| Err(UNCERTAIN.into()))
}

fn write(
    access: &Access<'_>,
    text: &str,
    session: &str,
    expected: &Snapshot,
    permitted: impl Fn() -> bool,
) -> Result<()> {
    let revision = audio::session_revision();
    let permitted = || permitted() && audio::session_revision() == revision;
    if !permitted()
        || text.trim().is_empty()
        || text.contains('\0')
        || text.len() > 1024 * 1024
        || audio::session_id().as_deref().ok() != Some(session)
    {
        return Err(MANUAL.into());
    }
    if let Field::Composer(id) = &expected.field {
        let same_focus = || {
            focus(access.pin, false).is_some_and(|(target, hwnd, _)| {
                target == expected.target && expected.control == hwnd as usize
            })
        };
        if !same_focus() {
            return Err(MANUAL.into());
        }
        return composer::insert(
            access,
            text,
            &expected.target,
            id,
            || audio::session_id().as_deref().ok() == Some(session) && same_focus(),
            permitted,
        );
    }
    let focused = |after_edit| {
        focus(access.pin, after_edit).is_some_and(|(target, control, class)| {
            target == expected.target && control as usize == expected.control && native(&class)
        })
    };
    if !focused(false) {
        return Err(MANUAL.into());
    }
    let multiline = text.contains(['\r', '\n']);
    let granted = || {
        permitted()
            && audio::session_id().as_deref().ok() == Some(session)
            && focused(false)
            && permitted()
    };
    let (active, control) = editor(access, multiline, None, granted).ok_or(MANUAL)?;
    if &active != expected {
        return Err(MANUAL.into());
    }
    let Field::Native {
        length,
        rich,
        crlf_offset,
        caret: position,
        ..
    } = active.field
    else {
        return Err(MANUAL.into());
    };
    let value = replacement(text, rich);
    let units = value.len() - 1;
    let expected_length = length
        .checked_add(units)
        .filter(|&n| n <= 65_535)
        .ok_or(MANUAL)?;
    let last = access.activity().ok_or(MANUAL)?;
    if editor(access, multiline, None, granted).is_none_or(|(field, _)| field != active)
        || !granted()
        || !editable(control, multiline)
        || caret(control) != Some(position)
        || !focused(false)
        || access.activity() != Some(last)
        || !permitted()
    {
        return Err(MANUAL.into());
    }
    if message(control, EM_REPLACESEL, Some(&value)).is_none() {
        return Err(UNCERTAIN.into());
    }
    // Only multiline RichEdit can expand the submitted line breaks. In all
    // other cases snapshot's extra code unit also detects unexpected growth.
    let readable = || {
        permitted()
            && audio::session_id().as_deref().ok() == Some(session)
            && focused(true)
            && editable(control, multiline)
            && focused(true)
            && permitted()
    };
    if (crlf_offset.is_some() || (rich && multiline)) && !readable() {
        return Err(UNCERTAIN.into());
    }
    let length = if rich && multiline {
        message(control, WM_GETTEXTLENGTH, None).ok_or(UNCERTAIN)?
    } else {
        expected_length
    };
    let after = if crlf_offset.is_some() {
        Some(caret(control).ok_or(UNCERTAIN)?)
    } else {
        None
    };
    if !readable() {
        return Err(UNCERTAIN.into());
    }
    let tick = access.activity().ok_or(UNCERTAIN)?;
    let actual = snapshot(control, length).ok_or(UNCERTAIN)?;
    if !permitted()
        || !confirmed_edit(&active.field, &actual, &value[..units], after)
        || !readable()
        || access.activity() != Some(tick)
        || !permitted()
    {
        return Err(UNCERTAIN.into());
    }
    Ok(())
}
