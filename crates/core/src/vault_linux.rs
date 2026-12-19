//! Linux Secret Service via the libsecret CLI. No shell, terminal, key in argv or inherited debug logging.
use crate::vault::MAX_KEY_BYTES;
use std::{
    io::{ErrorKind, Read, Write},
    process::{Command, Stdio},
    thread,
    time::{Duration, Instant},
};
use zeroize::Zeroizing;

pub(super) const SERVICE: &str = "app.whisperless.linux.openai";
const UNAVAILABLE: &str = "Kein Zugriff auf den Secret Service. Prüfe die D-Bus-Sitzung und entsperre deinen Schlüsselbund.";
const MISSING: &str = "Für den Schlüsselbund fehlt /usr/bin/secret-tool. Installiere das Paket deiner Distribution für secret-tool.";

fn tool() -> Result<Command, String> {
    // libsecret selects a file portal inside Flatpak even with SECRET_BACKEND set.
    if std::path::Path::new("/.flatpak-info").exists() {
        return Err("Bitte verwende die native Linux-Version für den Secret Service.".into());
    }
    let mut cmd = Command::new("/usr/bin/secret-tool");
    cmd.env_clear();
    for name in ["DBUS_SESSION_BUS_ADDRESS", "XDG_RUNTIME_DIR"] {
        if let Some(value) = std::env::var_os(name) {
            cmd.env(name, value);
        }
    }
    Ok(cmd)
}

const TIMEOUT: Duration = Duration::from_secs(45);

fn run(
    action: &str,
    service: &str,
    key: Option<&[u8]>,
) -> Result<Option<Zeroizing<Vec<u8>>>, String> {
    let mut command = tool()?;
    // Some posix_spawn implementations return a child with exit code 127
    // instead of ENOENT. Only report a missing tool for a missing path.
    if matches!(
        std::path::Path::new(command.get_program()).try_exists(),
        Ok(false)
    ) {
        return Err(MISSING.into());
    }
    command.env("SECRET_BACKEND", "service").arg(action);
    let account = crate::vault::account(service);
    if key.is_some() {
        command.arg(format!("--label=Whisperless {account}"));
    }
    let mut child = command
        .args(["service", service, "account", account])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .map_err(|error| match error.kind() {
            ErrorKind::NotFound => MISSING,
            _ => UNAVAILABLE,
        })?;
    // A pipe stores every byte through EOF, including any trailing newline.
    let mut stdin = child.stdin.take().expect("piped stdin");
    let written = stdin.write_all(key.unwrap_or_default());
    drop(stdin);
    let start = Instant::now();
    let status = loop {
        match child.try_wait() {
            Ok(Some(status)) => break status,
            Ok(None) if written.is_ok() && start.elapsed() < TIMEOUT => {
                thread::sleep(Duration::from_millis(10));
            }
            _ => {
                let _ = child.kill();
                let _ = child.wait();
                return Err(UNAVAILABLE.into());
            }
        }
    };
    if written.is_err() {
        return Err(UNAVAILABLE.into());
    }
    // A valid response fits into a single pipe. Bound even malformed output,
    // avoid reallocating secret bytes and never forward tool diagnostics.
    let mut bytes = Zeroizing::new(Vec::with_capacity(MAX_KEY_BYTES + 1));
    child
        .stdout
        .take()
        .expect("piped stdout")
        .take((MAX_KEY_BYTES + 1) as u64)
        .read_to_end(&mut bytes)
        .map_err(|_| UNAVAILABLE)?;
    if status.success() {
        return Ok(Some(bytes));
    }
    let mut diagnostic = Zeroizing::new([0u8; 1]);
    let has_error = child
        .stderr
        .take()
        .expect("piped stderr")
        .read(&mut *diagnostic)
        .map_err(|_| UNAVAILABLE)?
        != 0;
    // libsecret 0.21.8.2 returns a silent 1 for no accessible match (including
    // an unlock dialog that was dismissed). A failed clear is never success.
    if status.code() == Some(1) && !has_error && bytes.is_empty() {
        match action {
            "lookup" => return Ok(None),
            "clear" => {
                return Err("Kein entsperrter Eintrag gefunden. Löschen nicht bestätigt.".into());
            }
            _ => {}
        }
    }
    Err(UNAVAILABLE.into())
}

pub(super) fn get(service: &str) -> Result<Option<Zeroizing<Vec<u8>>>, String> {
    run("lookup", service, None)
}

pub(super) fn save(service: &str, key: &[u8]) -> Result<(), String> {
    run("store", service, Some(key)).map(|_| ())
}

pub(super) fn erase(service: &str) -> Result<(), String> {
    run("clear", service, None).map(|_| ())
}
