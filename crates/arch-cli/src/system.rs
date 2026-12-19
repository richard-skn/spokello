use crate::Result;
use std::{
    env,
    ffi::OsStr,
    io::{self, Read, Write},
    os::fd::AsRawFd,
    os::unix::fs::FileTypeExt,
    path::Path,
    process::{Child, Command, ExitStatus, Stdio},
    sync::atomic::{AtomicBool, Ordering},
    thread,
    time::{Duration, Instant},
};

static STOP: AtomicBool = AtomicBool::new(false);

extern "C" fn interrupt(_: libc::c_int) {
    STOP.store(true, Ordering::Relaxed);
}
pub fn interrupted() -> bool {
    STOP.load(Ordering::Relaxed)
}

pub fn watch_signals(enabled: bool) -> Result<()> {
    watch(
        &[libc::SIGTERM, libc::SIGINT, libc::SIGHUP, libc::SIGQUIT],
        enabled,
    )
}

pub fn watch_terminal() -> Result<()> {
    // Ctrl+Z or a foreground handoff must not leave a suspended recording behind.
    watch(&[libc::SIGTSTP, libc::SIGTTIN, libc::SIGTTOU], true)
}

fn watch(signals: &[libc::c_int], enabled: bool) -> Result<()> {
    let handler = if enabled {
        interrupt as *const () as libc::sighandler_t
    } else {
        libc::SIG_DFL
    };
    for &signal in signals {
        // SAFETY: this handler only sets a lock-free flag, without allocating or doing I/O.
        if unsafe { libc::signal(signal, handler) } == libc::SIG_ERR {
            return Err("Sicherer Abbruch nicht verfügbar.".into());
        }
    }
    Ok(())
}

fn command(program: &str) -> Command {
    let mut cmd = Command::new(program);
    cmd.env_clear();
    for key in [
        "HOME",
        "XDG_CONFIG_HOME",
        "XDG_RUNTIME_DIR",
        "WAYLAND_DISPLAY",
        "DBUS_SESSION_BUS_ADDRESS",
    ] {
        if let Some(value) = std::env::var_os(key) {
            cmd.env(key, value);
        }
    }
    cmd.env("LANG", "C.UTF-8");
    cmd
}

pub struct Process(pub Child);

impl Drop for Process {
    fn drop(&mut self) {
        let _ = self.0.kill();
        let _ = self.0.wait();
    }
}

fn spawn(cmd: &mut Command) -> io::Result<Process> {
    #[cfg(target_os = "linux")]
    {
        use std::os::unix::process::CommandExt;
        // SAFETY: pre_exec only performs Linux system calls. Also close the race where
        // the owner exited between fork and the registration of the parent-death signal.
        unsafe {
            let parent = libc::getpid();
            cmd.pre_exec(move || {
                if libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGKILL) != 0
                    || libc::getppid() != parent
                {
                    return Err(io::Error::from_raw_os_error(libc::ECANCELED));
                }
                Ok(())
            });
        }
    }
    cmd.stderr(Stdio::null()).spawn().map(Process)
}

pub fn nonblocking(pipe: &impl AsRawFd) -> io::Result<()> {
    // SAFETY: the caller owns this open descriptor.
    unsafe {
        let fd = pipe.as_raw_fd();
        let flags = libc::fcntl(fd, libc::F_GETFL);
        if flags < 0 || libc::fcntl(fd, libc::F_SETFL, flags | libc::O_NONBLOCK) < 0 {
            return Err(io::Error::last_os_error());
        }
    }
    Ok(())
}

const NO_RECORDER: &str = "pw-record nicht verfügbar oder inkompatibel. Prüfe die PipeWire-Werkzeuge deiner Distribution.";

pub fn prepare_recorder(input: Option<&str>) -> Result<Command> {
    let help = query(
        command("/usr/bin/pw-record").arg("--help"),
        Instant::now() + Duration::from_secs(1),
        8192,
    )
    .ok_or(NO_RECORDER)?;
    let supports = |flag| help.split_ascii_whitespace().any(|word| word == flag);
    if !["--rate", "--channels", "--format"]
        .into_iter()
        .all(supports)
    {
        return Err(NO_RECORDER.into());
    }
    let mut cmd = command("/usr/bin/pw-record");
    // Older PipeWire versions send raw samples to "-" implicitly.
    if supports("--raw") {
        cmd.arg("--raw");
    }
    cmd.args(["--rate=24000", "--channels=1", "--format=s16"]);
    if let Some(input) = input {
        // WirePlumber otherwise permits a missing or disconnected source to fall back.
        cmd.arg(format!("--target={input}")).arg(concat!(
            r#"--properties={"node.dont-fallback":true,"node.dont-reconnect":true,"#,
            r#""node.dont-move":true,"node.follow-default-target":false}"#
        ));
    }
    cmd.arg("-").stdin(Stdio::null()).stdout(Stdio::piped());
    Ok(cmd)
}

pub fn recorder(mut cmd: Command) -> Result<Process> {
    let child = spawn(&mut cmd).map_err(|_| NO_RECORDER)?;
    nonblocking(child.0.stdout.as_ref().expect("piped"))
        .map_err(|_| "Mikrofon kann nicht gelesen werden.")?;
    Ok(child)
}

pub fn stop_recording(child: &mut Process) -> Result<()> {
    // A dead recorder can still accept kill(2) as a zombie. Never approve its exit.
    if !matches!(child.0.try_wait(), Ok(None)) {
        return Err("Die Aufnahme wurde unterbrochen.".into());
    }
    // SAFETY: the child has not been reaped. SIGTERM lets pw-record flush the final PCM packet.
    if unsafe { libc::kill(child.0.id() as libc::pid_t, libc::SIGTERM) } != 0 {
        return Err("Die Aufnahme wurde unterbrochen.".into());
    }
    Ok(())
}

// PipeWire 1.6.12's pw-cat only returns 0 on drain. Its SIGTERM handler quits
// the loop without setting drained, even after a successful recording.
pub fn recorder_exit_ok(status: ExitStatus, stopping: bool) -> bool {
    status.success() || (stopping && status.code() == Some(1))
}

// Bound both the write and wait: wl-copy can stall if the compositor is unavailable.
fn deliver(cmd: &mut Command, mut bytes: &[u8], budget: Duration) -> io::Result<()> {
    let mut child = spawn(cmd.stdin(Stdio::piped()).stdout(Stdio::null()))?;
    let mut pipe = child.0.stdin.take();
    nonblocking(pipe.as_ref().expect("piped"))?;
    let start = Instant::now();
    while start.elapsed() < budget {
        if bytes.is_empty() {
            pipe.take();
            if let Some(status) = child.0.try_wait()? {
                return if status.success() {
                    Ok(())
                } else {
                    Err(io::Error::other("helper"))
                };
            }
        } else {
            match pipe.as_mut().expect("piped").write(bytes) {
                Ok(n) if n > 0 => {
                    bytes = &bytes[n..];
                    continue;
                }
                Err(e) if e.kind() == io::ErrorKind::WouldBlock => {}
                _ => return Err(io::ErrorKind::BrokenPipe.into()),
            }
        }
        thread::sleep(Duration::from_millis(10));
    }
    Err(io::ErrorKind::TimedOut.into())
}

// Only small machine-readable responses from the fixed system tools are accepted.
fn query(cmd: &mut Command, deadline: Instant, limit: u64) -> Option<String> {
    let mut child = spawn(cmd.stdin(Stdio::null()).stdout(Stdio::piped())).ok()?;
    while Instant::now() < deadline {
        if let Some(status) = child.0.try_wait().ok()? {
            if !status.success() {
                return None;
            }
            let mut result = String::new();
            let pipe = child.0.stdout.take()?;
            nonblocking(&pipe).ok()?;
            let n = pipe.take(limit + 1).read_to_string(&mut result).ok()?;
            return (n as u64 <= limit && Instant::now() < deadline).then_some(result);
        }
        thread::sleep(Duration::from_millis(4));
    }
    None
}

pub const NO_DISPLAY: &str = "Keine Wayland-Verbindung für --copy. Prüfe WAYLAND_DISPLAY.";
pub const NO_COPY: &str = "Für --copy brauchst du wl-clipboard ab 2.3 mit --sensitive. Wenn du eine dauerhafte Notiz möchtest, wähle --note.";

pub fn require_copy() -> Result<()> {
    let runtime = env::var_os("XDG_RUNTIME_DIR").ok_or(NO_DISPLAY)?;
    let display = env::var_os("WAYLAND_DISPLAY").unwrap_or_else(|| "wayland-0".into());
    check_copy(&Path::new(&runtime).join(display))
}

// Inspect capabilities before recording. Never send clipboard data as a probe.
pub(super) fn check_copy(display: &Path) -> Result<()> {
    if !display.metadata().is_ok_and(|m| m.file_type().is_socket()) {
        return Err(NO_DISPLAY.into());
    }
    let help = query(
        command("/usr/bin/wl-copy").arg("--help"),
        Instant::now() + Duration::from_secs(1),
        4096,
    )
    .ok_or(NO_COPY)?;
    if !help
        .split_ascii_whitespace()
        .any(|word| word == "--sensitive")
    {
        return Err(NO_COPY.into());
    }
    Ok(())
}

// "auto" also finds the graphical session from a user service. Remember its ID so a
// later switch cannot authorize this capture against a different unlocked session.
pub fn active_session() -> Option<String> {
    let desktop = ["XDG_CURRENT_DESKTOP", "XDG_SESSION_DESKTOP"]
        .iter()
        .filter_map(|key| env::var(key).ok())
        .any(|v| v.split(':').any(|s| s.eq_ignore_ascii_case("hyprland")));
    check_session(
        desktop,
        env::var_os("HYPRLAND_INSTANCE_SIGNATURE").as_deref(),
    )
}

pub(super) fn check_session(hyprland: bool, instance: Option<&OsStr>) -> Option<String> {
    let deadline = Instant::now() + Duration::from_millis(300);
    let result = query(
        command("/usr/bin/loginctl").args([
            "show-session",
            "auto",
            "-p",
            "Id",
            "-p",
            "Active",
            "-p",
            "LockedHint",
            "--no-pager",
        ]),
        deadline,
        128,
    )?;
    let mut fields = result.lines().collect::<Vec<_>>();
    fields.sort_unstable();
    let ["Active=yes", id, "LockedHint=no"] = fields.as_slice() else {
        return None;
    };
    let id = id.strip_prefix("Id=")?;
    if id.is_empty() || id.len() >= 64 || !id.bytes().all(|b| b.is_ascii_alphanumeric()) {
        return None;
    }
    // Hyprland knows its compositor lock even if the desktop has not updated logind.
    if hyprland || instance.is_some() {
        let signature = instance?.to_str()?;
        if signature.is_empty()
            || signature.len() > 128
            || !signature
                .bytes()
                .all(|c| c.is_ascii_alphanumeric() || b"_-".contains(&c))
        {
            return None;
        }
        let state = query(
            command("/usr/bin/hyprctl")
                .env("HYPRLAND_INSTANCE_SIGNATURE", signature)
                .arg("locked"),
            deadline,
            16,
        )?;
        if state.trim_end_matches(['\r', '\n']) != "false" {
            return None;
        }
    }
    Some(id.to_owned())
}

pub fn copy(text: &str) -> Result<()> {
    deliver(
        command("/usr/bin/wl-copy").args(["--sensitive", "--type", "text/plain;charset=utf-8"]),
        text.as_bytes(),
        Duration::from_secs(4),
    )
    .map_err(|_| "Kopieren fehlgeschlagen. Prüfe Wayland und das Paket wl-clipboard.".into())
}

pub fn notify(message: &'static str) {
    let _ = deliver(
        command("/usr/bin/notify-send").args([
            "--transient",
            "--expire-time=2000",
            "Whisperless",
            message,
        ]),
        &[],
        Duration::from_secs(1),
    );
}
