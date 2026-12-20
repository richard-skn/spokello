//! Hyprland's portal registers action IDs, but does not bind the proposed keys.
//! Use the Lua IPC of current Omarchy. No edits to hyprland.lua or bindings.lua.
use super::{Binding, Target};
use crate::Result;
use serde::Deserialize;
use std::{
    env,
    io::{Read, Write},
    net::Shutdown,
    os::unix::{fs::MetadataExt, net::UnixStream},
    path::{Path, PathBuf},
    sync::Mutex,
    thread,
    time::Duration,
};
use zeroize::Zeroizing;

const OFFLINE: &str = "Keine Verbindung zu Hyprland. Starte Spokello im angemeldeten Desktop.";
const FAILED: &str =
    "Kürzel nicht aktiv. Prüfe die Lua-Konfiguration von Hyprland und wähle freie Tasten.";
const TAG: &str = "Spokello GTK · ";

fn sockets() -> Option<PathBuf> {
    let dir = PathBuf::from(env::var_os("XDG_RUNTIME_DIR")?);
    let instance = env::var("HYPRLAND_INSTANCE_SIGNATURE").ok()?;
    let meta = dir.symlink_metadata().ok()?;
    // SAFETY: geteuid reads a scalar value.
    if !dir.is_absolute()
        || !meta.is_dir()
        || meta.uid() != unsafe { libc::geteuid() }
        || meta.mode() & 0o077 != 0
        || instance.is_empty()
        || instance.len() > 128
        || !instance
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b"_-".contains(&b))
    {
        return None;
    }
    Some(dir.join("hypr").join(instance))
}

fn query(dir: &Path, request: &str, limit: u64) -> Result<Zeroizing<Vec<u8>>> {
    let mut stream = UnixStream::connect(dir.join(".socket.sock")).map_err(|_| OFFLINE)?;
    let timeout = Some(Duration::from_millis(330));
    stream.set_read_timeout(timeout).map_err(|_| OFFLINE)?;
    stream.set_write_timeout(timeout).map_err(|_| OFFLINE)?;
    if stream.write(request.as_bytes()).map_err(|_| OFFLINE)? != request.len() {
        return Err(OFFLINE.into());
    }
    let mut bytes = Zeroizing::new(Vec::new());
    stream
        .take(limit + 1)
        .read_to_end(&mut bytes)
        .map_err(|_| OFFLINE)?;
    if bytes.len() as u64 > limit {
        return Err(OFFLINE.into());
    }
    Ok(bytes)
}

fn parse_window(bytes: &[u8]) -> Option<Target> {
    // Discard titles and other unneeded fields during deserialization.
    #[derive(Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Window {
        pid: u32,
        class: String,
        address: String,
        mapped: bool,
        hidden: bool,
        visible: Option<bool>,
        accepts_input: Option<bool>,
    }
    let w: Window = serde_json::from_slice(bytes).ok()?;
    if !w.mapped
        || w.hidden
        || w.visible == Some(false)
        || w.accepts_input == Some(false)
        || u64::from_str_radix(w.address.strip_prefix("0x")?, 16).ok()? == 0
    {
        return None;
    }
    Target::new(w.pid, w.address, &w.class)
}

pub(super) fn focus() -> Option<Target> {
    parse_window(&query(&sockets()?, "j/activewindow", 64 * 1024).ok()?)
}

#[derive(Deserialize)]
struct Existing {
    key: String,
    modmask: u32,
    release: bool,
    #[serde(default)]
    description: String,
}

impl Existing {
    // The compositor can outlive an upgrade in the same login session.
    fn ours(&self) -> bool {
        self.description.starts_with(TAG) || self.description.starts_with("Whisperless GTK · ")
    }
}

fn find_conflicts(keys: &[Binding], existing: &[Existing]) -> Result<()> {
    for key in keys {
        for bind in existing {
            if bind.modmask == key.mask && bind.key.eq_ignore_ascii_case(&key.key) && !bind.ours() {
                return Err(format!("{} ist in Hyprland bereits belegt.", key.trigger()));
            }
        }
    }
    Ok(())
}

fn script(keys: &[Binding]) -> String {
    // Bind handles are scoped to one compositor session. Never unbind a key by name:
    // other applications may have registered an additional binding in the meantime.
    let mut lua = String::from(
        r#"/eval local old = _G.__whisperless_gtk_v1
if old and (type(old) ~= "table" or old.owner ~= "Whisperless GTK" or type(old.binds) ~= "table") then
  error("occupied shortcut namespace")
end
if old then
  for _, b in ipairs(old.binds) do
    if type(b) ~= "userdata" or (b.enabled ~= nil
        and not (b.description or ""):match("^Whisperless GTK · ")
        and not (b.description or ""):match("^Spokello GTK · ")) then
      error("foreign binding")
    end
  end
end
local fresh = {}
local function remove(items)
  for _, b in ipairs(items) do b:remove() end
end
local function add(keys, cmd, release, desc)
  local b = hl.bind(keys, hl.dsp.exec_cmd(cmd), { release=release, description=desc })
  if not b then error("unsupported shortcut") end
  fresh[#fresh+1] = b
end
local ok = pcall(function()
"#,
    );
    for key in keys {
        for pressed in [true, false] {
            let Some(action) = key.action(pressed) else {
                continue;
            };
            let suffix = if key.mode == "cancel" {
                String::new()
            } else {
                format!(" {}", key.mode)
            };
            lua.push_str(&format!(
                "add('{}','/usr/bin/whisperless-gtk {action}{suffix}',{},'{TAG}{}')\n",
                key.trigger(),
                !pressed,
                key.mode
            ));
        }
    }
    lua.push_str(
        r#"end)
if not ok then remove(fresh) error("invalid shortcut") end
if old then remove(old.binds) end
_G.__whisperless_gtk_v1 = { owner = "Whisperless GTK", binds = fresh }"#,
    );
    lua
}

fn bindings(dir: &Path) -> Result<Vec<Existing>> {
    serde_json::from_slice(&query(dir, "j/binds", 2 * 1024 * 1024)?).map_err(|_| FAILED.into())
}

fn set(dir: &Path, keys: &[Binding]) -> Result<()> {
    let before = bindings(dir)?;
    find_conflicts(keys, &before)?;
    if keys.is_empty() && !before.iter().any(Existing::ours) {
        return Ok(());
    }
    if &**query(dir, &script(keys), 8192)? != b"ok" {
        return Err(FAILED.into());
    }
    let after = bindings(dir)?;
    let owned = after.iter().filter(|b| b.ours()).collect::<Vec<_>>();
    let mut count = 0;
    for key in keys {
        for pressed in [true, false] {
            if key.action(pressed).is_none() {
                continue;
            }
            if !owned.iter().any(|b| {
                b.modmask == key.mask
                    && b.key.eq_ignore_ascii_case(&key.key)
                    && b.release != pressed
                    && b.description == format!("{TAG}{}", key.mode)
            }) {
                return Err(FAILED.into());
            }
            count += 1;
        }
    }
    if count != owned.len() {
        return Err(FAILED.into());
    }
    Ok(())
}

enum Registration {
    Idle,
    Watching {
        keys: Vec<Binding>,
        stream: UnixStream,
    },
    Stopped,
}

static REGISTRATION: Mutex<Registration> = Mutex::new(Registration::Idle);

fn watch(dir: PathBuf, mut events: UnixStream) {
    // Config reload resets Lua globals and all transient bindings. Only react to the
    // exact reload event, retaining neither window titles nor any other events.
    let mut buf = Zeroizing::new([0u8; 4096]);
    let mut matched = 0usize;
    const RELOAD: &[u8] = b"configreloaded>>\n";
    while let Ok(n) = events.read(buf.as_mut_slice()) {
        if n == 0 {
            break;
        }
        let mut update = false;
        for byte in &buf[..n] {
            if RELOAD.get(matched) == Some(byte) {
                matched += 1;
            } else {
                matched = RELOAD.len() + 1;
            }
            if *byte == b'\n' {
                update |= matched == RELOAD.len();
                matched = 0;
            }
        }
        if update
            && let Ok(state) = REGISTRATION.lock()
            && let Registration::Watching { keys, .. } = &*state
        {
            let _ = set(&dir, keys);
        }
    }
}

pub(super) fn install(keys: &[Binding]) -> Result<()> {
    let dir = sockets().ok_or(OFFLINE)?;
    REGISTRATION.lock().map_err(|_| FAILED)?.install(dir, keys)
}

pub(super) fn shutdown() {
    // A quit request may arrive before GTK sees the registration worker's result.
    // Serialize it with both registration and reload, including workers not yet started.
    if let Some(dir) = sockets()
        && let Ok(mut state) = REGISTRATION.lock()
    {
        state.shutdown(&dir);
    }
}

impl Registration {
    fn disconnect(&mut self) {
        if let Self::Watching { stream, .. } = self {
            let _ = stream.shutdown(Shutdown::Both);
        }
    }

    fn shutdown(&mut self, dir: &Path) {
        self.disconnect();
        *self = Self::Stopped;
        let _ = set(dir, &[]);
    }

    fn install(&mut self, dir: PathBuf, keys: &[Binding]) -> Result<()> {
        if matches!(self, Self::Stopped) {
            return Ok(());
        }
        set(&dir, keys)?;
        self.disconnect();
        *self = Self::Idle;
        if !keys.is_empty()
            && let Ok(stream) = UnixStream::connect(dir.join(".socket2.sock"))
            && let Ok(events) = stream.try_clone()
            && thread::Builder::new()
                .name("shortcuts".into())
                .spawn(move || watch(dir, events))
                .is_ok()
        {
            *self = Self::Watching {
                keys: keys.to_vec(),
                stream,
            };
        }
        Ok(())
    }
}
