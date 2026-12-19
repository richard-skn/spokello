//! No persistent daemon or PID files. Only the owner of the directory lock may bind the socket.
use crate::{Request, Result, Trigger};
use std::{
    env,
    fs::{self, DirBuilder, File, OpenOptions, TryLockError},
    io::{ErrorKind, Read, Write},
    net::Shutdown,
    os::unix::{
        fs::{DirBuilderExt, FileTypeExt, MetadataExt, OpenOptionsExt, PermissionsExt},
        net::{UnixListener, UnixStream},
    },
    path::{Path, PathBuf},
    thread,
    time::{Duration, Instant},
};

const RUNTIME: &str =
    "Ein privates XDG_RUNTIME_DIR deiner Sitzung mit Rechten 0700 ist erforderlich.";
const BUSY: &str = "Ein Diktat ist bereits aktiv.";
const SOCKET: &str = "Der lokale Steuerkanal ist nicht sicher verfügbar.";
const NO_ACK: &str = "Kein passendes aktives Diktat. Der Befehl wurde nicht bestätigt.";
pub const CANCEL_GUARD: &str =
    "Kein Abbruch bestätigt. Neue Diktate sind für zwei Sekunden gesperrt.";

pub struct Runtime {
    directory: File,
    socket: PathBuf,
}

impl Drop for Runtime {
    fn drop(&mut self) {
        // A concurrent fork can still hold this open file description until exec.
        // Do not delay the next hotkey until the last duplicate is closed.
        let _ = self.directory.unlock();
    }
}

pub struct Control {
    runtime: Runtime,
    socket: Option<UnixListener>,
    inode: u64,
    stop: String,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Event {
    Continue,
    Finish,
    Cancel,
}

pub fn private_directory(path: &Path) -> Result<File> {
    let file = OpenOptions::new()
        .read(true)
        .custom_flags(libc::O_DIRECTORY | libc::O_NOFOLLOW)
        .open(path)
        .map_err(|_| RUNTIME)?;
    let meta = file.metadata().map_err(|_| RUNTIME)?;
    // SAFETY: geteuid has no arguments and returns the effective user ID.
    if meta.uid() != unsafe { libc::geteuid() } || meta.mode() & 0o7777 != 0o700 {
        return Err(RUNTIME.into());
    }
    Ok(file)
}

impl Runtime {
    pub fn open() -> Result<Self> {
        let root = PathBuf::from(env::var_os("XDG_RUNTIME_DIR").ok_or(RUNTIME)?);
        Self::at(&root)
    }

    pub fn at(root: &Path) -> Result<Self> {
        if !root.is_absolute() {
            return Err(RUNTIME.into());
        }
        private_directory(root)?;
        let path = root.join("whisperless");
        if let Err(e) = DirBuilder::new().mode(0o700).create(&path)
            && e.kind() != ErrorKind::AlreadyExists
        {
            return Err(RUNTIME.into());
        }
        Ok(Self {
            directory: private_directory(&path)?,
            socket: path.join("control.sock"),
        })
    }

    pub fn busy(&self) -> Result<bool> {
        match self.directory.try_lock() {
            Ok(()) => Ok(false),
            Err(TryLockError::WouldBlock) => Ok(true),
            Err(_) => Err(SOCKET.into()),
        }
    }

    pub fn exclusive(self) -> Result<Self> {
        if self.busy()? {
            return Err("Eine Aufnahme oder Schlüsselaktion ist noch aktiv.".into());
        }
        Ok(self)
    }

    pub fn activity(&self) -> Result<&'static str> {
        Ok(if !self.busy()? {
            "Diktat inaktiv"
        } else if self.inode()?.is_some() {
            "Diktat aktiv"
        } else {
            "Schlüsselaktion oder Ausgabe aktiv"
        })
    }

    // The compositor can schedule release or cancel before the start process.
    fn stop_marker(&self, mode: &str, write: bool) -> Result<bool> {
        const TAG: &[u8] = b"whisperless-release-v1\n";
        if !matches!(mode, "raw" | "corrected" | "prompt" | "cancel") {
            return Err(SOCKET.into());
        }
        let path = self.socket.with_file_name(format!(".release-{mode}"));
        let mut recent = false;
        match OpenOptions::new()
            .read(true)
            .custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK)
            .open(&path)
        {
            Ok(file) => {
                let meta = file.metadata().map_err(|_| SOCKET)?;
                let mut bytes = Vec::new();
                if !meta.is_file()
                    || meta.nlink() != 1
                    || meta.mode() & 0o7777 != 0o600
                    || meta.uid() != self.directory.metadata().map_err(|_| SOCKET)?.uid()
                {
                    return Err(SOCKET.into());
                }
                file.take(64).read_to_end(&mut bytes).map_err(|_| SOCKET)?;
                if bytes != TAG {
                    return Err(SOCKET.into());
                }
                recent = meta
                    .modified()
                    .map_err(|_| SOCKET)?
                    .elapsed()
                    .unwrap_or_default()
                    < Duration::from_secs(2);
                // A release consumes one matching press. Cancel covers all delayed starts.
                if !recent || write || mode != "cancel" {
                    fs::remove_file(&path).map_err(|_| SOCKET)?;
                }
            }
            Err(e) if e.kind() == ErrorKind::NotFound => {}
            Err(_) => return Err(SOCKET.into()),
        }
        if write {
            OpenOptions::new()
                .write(true)
                .create_new(true)
                .mode(0o600)
                .open(path)
                .and_then(|mut file| file.write_all(TAG))
                .map_err(|_| SOCKET)?;
        }
        Ok(recent)
    }

    fn inode(&self) -> Result<Option<u64>> {
        let meta = match self.socket.symlink_metadata() {
            Ok(m) => m,
            Err(e) if e.kind() == ErrorKind::NotFound => return Ok(None),
            Err(_) => return Err(SOCKET.into()),
        };
        if !meta.file_type().is_socket()
            || meta.nlink() != 1
            || meta.mode() & 0o7777 != 0o600
            || meta.uid() != self.directory.metadata().map_err(|_| RUNTIME)?.uid()
        {
            return Err(SOCKET.into());
        }
        Ok(Some(meta.ino()))
    }

    pub fn meter(self) -> Result<Control> {
        self.exclusive()?.listen("cancel".into())
    }

    pub fn start(self, request: &Request) -> Result<Option<Control>> {
        if self.busy()? {
            match request.trigger {
                Trigger::Terminal => return Err(BUSY.into()),
                Trigger::Toggle => self.send(&format!("toggle {}", request.mode))?,
                Trigger::Press => {}
            }
            return Ok(None); // A repeated hold must never turn into a toggle.
        }
        if self.stop_marker("cancel", false)? {
            if request.trigger == Trigger::Terminal {
                return Err("Abbruch aktiv. Warte kurz vor dem nächsten Diktat.".into());
            }
            return Ok(None);
        }
        let stop = match request.trigger {
            Trigger::Terminal => "cancel".into(),
            Trigger::Toggle => format!("toggle {}", request.mode),
            Trigger::Press if self.stop_marker(&request.mode, false)? => return Ok(None),
            Trigger::Press => format!("release {}", request.mode),
        };
        self.listen(stop).map(Some)
    }

    fn listen(self, stop: String) -> Result<Control> {
        if let Some(inode) = self.inode()? {
            // Only take over a stale, same-user socket after a hard crash.
            if !matches!(UnixStream::connect(&self.socket), Err(e) if e.kind() == ErrorKind::ConnectionRefused)
                || self.inode()? != Some(inode)
            {
                return Err(BUSY.into());
            }
            fs::remove_file(&self.socket).map_err(|_| SOCKET)?;
        }
        let socket = UnixListener::bind(&self.socket).map_err(|_| SOCKET)?;
        fs::set_permissions(&self.socket, fs::Permissions::from_mode(0o600)).map_err(|_| SOCKET)?;
        let owner = Control {
            inode: self.inode()?.ok_or(SOCKET)?,
            runtime: self,
            stop,
            socket: Some(socket),
        };
        owner
            .socket
            .as_ref()
            .expect("bound")
            .set_nonblocking(true)
            .map_err(|_| SOCKET)?;
        Ok(owner)
    }

    pub fn send(&self, message: &str) -> Result<()> {
        let start = Instant::now();
        loop {
            let expired = start.elapsed() >= Duration::from_millis(250);
            if expired
                && (message == "cancel" || message.starts_with("release "))
                && !self.busy()?
            {
                self.inode()?;
                let mode = message.strip_prefix("release ").unwrap_or("cancel");
                self.stop_marker(mode, true)?;
                return Err(if message == "cancel" {
                    CANCEL_GUARD.into()
                } else {
                    "Kein aktives Diktat. Verspäteter Start für zwei Sekunden gesperrt.".into()
                });
            }
            // During bind the private socket may briefly have its initial umask.
            let inode = self.inode();
            if matches!(inode, Ok(Some(_))) {
                match UnixStream::connect(&self.socket) {
                    Ok(mut client) => {
                        let mut ack = [0u8];
                        client
                            .set_read_timeout(Some(Duration::from_secs(2)))
                            .and_then(|_| client.write_all(message.as_bytes()))
                            .and_then(|_| client.shutdown(Shutdown::Write))
                            .and_then(|_| client.read_exact(&mut ack))
                            .map_err(|_| NO_ACK)?;
                        return if ack == [1] {
                            Ok(())
                        } else {
                            Err(NO_ACK.into())
                        };
                    }
                    Err(e)
                        if matches!(
                            e.kind(),
                            ErrorKind::NotFound | ErrorKind::ConnectionRefused
                        ) => {}
                    Err(_) => return Err(SOCKET.into()),
                }
            }
            if expired {
                inode?;
                return Err(NO_ACK.into());
            }
            thread::sleep(Duration::from_millis(5));
        }
    }
}

impl Control {
    pub fn event(&self) -> Result<Event> {
        let Some(socket) = &self.socket else {
            return Ok(Event::Continue);
        };
        let mut result = Event::Continue;
        for _ in 0..32 {
            match socket.accept() {
                Ok((mut client, _)) => {
                    if client
                        .set_read_timeout(Some(Duration::from_millis(50)))
                        .is_err()
                    {
                        continue;
                    }
                    let mut buf = Vec::with_capacity(32);
                    if Read::by_ref(&mut client)
                        .take(32)
                        .read_to_end(&mut buf)
                        .is_err()
                    {
                        continue;
                    }
                    let action = match buf.as_slice() {
                        b"cancel" => Event::Cancel,
                        cmd if cmd == self.stop.as_bytes() => Event::Finish,
                        _ => Event::Continue,
                    };
                    let _ = client.write_all(&[u8::from(action != Event::Continue)]);
                    if action == Event::Cancel {
                        return Ok(action);
                    }
                    if action == Event::Finish {
                        result = action;
                    }
                }
                Err(e) if e.kind() == ErrorKind::WouldBlock => break,
                Err(_) => return Err(SOCKET.into()),
            }
        }
        Ok(result)
    }

    pub fn close(&mut self) {
        if self.socket.take().is_some() && self.runtime.inode() == Ok(Some(self.inode)) {
            let _ = fs::remove_file(&self.runtime.socket);
        }
    }
}

impl Drop for Control {
    fn drop(&mut self) {
        self.close();
    }
}
