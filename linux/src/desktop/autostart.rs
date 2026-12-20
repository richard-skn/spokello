use crate::Result;
use std::{
    env,
    fs::{self, DirBuilder, OpenOptions},
    io::{ErrorKind, Read, Write},
    os::unix::fs::{DirBuilderExt, MetadataExt, OpenOptionsExt},
    path::{Path, PathBuf},
};

const FILE: &str = "app.whisperless.Background.desktop";
const CONTENT: &[u8] = b"[Desktop Entry]\nType=Application\nName=Spokello\nTryExec=/usr/bin/whisperless-gtk\nExec=/usr/bin/whisperless-gtk --background\nTerminal=false\n";
// Only the exact earlier launcher is ours. Preserve edited entries and disabled overrides.
const LEGACY: &[u8] = b"[Desktop Entry]\nType=Application\nName=Whisperless\nTryExec=/usr/bin/whisperless-gtk\nExec=/usr/bin/whisperless-gtk --background\nTerminal=false\n";
const FAILED: &str = "Autostart nicht geändert. Prüfe die Rechte in deinem Autostart-Ordner.";
const FOREIGN: &str =
    "Die bestehende Autostart-Datei ist fremd oder verändert und bleibt erhalten.";

fn directory() -> Result<PathBuf> {
    env::var_os("XDG_CONFIG_HOME")
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
        .or_else(|| {
            env::var_os("HOME")
                .map(PathBuf::from)
                .filter(|p| p.is_absolute())
                .map(|p| p.join(".config"))
        })
        .map(|p| p.join("autostart"))
        .ok_or_else(|| FAILED.into())
}

fn own(path: &Path) -> Result<bool> {
    let file = match OpenOptions::new()
        .read(true)
        .custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK)
        .open(path)
    {
        Ok(file) => file,
        Err(e) if e.kind() == ErrorKind::NotFound => return Ok(false),
        Err(_) => return Err(FOREIGN.into()),
    };
    let meta = file.metadata().map_err(|_| FOREIGN)?;
    // SAFETY: geteuid takes no pointers and does not mutate the process.
    if !meta.is_file()
        || meta.uid() != unsafe { libc::geteuid() }
        || meta.mode() & 0o022 != 0
        || meta.nlink() != 1
        || ![CONTENT.len() as u64, LEGACY.len() as u64].contains(&meta.len())
    {
        return Err(FOREIGN.into());
    }
    let mut buf = Vec::new();
    file.take(meta.len() + 1)
        .read_to_end(&mut buf)
        .map_err(|_| FOREIGN)?;
    if buf != CONTENT && buf != LEGACY {
        return Err(FOREIGN.into());
    }
    Ok(true)
}

fn update(dir: &Path, enabled: bool) -> Result<()> {
    if enabled {
        DirBuilder::new()
            .recursive(true)
            .mode(0o700)
            .create(dir)
            .map_err(|_| FAILED)?;
    }
    let path = dir.join(FILE);
    let current = own(&path)?;
    if current == enabled {
        return Ok(());
    }
    let meta = dir.symlink_metadata().map_err(|_| FAILED)?;
    // SAFETY: see own(). Never change a shared or symlinked autostart directory.
    if !meta.is_dir() || meta.uid() != unsafe { libc::geteuid() } || meta.mode() & 0o022 != 0 {
        return Err(FAILED.into());
    }
    if !enabled {
        return fs::remove_file(path).map_err(|_| FAILED.into());
    }
    let tmp = dir.join(format!(".{FILE}.{}", std::process::id()));
    let mut file = OpenOptions::new()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(&tmp)
        .map_err(|_| FAILED)?;
    // Linking a fully written file never replaces an existing entry, even across a race.
    let result = file
        .write_all(CONTENT)
        .and_then(|_| file.sync_all())
        .and_then(|_| fs::hard_link(&tmp, path));
    let _ = fs::remove_file(tmp);
    result.map_err(|_| FAILED.into())
}

pub fn autostart_enabled() -> bool {
    directory()
        .and_then(|d| own(&d.join(FILE)))
        .unwrap_or(false)
}

pub fn set_autostart(enabled: bool) -> Result<()> {
    update(&directory()?, enabled)
}
