//! Engine::open already runs retention. Refuse an unknown database before opening it.
use crate::{Engine, Result};
use serde_json::{Value, json};
use std::{
    fs::{DirBuilder, File, OpenOptions},
    io::{Read, Write},
    os::unix::fs::{DirBuilderExt, MetadataExt, OpenOptionsExt},
    path::Path,
};

const UNSAFE: &str = "Die Bibliothek ist keine eindeutig zugeordnete Linux-Ablage. Bitte wähle ein eigenes XDG_DATA_HOME.";

pub fn private_directory(path: &Path) -> Result<File> {
    let file = OpenOptions::new()
        .read(true)
        .custom_flags(libc::O_DIRECTORY | libc::O_NOFOLLOW)
        .open(path)
        .map_err(|_| "Kein privates Datenverzeichnis.")?;
    let meta = file
        .metadata()
        .map_err(|_| "Kein privates Datenverzeichnis.")?;
    // SAFETY: geteuid has no arguments and returns the effective user ID.
    if meta.uid() != unsafe { libc::geteuid() } || meta.mode() & 0o7777 != 0o700 {
        return Err("Kein privates Datenverzeichnis.".into());
    }
    Ok(file)
}

pub fn open(path: &Path) -> Result<Engine> {
    open_library(path, true)
}

pub fn open_library(path: &Path, cli: bool) -> Result<Engine> {
    let dir = path.parent().ok_or(UNSAFE)?;
    DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(dir)
        .map_err(|_| UNSAFE)?;
    let guard = private_directory(dir).map_err(|_| UNSAFE)?;
    guard
        .try_lock()
        .map_err(|_| "Die Bibliothek wird gerade geöffnet. Bitte erneut versuchen.")?;
    let tag = dir.join(".arch-library");
    let fresh = !path.try_exists().map_err(|_| UNSAFE)?;
    let mut secure = OpenOptions::new();
    secure
        .read(true)
        .mode(0o600)
        .custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK);
    if fresh {
        for suffix in [
            ".arch-library",
            "library.sqlite3-journal",
            "library.sqlite3-wal",
            "library.sqlite3-shm",
        ] {
            if dir.join(suffix).symlink_metadata().is_ok() {
                return Err(UNSAFE.into());
            }
        }
    }
    let file = secure
        .clone()
        .write(fresh)
        .create_new(fresh)
        .open(path)
        .map_err(|_| UNSAFE)?;
    let meta = file.metadata().map_err(|_| UNSAFE)?;
    if !meta.is_file()
        || meta.nlink() != 1
        || meta.uid() != guard.metadata().map_err(|_| UNSAFE)?.uid()
    {
        return Err(UNSAFE.into());
    }
    let identity = format!("whisperless-arch-v1 {}\n", meta.ino());
    if !fresh {
        let owner = secure.open(&tag).map_err(|_| UNSAFE)?;
        let info = owner.metadata().map_err(|_| UNSAFE)?;
        if !info.is_file() || info.uid() != meta.uid() || info.nlink() != 1 {
            return Err(UNSAFE.into());
        }
        let mut marker = String::new();
        owner
            .take(64)
            .read_to_string(&mut marker)
            .map_err(|_| UNSAFE)?;
        if marker != identity {
            return Err(UNSAFE.into());
        }
    }
    let engine = Engine::open(path)?;
    let settings = if fresh {
        let settings = engine.call(
            "setSettings",
            json!({"historyDays":0,"learning":false,"audioMode":"off","stats":true}),
        )?;
        secure
            .create_new(true)
            .write(true)
            .open(tag)
            .and_then(|mut f| f.write_all(identity.as_bytes()))
            .map_err(|_| UNSAFE)?;
        settings
    } else {
        engine.call("settings", Value::Null)?
    };
    // The desktop explicitly exposes storage preferences. CLI flags alone cannot grant them.
    if cli
        && (settings["historyDays"] != 0
            || settings["learning"] != false
            || settings["audioMode"] != "off"
            || settings["stats"] != true
            || engine.call("history", json!({"limit":1}))? != json!([]))
    {
        return Err(UNSAFE.into());
    }
    Ok(engine)
}
