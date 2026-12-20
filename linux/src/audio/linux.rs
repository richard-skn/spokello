//! PipeWire is the only audio backend on Linux. A disconnected explicit device must
//! never be replaced by another microphone behind the user's back.
use crate::{Result, system};
use serde_json::Value;
use std::{
    env,
    fs::{DirBuilder, File, OpenOptions},
    io::{ErrorKind, Read},
    os::unix::fs::{DirBuilderExt, MetadataExt, OpenOptionsExt},
    path::{Path, PathBuf},
    process::{Command, Stdio},
    thread,
    time::{Duration, Instant},
};

pub(super) use system::active_session as session;

pub(super) const SESSION: &str = "Sitzung gesperrt, inaktiv oder nicht erkennbar. Prüfe loginctl und bei Hyprland auch hyprctl locked.";
const MISSING: &str =
    "Das gewählte Mikrofon ist nicht verbunden. Wähle unter „Audio & Sprache“ ein anderes Gerät.";
const INPUTS: &str = "Die Mikrofone sind nicht erreichbar. Prüfe PipeWire und pw-dump.";
const INTERRUPTED: &str = "Tonquelle unterbrochen. Prüfe die Geräte in PipeWire.";
const RUNTIME: &str = "Spokello braucht einen privaten XDG_RUNTIME_DIR mit Rechten 0700.";

// The CLI locks this directory too. A legacy compositor binding and the app
// must not start simultaneous recordings, even in different processes.
pub(super) fn exclusive() -> Result<File> {
    let root = PathBuf::from(env::var_os("XDG_RUNTIME_DIR").ok_or(RUNTIME)?);
    if !root.is_absolute() {
        return Err(RUNTIME.into());
    }
    lock(&root)
}

fn lock(root: &Path) -> Result<File> {
    fn checked(path: &Path) -> Result<File> {
        let file = OpenOptions::new()
            .read(true)
            .custom_flags(libc::O_DIRECTORY | libc::O_NOFOLLOW)
            .open(path)
            .map_err(|_| RUNTIME)?;
        let meta = file.metadata().map_err(|_| RUNTIME)?;
        // SAFETY: geteuid has no arguments.
        if meta.uid() != unsafe { libc::geteuid() } || meta.mode() & 0o7777 != 0o700 {
            return Err(RUNTIME.into());
        }
        Ok(file)
    }
    checked(root)?;
    let path = root.join("whisperless");
    if let Err(error) = DirBuilder::new().mode(0o700).create(&path)
        && error.kind() != ErrorKind::AlreadyExists
    {
        return Err(RUNTIME.into());
    }
    let directory = checked(&path)?;
    directory
        .try_lock()
        .map_err(|_| tr!("Eine Aufnahme oder Schlüsselaktion ist noch aktiv."))?;
    Ok(directory)
}

fn command(path: &str) -> Command {
    let mut cmd = Command::new(path);
    cmd.env_clear().env("LANG", "C.UTF-8");
    for key in ["HOME", "XDG_RUNTIME_DIR", "XDG_CONFIG_HOME"] {
        if let Some(v) = env::var_os(key) {
            cmd.env(key, v);
        }
    }
    cmd.stdin(Stdio::null()).stdout(Stdio::piped());
    cmd
}

fn sources(graph: &[u8]) -> Result<Vec<(String, String)>> {
    let nodes = serde_json::from_slice::<Vec<Value>>(graph).map_err(|_| INPUTS)?;
    let mut inputs = Vec::new();
    for node in nodes {
        let p = &node["info"]["props"];
        if node["type"] != "PipeWire:Interface:Node"
            || !matches!(
                p["media.class"].as_str(),
                Some("Audio/Source" | "Audio/Source/Virtual")
            )
        {
            continue;
        }
        // Only stable node names, never a recycled index, the automatic selector or
        // a stream/sink. Labels are never passed to a command or used as markup.
        let Some(id) = p["node.name"].as_str().filter(|id| {
            !id.is_empty()
                && id.len() <= 255
                && !id.starts_with('-')
                && *id != "auto"
                && !id.bytes().all(|c| c.is_ascii_digit())
                && !id.contains(char::is_control)
        }) else {
            continue;
        };
        let label = ["node.description", "node.nick"]
            .iter()
            .filter_map(|key| p[*key].as_str())
            .find(|s| !s.trim().is_empty() && !s.contains(char::is_control))
            .unwrap_or(id);
        inputs.push((id.to_owned(), label.chars().take(140).collect::<String>()));
    }
    inputs.sort_unstable();
    inputs.dedup_by(|a, b| a.0 == b.0);
    inputs.sort_by(|a, b| a.1.cmp(&b.1));
    Ok(inputs)
}

fn graph() -> Result<Vec<u8>> {
    let mut cmd = command("/usr/bin/pw-dump");
    cmd.arg("--no-colors");
    // Read concurrently with the child; an ordinary graph exceeds the pipe capacity.
    let mut child = system::recorder(cmd).map_err(|_| INPUTS)?;
    let mut graph = Vec::new();
    let mut buf = [0; 32_768];
    let deadline = Instant::now() + Duration::from_secs(2);
    while Instant::now() < deadline && graph.len() <= 8 * 1024 * 1024 {
        match child.0.stdout.as_mut().expect("piped").read(&mut buf) {
            Ok(0) => match child.0.try_wait().map_err(|_| INPUTS)? {
                Some(status) if status.success() => return Ok(graph),
                Some(_) => break,
                None => {}
            },
            Ok(n) => {
                graph.extend_from_slice(&buf[..n]);
                continue;
            }
            Err(e) if matches!(e.kind(), ErrorKind::WouldBlock | ErrorKind::Interrupted) => {}
            Err(_) => break,
        }
        thread::sleep(Duration::from_millis(4));
    }
    Err(INPUTS.into())
}

pub fn devices() -> Result<Vec<(String, String)>> {
    sources(&graph()?)
}

pub fn resolve_mic(input: &str) -> Result<(String, String)> {
    let data = graph()?;
    let devices = sources(&data)?;
    if input.is_empty() && devices.len() == 1 {
        return Ok(devices[0].clone());
    }
    let mut selected = input.to_owned();
    if selected.is_empty() {
        let nodes: Vec<Value> = serde_json::from_slice(&data).map_err(|_| INPUTS)?;
        selected = nodes
            .iter()
            .filter(|n| n["type"] == "PipeWire:Interface:Metadata")
            .flat_map(|n| n["metadata"].as_array().into_iter().flatten())
            .find(|v| v["key"] == "default.audio.source" && v["subject"] == 0)
            .and_then(|v| v["value"]["name"].as_str())
            .ok_or(tr!("Wähle unter „Audio & Sprache“ ein festes Mikrofon."))?
            .into()
    }
    devices
        .into_iter()
        .find(|(id, _)| id == &selected)
        .ok_or_else(|| MISSING.into())
}

fn browser_helper(root: u32, mut child: u32) -> bool {
    let executable = |pid| std::fs::read_link(format!("/proc/{pid}/exe")).ok();
    let Some(binary) = executable(root) else {
        return false;
    };
    for _ in 0..3 {
        if child <= 1 || executable(child).as_ref() != Some(&binary) {
            return false;
        }
        let Ok(status) = std::fs::read_to_string(format!("/proc/{child}/status")) else {
            return false;
        };
        let Some(parent) = status
            .lines()
            .find_map(|l| l.strip_prefix("PPid:")?.trim().parse::<u32>().ok())
        else {
            return false;
        };
        if parent == root {
            return true;
        }
        child = parent;
    }
    false
}

fn active_input(data: &[u8], pid: u32, browser: bool) -> Result<Option<u32>> {
    let nodes = serde_json::from_slice::<Vec<Value>>(data).map_err(|_| INPUTS)?;
    let number = |n: &Value| n.as_u64().or_else(|| n.as_str()?.parse().ok());
    // Client identity comes from PipeWire's peer credentials, never from an app name
    // or a freely set application.process.id attribute.
    let clients = nodes
        .iter()
        .filter(|node| node["type"] == "PipeWire:Interface:Client")
        .filter_map(|node| {
            Some((
                number(&node["id"])?,
                u32::try_from(number(&node["info"]["props"]["pipewire.sec.pid"])?).ok()?,
            ))
        })
        .collect::<std::collections::HashMap<_, _>>();
    Ok(nodes
        .iter()
        .filter_map(|node| {
            let props = &node["info"]["props"];
            if node["type"] != "PipeWire:Interface:Node"
                || node["info"]["state"] != "running"
                || props["media.class"] != "Stream/Input/Audio"
                || props["stream.capture.sink"] == true
                || props["stream.capture.sink"] == "true"
            {
                return None;
            }
            clients.get(&number(&props["client.id"])?).copied()
        })
        .find(|&owner| owner == pid || (browser && browser_helper(pid, owner))))
}

pub fn active_capture(pid: u32) -> bool {
    matches!(capture_pid(pid, false), Ok(Some(_)))
}

pub fn capture_pid(pid: u32, browser: bool) -> Result<Option<u32>> {
    if pid <= 1 || pid == std::process::id() {
        return Ok(None);
    }
    active_input(&graph()?, pid, browser)
}

pub(super) struct Prepared(Command);

impl Prepared {
    pub(super) fn new(input: &str, monitor: bool) -> Result<Self> {
        if monitor {
            // Opt-in only. Capture the default sink monitor, never switch outputs
            // while the recording is running. This includes other apps' sounds.
            let mut cmd = command("/usr/bin/pw-record");
            cmd.args([
                "--raw", "--rate=24000", "--channels=1", "--format=s16",
                r#"--properties={"stream.capture.sink":true,"node.dont-reconnect":true,"node.dont-move":true,"node.follow-default-target":false}"#,
                "-",
            ]);
            return Ok(Self(cmd));
        }
        if !input.is_empty() && !devices()?.iter().any(|(id, _)| id == input) {
            return Err(MISSING.into());
        }
        system::prepare_recorder((!input.is_empty()).then_some(input)).map(Self)
    }

    pub(super) fn open(self) -> Result<Stream> {
        Ok(Stream {
            child: system::recorder(self.0)?,
            stopping: false,
        })
    }
}

pub(super) struct Stream {
    child: system::Process,
    stopping: bool,
}

impl Stream {
    pub(super) fn stop(&mut self) -> Result<()> {
        system::stop_recording(&mut self.child)?;
        self.stopping = true;
        Ok(())
    }

    // Some(0) is temporary starvation. Channel also rejects an unsolicited EOF.
    pub(super) fn read(&mut self, buf: &mut [u8]) -> Result<Option<usize>> {
        match self.child.0.stdout.as_mut().expect("piped").read(buf) {
            Ok(0) => match self.child.0.try_wait().map_err(|_| INTERRUPTED)? {
                Some(status) if system::recorder_exit_ok(status, self.stopping) => Ok(None),
                Some(_) => Err(INTERRUPTED.into()),
                None => Ok(Some(0)),
            },
            Ok(n) => Ok(Some(n)),
            Err(e) if matches!(e.kind(), ErrorKind::WouldBlock | ErrorKind::Interrupted) => {
                Ok(Some(0))
            }
            Err(_) => Err(INTERRUPTED.into()),
        }
    }
}
