//! RegisterHotKey is thread-bound. While idle this thread blocks in GetMessage.
//! Only a held, registered key is checked for release. No keyboard hook.
use super::{
    Shortcut,
    shared::{Binding, dispatch, parse_bindings},
};
use crate::Result;
use gtk::glib;
use std::{
    ptr::null_mut,
    sync::{
        Mutex,
        atomic::{AtomicU64, Ordering},
        mpsc,
    },
    thread,
    time::{Duration, Instant},
};
use windows_sys::Win32::{
    System::{SystemInformation::GetTickCount64, Threading::GetCurrentThreadId},
    UI::{Input::KeyboardAndMouse::*, WindowsAndMessaging::*},
};

const FAILED: &str = "Windows konnte die globalen Tastenkürzel nicht einrichten.";
const UNKNOWN: &str = "Diese Taste wird vom Windows-Tastaturlayout nicht unterstützt.";
const REBIND: u32 = WM_APP + 1;
static RESUMED: AtomicU64 = AtomicU64::new(0);

pub(crate) fn resume_shortcuts() {
    // SAFETY: read the system tick counter. Reject the entire unlock tick
    // rather than comparing two clocks with different resolutions.
    RESUMED.store(unsafe { GetTickCount64() }, Ordering::Release);
}

#[derive(PartialEq, Eq, Clone, Copy)]
struct Chord {
    mods: u32,
    key: u32,
}

fn chord(key: &Binding) -> Result<Chord> {
    let mut mods = 0;
    for (bit, native) in [
        (1, MOD_SHIFT),
        (4, MOD_CONTROL),
        (8, MOD_ALT),
        (64, MOD_WIN),
    ] {
        if key.mask & bit != 0 {
            mods |= native;
        }
    }
    let vk = match key.key.as_str() {
        k if k.len() == 1 && k.as_bytes()[0].is_ascii_alphanumeric() => {
            k.as_bytes()[0].to_ascii_uppercase() as u16
        }
        "F12" => return Err("F12 ist unter Windows reserviert. Wähle eine andere Taste.".into()),
        k if k.starts_with('F') => VK_F1 + k[1..].parse::<u16>().map_err(|_| UNKNOWN)? - 1,
        "space" => VK_SPACE,
        "Return" => VK_RETURN,
        "Tab" => VK_TAB,
        "Escape" => VK_ESCAPE,
        "BackSpace" => VK_BACK,
        "Insert" => VK_INSERT,
        "Delete" => VK_DELETE,
        "Home" => VK_HOME,
        "End" => VK_END,
        "Page_Up" => VK_PRIOR,
        "Page_Down" => VK_NEXT,
        "Up" => VK_UP,
        "Down" => VK_DOWN,
        "Left" => VK_LEFT,
        "Right" => VK_RIGHT,
        "Pause" => VK_PAUSE,
        "Menu" => VK_APPS,
        name => {
            let ch = match name {
                "comma" => b',',
                "period" => b'.',
                "minus" => b'-',
                "plus" => b'+',
                "slash" => b'/',
                "grave" => b'\x60',
                "semicolon" => b';',
                "apostrophe" => b'\'',
                "equal" => b'=',
                "bracketleft" => b'[',
                "bracketright" => b']',
                "backslash" => b'\\',
                _ => return Err(UNKNOWN.into()),
            };
            // SAFETY: VkKeyScanW maps one constant punctuation character. Avoid
            // implicit AltGr or other layout-specific modifier combinations.
            let state = unsafe { VkKeyScanW(ch as u16) };
            match state >> 8 {
                0 => (),
                1 => mods |= MOD_SHIFT,
                _ => return Err(UNKNOWN.into()),
            }
            (state & 0xff) as u16
        }
    };
    Ok(Chord {
        mods,
        key: vk as u32,
    })
}

struct Entry {
    id: i32,
    chord: Chord,
    binding: Binding,
    held: bool,
}

impl Entry {
    fn emit(&self, action: &'static str, edge: super::KeyEdge) {
        let mode = self.binding.mode.clone();
        glib::idle_add_once(move || dispatch(action, &mode, edge));
    }
    fn down(&self) -> bool {
        // SAFETY: only the high (currently pressed) bit of this registered key.
        unsafe { GetAsyncKeyState(self.chord.key as i32) < 0 }
    }
    fn hotkey(&mut self, sent: u32) {
        // Preserve the press time across both queues. GTK rejects an edge
        // predating the current session even if the key is down again.
        let mut edge = super::KeyEdge::capture();
        let down = self.down();
        let input = if down { None } else { super::last_input() };
        // Pair the clocks after any slow focus or session queries. Sampling
        // the monotonic clock first errs towards an earlier press on a stall.
        let now = Instant::now();
        // SAFETY: MSG.time holds the low 32 bits of the Windows tick count.
        let tick = unsafe { GetTickCount64() };
        let age = (tick as u32).wrapping_sub(sent);
        let resumed = RESUMED.load(Ordering::Acquire);
        if age > 500 || (resumed != 0 && tick.saturating_sub(age.into()) <= resumed) {
            return;
        }
        let Some(at) = now.checked_sub(Duration::from_millis(age.into())) else {
            return;
        };
        edge.at = at;
        if down {
            if let Some(action) = self.binding.action(true) {
                self.held = !self.binding.toggle;
                self.emit(action, edge);
            }
        } else if self.binding.mode != "cancel"
            && input.is_some_and(|t| t.wrapping_sub(sent) <= age)
        {
            // A short tap can already be up. It may only end hands-free
            // recording in the same mode, never authorize a new recording.
            self.emit("released", edge);
        }
    }
}

fn remove_extras(entries: &[Entry], keep: &[Entry]) {
    for e in entries
        .iter()
        .filter(|e| !keep.iter().any(|old| old.id == e.id))
    {
        // SAFETY: only IDs owned by this thread and no foreign HWND.
        unsafe {
            UnregisterHotKey(null_mut(), e.id);
        }
    }
}

fn replace(active: &mut Vec<Entry>, keys: Vec<Binding>) -> Result<()> {
    if active.iter().any(|k| k.held) {
        return Err("Lass die Diktiertaste vor der Änderung los.".into());
    }
    let mut next = Vec::<Entry>::new();
    let mut free = (1..=0xbfff).filter(|id| !active.iter().any(|e| e.id == *id));
    for binding in keys {
        let chord = chord(&binding)?;
        if next.iter().any(|e| e.chord == chord) {
            return Err("Dieses Kürzel ist doppelt belegt.".into());
        }
        let id = active
            .iter()
            .find(|e| e.chord == chord)
            .map(|e| e.id)
            .or_else(|| free.next())
            .ok_or(FAILED)?;
        next.push(Entry {
            id,
            chord,
            binding,
            held: false,
        });
    }
    // Register additions before replacing the old set. A conflict rolls back only
    // the additions, preserving working shortcuts without stealing other keys.
    for (i, e) in next.iter().enumerate() {
        if active.iter().any(|old| old.id == e.id) {
            continue;
        }
        // SAFETY: register one validated chord for this thread, no raw hook.
        if unsafe { RegisterHotKey(null_mut(), e.id, e.chord.mods | MOD_NOREPEAT, e.chord.key) }
            == 0
        {
            remove_extras(&next[..i], active);
            return Err(format!(
                "{} ist unter Windows bereits belegt oder reserviert.",
                e.binding.trigger()
            ));
        }
    }
    remove_extras(active, &next);
    *active = next;
    Ok(())
}

type Change = (Vec<Binding>, mpsc::Sender<Result<()>>);
struct Worker {
    id: u32,
    changes: mpsc::Sender<Change>,
}

fn run(changes: mpsc::Receiver<Change>, ready: mpsc::Sender<u32>) {
    let mut msg = MSG::default();
    // SAFETY: PeekMessage creates this thread's queue before another thread posts.
    unsafe {
        PeekMessageW(&mut msg, null_mut(), 0, 0, PM_NOREMOVE);
    }
    if ready.send(unsafe { GetCurrentThreadId() }).is_err() {
        return;
    }
    let mut keys = Vec::<Entry>::new();
    loop {
        let waiting = keys.iter().any(|e| e.held);
        // SAFETY: a valid output MSG and the current thread queue only.
        let status = unsafe {
            if waiting {
                PeekMessageW(&mut msg, null_mut(), 0, 0, PM_REMOVE)
            } else {
                GetMessageW(&mut msg, null_mut(), 0, 0)
            }
        };
        if status <= 0 {
            if !waiting {
                break;
            }
            thread::sleep(Duration::from_millis(12));
        } else if msg.message == WM_QUIT {
            break;
        } else if msg.message == REBIND {
            if let Ok((new, tx)) = changes.try_recv() {
                let _ = tx.send(replace(&mut keys, new));
            }
        } else if msg.message == WM_HOTKEY
            && let Some(key) = keys.iter_mut().find(|e| e.id as usize == msg.wParam)
            && !key.held
            && (msg.lParam as u32 >> 16) == key.chord.key
            && (msg.lParam as u32 & 0xffff & !MOD_NOREPEAT) == key.chord.mods
        {
            key.hotkey(msg.time);
        }
        for key in keys.iter_mut().filter(|k| k.held) {
            if !key.down() {
                key.held = false;
                key.emit("--release", super::KeyEdge::capture());
            }
        }
    }
    remove_extras(&keys, &[]);
}

impl Worker {
    fn start() -> Result<Self> {
        let (changes, rx) = mpsc::channel();
        let (tx, ready) = mpsc::channel();
        thread::Builder::new()
            .name("shortcuts".into())
            .spawn(move || run(rx, tx))
            .map_err(|_| FAILED)?;
        let id = ready
            .recv_timeout(Duration::from_secs(2))
            .map_err(|_| FAILED)?;
        Ok(Self { id, changes })
    }
}

pub fn apply_shortcuts(shortcuts: &[Shortcut]) -> Result<()> {
    static WORKER: Mutex<Option<Worker>> = Mutex::new(None);
    let keys = parse_bindings(shortcuts)?;
    let mut state = WORKER.lock().map_err(|_| FAILED)?;
    if state.is_none() {
        if keys.is_empty() {
            return Ok(());
        }
        *state = Some(Worker::start()?);
    }
    let worker = state.as_ref().ok_or(FAILED)?;
    let (tx, rx) = mpsc::channel();
    worker.changes.send((keys, tx)).map_err(|_| FAILED)?;
    // SAFETY: wake our own thread. Data travels through a typed channel only.
    if unsafe { PostThreadMessageW(worker.id, REBIND, 0, 0) } == 0 {
        return Err(FAILED.into());
    }
    rx.recv_timeout(Duration::from_secs(2))
        .map_err(|_| FAILED)?
}
