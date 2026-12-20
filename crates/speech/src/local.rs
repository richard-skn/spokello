//! Local Whisper. Only a previously verified model path, a language and an anonymous
//! audio pipe cross this process boundary. No shell, API key, or network fallback.
use super::{Cancellation, EMPTY, MAX_RESPONSE, MAX_SAMPLES, TOO_LONG, http};
#[cfg(unix)]
use socket2::{Domain, Socket, Type};
use std::io::{Read, Write};
#[cfg(unix)]
use std::os::{fd::OwnedFd, unix::net::UnixStream};
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::thread;
use std::time::{Duration, Instant};
use zeroize::Zeroizing;

#[cfg(windows)]
mod windows;

const UNAVAILABLE: &str = "Die lokale Whisper-Laufzeit ist nicht verfügbar.";
const FAILED: &str = "Die lokale Spracherkennung ist fehlgeschlagen. Prüfe das Whisper-Modell.";
const DEADLINE: Duration = Duration::from_secs(15 * 60);

#[cfg(unix)]
fn executable(path: &Path) -> bool {
    use std::os::unix::fs::PermissionsExt;
    path.metadata()
        .is_ok_and(|m| m.is_file() && m.permissions().mode() & 0o111 != 0)
}

fn runtime_path() -> Option<PathBuf> {
    #[cfg(target_os = "macos")]
    {
        let app = std::env::current_exe().ok()?;
        let bin = app.parent()?;
        if !bin.ends_with("Contents/MacOS") {
            return None;
        }
        let helpers = bin.parent()?.join("Helpers");
        let cli = helpers.join("whisper-cli");
        (!helpers.is_symlink() && !cli.is_symlink() && executable(&cli)).then_some(cli)
    }
    #[cfg(target_os = "linux")]
    {
        use std::os::unix::fs::MetadataExt;
        // Never search PATH or accept a user-writable executable / parent directory.
        [
            "/usr/lib/whisperless/whisper-cli",
            "/usr/bin/whisper-cli",
            "/usr/local/bin/whisper-cli",
        ]
        .into_iter()
        .filter_map(|path| Path::new(path).canonicalize().ok())
        .find(|path| {
            executable(path)
                && path.ancestors().all(|part| {
                    part.symlink_metadata()
                        .is_ok_and(|m| !m.is_symlink() && m.uid() == 0 && m.mode() & 0o022 == 0)
                })
        })
    }
    #[cfg(windows)]
    {
        windows::runtime(&std::env::current_exe().ok()?)
    }
    #[cfg(not(any(target_os = "macos", target_os = "linux", windows)))]
    None
}

/// Only checks the executable. Availability of a verified model is a separate condition.
pub fn local_runtime_available() -> bool {
    runtime_path().is_some()
}

// whisper.cpp/src/whisper.cpp, g_lang
const LANGUAGES: &str = "en zh de es ru ko fr ja pt tr pl ca nl ar sv it id hi fi vi he uk el ms cs \
         ro da hu ta no th ur hr bg lt la mi ml cy sk te fa lv bn sr az sl kn et mk \
         br eu is hy ne mn bs kk sq sw gl mr pa si km sn yo so af oc ka be tg sd gu \
         am yi lo uz fo ht ps tk nn mt sa lb my bo tl mg as tt haw ln ha ba jw su yue";

/// Current whisper.cpp language set plus the input aliases accepted by the CLI bridge.
pub fn local_language_codes() -> impl Iterator<Item = &'static str> {
    LANGUAGES
        .split_ascii_whitespace()
        .chain(["zh-cn", "zh-tw", "zh-hk", "jv"])
}

/// whisper-cli accepts one language. With several choices, let the model detect it.
/// v1.9.6 exits successfully even for unknown language names, so reject those locally.
fn language(languages: &[String]) -> Result<String, String> {
    let mut selected = String::new();
    for code in languages {
        let code = code.trim().to_ascii_lowercase();
        let code =
            match code.as_str() {
                "" | "auto" => continue,
                "zh-cn" | "zh-hk" | "zh-tw" => "zh",
                "jv" => "jw",
                code if LANGUAGES.split_ascii_whitespace().any(|lang| lang == code) => code,
                _ => return Err(
                    "Lokales Whisper kennt diese Sprache nicht. Wähle die automatische Erkennung."
                        .into(),
                ),
            };
        if selected.is_empty() {
            selected.push_str(code);
        } else if selected != code {
            selected = "auto".into();
        }
    }
    Ok(if selected.is_empty() {
        "auto".into()
    } else {
        selected
    })
}

// Kill and reap before the scoped I/O workers join, including on any early error.
// Killing the CLI also unblocks a writer stuck while the model is loading.
struct Running(Child);

impl Drop for Running {
    fn drop(&mut self) {
        let _ = self.0.kill();
        let _ = self.0.wait();
    }
}

/// A single-use CLI. It receives no audio until transcribe is called. Dropping an
/// unused instance kills and reaps it, including on cancellation or a failed check.
pub struct PreparedLocal {
    child: Running,
    timed: bool,
    #[cfg(unix)]
    stdin: UnixStream,
    #[cfg(not(unix))]
    stdin: std::process::ChildStdin,
    #[cfg(windows)]
    _model: (std::fs::File, std::fs::File),
    #[cfg(windows)]
    _cli: (std::fs::File, std::fs::File),
}

fn check_samples(pcm: &[i16]) -> Result<(), String> {
    if pcm.len() > MAX_SAMPLES {
        return Err(TOO_LONG.into());
    }
    if pcm.iter().all(|&sample| sample == 0) {
        return Err(EMPTY.into());
    }
    Ok(())
}

/// Run the local CLI on a worker thread with an absolute, caller-verified GGML model.
pub fn transcribe_local(
    cancel: &Cancellation,
    model: &Path,
    languages: &[String],
    pcm: &[i16],
) -> Result<String, String> {
    cancel.check()?;
    check_samples(pcm)?;
    PreparedLocal::start(cancel, model, languages, pcm.len())?.finish(cancel, pcm)
}

impl PreparedLocal {
    // In whisper.cpp 1.9.6 --no-timestamps also changes decoding: the
    // cursor advances by a full 30 s even if speech in that window was missed.
    pub const WINDOW: usize = 30 * super::RATE;

    /// The caller verifies the model before starting and before delivering audio.
    pub fn start(
        cancel: &Cancellation,
        model: &Path,
        languages: &[String],
        samples: usize,
    ) -> Result<Self, String> {
        cancel.check()?;
        let cli = runtime_path().ok_or(UNAVAILABLE)?;
        #[cfg(not(windows))]
        if !model.is_absolute()
            || !model
                .symlink_metadata()
                .is_ok_and(|m| m.is_file() && m.len() > 0)
        {
            return Err("Das lokale Whisper-Modell fehlt oder ist nicht lesbar.".into());
        }
        // Keep the checked files open without write or delete sharing until the helper exits.
        #[cfg(windows)]
        let _model = windows::regular_file(model)
            .ok_or("Das lokale Whisper-Modell fehlt oder ist nicht lesbar.")?;
        #[cfg(windows)]
        let _cli = windows::regular_file(&cli).ok_or(UNAVAILABLE)?;
        let mut command = Command::new(cli);
        command
            .arg("--model")
            .arg(model)
            .arg("--language")
            .arg(language(languages)?)
            .arg("--no-prints");
        let timed = samples >= Self::WINDOW;
        if !timed {
            command.arg("--no-timestamps");
        }
        // With stdin and no explicit output base, 1.9.x disables its stdout callback.
        // Select the callback without enabling any file writer (even with an older CLI).
        command.args([
            "--output-file",
            if cfg!(windows) { "NUL" } else { "/dev/null" },
            "--file",
            "-",
        ]);
        // A Swift host can retain the default SIGPIPE disposition. Socket::pair sets
        // SO_NOSIGPIPE on Apple, and UnixStream writes use MSG_NOSIGNAL on Linux.
        // Never change process-wide signal handlers when canceling one dictation.
        #[cfg(unix)]
        let stdin = {
            let (write, read) =
                Socket::pair(Domain::UNIX, Type::STREAM, None).map_err(|_| FAILED)?;
            command.stdin(OwnedFd::from(read));
            UnixStream::from(OwnedFd::from(write))
        };
        #[cfg(not(unix))]
        command.stdin(Stdio::piped());
        command.env_clear();
        #[cfg(windows)]
        {
            use std::os::windows::process::CommandExt;
            use windows_sys::Win32::System::Threading::CREATE_NO_WINDOW;
            let folder = Path::new(command.get_program())
                .parent()
                .ok_or(UNAVAILABLE)?
                .to_owned();
            command.current_dir(folder).creation_flags(CREATE_NO_WINDOW);
            if let Some(root) = std::env::var_os("SystemRoot") {
                command.env("SystemRoot", root);
            }
        }
        #[cfg(not(windows))]
        command.current_dir("/");
        let child = Running(
            command
                .stdout(Stdio::piped())
                .stderr(Stdio::null())
                .spawn()
                .map_err(|_| UNAVAILABLE)?,
        );
        // Command still owns the child's read endpoint after spawning.
        drop(command);
        #[cfg(not(unix))]
        let mut child = child;
        #[cfg(not(unix))]
        let stdin = child.0.stdin.take().ok_or(FAILED)?;

        Ok(Self {
            child,
            timed,
            stdin,
            #[cfg(windows)]
            _model,
            #[cfg(windows)]
            _cli,
        })
    }

    /// A helper that exited before receiving any input can be replaced safely.
    pub fn waiting(&mut self) -> bool {
        matches!(self.child.0.try_wait(), Ok(None))
    }

    pub fn transcribe(self, cancel: &Cancellation, pcm: &[i16]) -> Result<String, String> {
        cancel.check()?;
        check_samples(pcm)?;
        self.finish(cancel, pcm)
    }

    fn finish(self, cancel: &Cancellation, pcm: &[i16]) -> Result<String, String> {
        let audio = Zeroizing::new(http::wav(pcm));
        let input = &audio[..];
        let failed = AtomicBool::new(false);
        let output = thread::scope(|scope| {
            // Take ownership inside the scope so an early error kills the process
            // before the scoped workers are joined, even with backpressure.
            let mut child = self.child;
            let mut stdin = self.stdin;
            cancel.check()?;
            let start = Instant::now();
            let stdout = child.0.stdout.take().ok_or(FAILED)?;
            let failure = &failed;
            let writer = thread::Builder::new()
                .spawn_scoped(scope, move || {
                    if stdin.write_all(input).is_err() {
                        failure.store(true, Ordering::Relaxed);
                    }
                })
                .map_err(|_| FAILED)?;
            let reader = thread::Builder::new()
                .spawn_scoped(scope, move || {
                    let mut output = Zeroizing::new(Vec::new());
                    if stdout
                        .take(MAX_RESPONSE as u64 + 1)
                        .read_to_end(&mut output)
                        .is_err()
                        || output.len() > MAX_RESPONSE
                    {
                        failure.store(true, Ordering::Relaxed);
                    }
                    output
                })
                .map_err(|_| FAILED)?;
            loop {
                cancel.check()?;
                if failed.load(Ordering::Relaxed) {
                    return Err(FAILED.to_owned());
                }
                if let Some(status) = child.0.try_wait().map_err(|_| FAILED)? {
                    if !status.success() {
                        return Err(FAILED.to_owned());
                    }
                    break;
                }
                if start.elapsed() >= DEADLINE {
                    return Err("Die lokale Spracherkennung hat zu lange gedauert.".to_owned());
                }
                thread::sleep(Duration::from_millis(15));
            }
            writer.join().map_err(|_| FAILED)?;
            reader.join().map_err(|_| FAILED.to_owned())
        })?;
        cancel.check()?;
        if failed.load(Ordering::Relaxed) {
            return Err(FAILED.into());
        }
        let raw = std::str::from_utf8(&output).map_err(|_| FAILED)?;
        let segments;
        let text = if self.timed {
            segments = Zeroizing::new(join_segments(raw)?);
            segments.trim()
        } else {
            raw.trim()
        };
        if text.split_whitespace().all(|part| part == "[BLANK_AUDIO]") {
            return Err(EMPTY.into());
        }
        if text
            .chars()
            .any(|c| c.is_control() && !matches!(c, '\n' | '\r' | '\t'))
        {
            return Err(FAILED.into());
        }
        Ok(text.to_owned())
    }
}

/// Only strip the CLI's own prefix. Preserve the words, punctuation, and
/// spaces from each segment, including spoken brackets and clock times.
fn join_segments(raw: &str) -> Result<String, &'static str> {
    const PREFIX: &[u8] = b"[00:00:00.000 --> 00:00:00.000]  ";
    let mut joined = String::new();
    for line in raw.lines().filter(|line| !line.is_empty()) {
        let (prefix, text) = line.split_at_checked(PREFIX.len()).ok_or(FAILED)?;
        if !prefix.bytes().zip(PREFIX).all(|(b, &p)| {
            if p == b'0' {
                b.is_ascii_digit()
            } else {
                b == p
            }
        }) {
            return Err(FAILED);
        }
        joined.push_str(text);
    }
    Ok(joined)
}
