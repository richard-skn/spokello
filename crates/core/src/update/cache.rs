use super::{Asset, INVALID, MAX_RECORD, Manifest, Platform, Result, STORAGE, current};
use p256::ecdsa::VerifyingKey;
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::{
    env,
    fs::{self, File, OpenOptions},
    io::{ErrorKind, Read, Seek, Write},
    path::{Path, PathBuf},
};
#[cfg(unix)]
use std::{
    fs::DirBuilder,
    os::unix::fs::{DirBuilderExt, MetadataExt, OpenOptionsExt},
    path::Component,
};
#[cfg(windows)]
use {
    std::os::windows::fs::OpenOptionsExt,
    whisperless_library::windows::{file_info, open_directory},
    windows_sys::Win32::Storage::FileSystem::FILE_FLAG_OPEN_REPARSE_POINT,
};

const RECORD: &str = ".whisperless-update-v1";
const PART: &str = ".whisperless-update-v1.part";
const BUSY: &str = "Eine Update-Prüfung läuft bereits.";

pub(super) struct Cache {
    pub platform: Platform,
    path: PathBuf,
    guard: File,
    #[cfg(windows)]
    _directory: File,
}

impl Drop for Cache {
    fn drop(&mut self) {
        // A concurrent child process can briefly inherit a handle across fork.
        // Release the lock at the end of this operation, before the last handle closes.
        let _ = self.guard.unlock();
    }
}

fn location() -> Result<PathBuf> {
    fn absolute(name: &str) -> Option<PathBuf> {
        env::var_os(name)
            .map(PathBuf::from)
            .filter(|p| p.is_absolute())
    }
    #[cfg(target_os = "macos")]
    let path = absolute("HOME")
        .ok_or(STORAGE)?
        .join("Library/Caches/app.whisperless.macos");
    #[cfg(target_os = "linux")]
    let path = absolute("XDG_CACHE_HOME")
        .or_else(|| absolute("HOME").map(|p| p.join(".cache")))
        .ok_or(STORAGE)?
        .join("whisperless");
    #[cfg(windows)]
    let path = absolute("LOCALAPPDATA").ok_or(STORAGE)?.join("Whisperless");
    Ok(path.join("Updates"))
}

#[cfg(windows)]
fn directory(path: &Path, create: bool) -> Result<Option<File>> {
    let _parent = if create {
        Some(open_directory(path.parent().ok_or(STORAGE)?, true).map_err(|_| STORAGE)?)
    } else {
        None
    };
    match open_directory(path, create) {
        Ok(folder) => Ok(Some(folder)),
        Err(e) if !create && e.kind() == ErrorKind::NotFound => Ok(None),
        Err(_) => Err(STORAGE),
    }
}

#[cfg(unix)]
fn directory(path: &Path, create: bool) -> Result<Option<File>> {
    if !path.is_absolute() || path.components().any(|c| c == Component::ParentDir) {
        return Err(STORAGE);
    }
    for parent in path.ancestors().collect::<Vec<_>>().into_iter().rev() {
        let meta = match parent.symlink_metadata() {
            Ok(meta) => meta,
            Err(e) if e.kind() == ErrorKind::NotFound => {
                if !create {
                    return Ok(None);
                }
                DirBuilder::new()
                    .mode(0o700)
                    .create(parent)
                    .map_err(|_| STORAGE)?;
                parent.symlink_metadata().map_err(|_| STORAGE)?
            }
            Err(_) => return Err(STORAGE),
        };
        // SAFETY: geteuid takes no arguments.
        let user = unsafe { libc::geteuid() };
        if !meta.is_dir()
            || (meta.uid() != user && meta.uid() != 0)
            || (meta.mode() & 0o022 != 0 && meta.mode() & 0o1000 == 0)
            || (parent == path && (meta.uid() != user || meta.mode() & 0o7777 != 0o700))
        {
            return Err(STORAGE);
        }
    }
    let folder = options()
        .custom_flags(libc::O_DIRECTORY | NOFOLLOW)
        .open(path)
        .map_err(|_| STORAGE)?;
    let meta = folder.metadata().map_err(|_| STORAGE)?;
    // SAFETY: geteuid takes no arguments.
    if meta.uid() != unsafe { libc::geteuid() } || meta.mode() & 0o7777 != 0o700 {
        return Err(STORAGE);
    }
    Ok(Some(folder))
}

#[cfg(target_os = "macos")]
const NOFOLLOW: i32 = libc::O_NOFOLLOW_ANY;
#[cfg(target_os = "linux")]
const NOFOLLOW: i32 = libc::O_NOFOLLOW;

fn options() -> OpenOptions {
    let mut opts = OpenOptions::new();
    opts.read(true);
    #[cfg(unix)]
    opts.mode(0o600).custom_flags(NOFOLLOW | libc::O_NONBLOCK);
    #[cfg(windows)]
    opts.custom_flags(FILE_FLAG_OPEN_REPARSE_POINT);
    opts
}

// Check the open handle, not just a prior metadata lookup by path.
fn identity(file: &File) -> Result<(u64, u64)> {
    #[cfg(unix)]
    {
        let meta = file.metadata().map_err(|_| STORAGE)?;
        // SAFETY: geteuid takes no arguments.
        if !meta.is_file()
            || meta.nlink() != 1
            || meta.uid() != unsafe { libc::geteuid() }
            || meta.mode() & 0o7777 != 0o600
        {
            return Err(STORAGE);
        }
        Ok((meta.dev(), meta.ino()))
    }
    #[cfg(windows)]
    {
        let info = file_info(file).map_err(|_| STORAGE)?;
        if info.nNumberOfLinks != 1 {
            return Err(STORAGE);
        }
        Ok((
            u64::from(info.dwVolumeSerialNumber),
            (u64::from(info.nFileIndexHigh) << 32) | u64::from(info.nFileIndexLow),
        ))
    }
}

fn existing(path: &Path) -> Result<Option<File>> {
    match path.symlink_metadata() {
        Err(e) if e.kind() == ErrorKind::NotFound => return Ok(None),
        Ok(m) if m.is_file() => {}
        _ => return Err(STORAGE),
    }
    let file = options().open(path).map_err(|_| STORAGE)?;
    identity(&file)?;
    Ok(Some(file))
}

fn same(file: &File, path: &Path) -> Result<()> {
    check_identity(identity(file)?, path)
}

fn check_identity(expected: (u64, u64), path: &Path) -> Result<()> {
    let other = existing(path)?.ok_or(STORAGE)?;
    if expected != identity(&other)? {
        return Err(STORAGE);
    }
    Ok(())
}

fn verify(file: &mut File, asset: &Asset) -> Result<()> {
    if file.metadata().map_err(|_| STORAGE)?.len() != asset.size {
        return Err(INVALID);
    }
    file.rewind().map_err(|_| STORAGE)?;
    let mut hash = Sha256::new();
    let mut buffer = [0; 64 * 1024];
    let mut length = 0;
    loop {
        let n = file.read(&mut buffer).map_err(|_| STORAGE)?;
        if n == 0 {
            break;
        }
        length += n as u64;
        if length > asset.size {
            return Err(INVALID);
        }
        hash.update(&buffer[..n]);
    }
    let hex = hash
        .finalize()
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect::<String>();
    if length != asset.size || hex != asset.sha256 {
        return Err(INVALID);
    }
    Ok(())
}

impl Cache {
    pub fn open(create: bool) -> Result<Option<Self>> {
        Self::at(location()?, create, Platform::local()?)
    }

    pub fn at(path: PathBuf, create: bool, platform: Platform) -> Result<Option<Self>> {
        let Some(folder) = directory(&path, create)? else {
            return Ok(None);
        };
        #[cfg(unix)]
        let guard = folder;
        #[cfg(windows)]
        let guard = {
            let file = options()
                .write(true)
                .create(true)
                .open(path.join(".whisperless-update.lock"))
                .map_err(|_| STORAGE)?;
            identity(&file)?;
            file
        };
        guard.try_lock().map_err(|_| BUSY)?;
        let cache = Self {
            platform,
            path,
            guard,
            #[cfg(windows)]
            _directory: folder,
        };
        let partial = cache.path.join(PART);
        if let Some(file) = existing(&partial)? {
            same(&file, &partial)?;
            fs::remove_file(partial).map_err(|_| STORAGE)?;
        }
        Ok(Some(cache))
    }

    pub fn create_part(&self) -> Result<Part> {
        Part::create(self.path.join(PART))
    }

    // One atomically replaced record holds the DER length, DER and the untouched JSON.
    fn record(&self) -> Result<Option<Vec<u8>>> {
        let path = self.path.join(RECORD);
        let Some(file) = existing(&path)? else {
            return Ok(None);
        };
        let mut bytes = Vec::new();
        (&file)
            .take(MAX_RECORD + 1)
            .read_to_end(&mut bytes)
            .map_err(|_| STORAGE)?;
        same(&file, &path)?;
        Ok(Some(bytes))
    }

    pub fn manifest(&self, key: &VerifyingKey) -> Result<Option<Manifest>> {
        self.record()?
            .map(|bytes| Manifest::from_record(key, &bytes, self.platform))
            .transpose()
    }

    fn checked(&self, asset: &Asset) -> Result<Option<File>> {
        let path = self.path.join(&asset.name);
        let Some(mut file) = existing(&path)? else {
            return Ok(None);
        };
        verify(&mut file, asset)?;
        same(&file, &path)?;
        Ok(Some(file))
    }

    // Only the online path uses this, after authenticating a fresh manifest.
    // A damaged record must never count as an installation receipt. Replace it
    // atomically only once the complete new package is in place.
    pub fn previous(&self, key: &VerifyingKey) -> Result<Option<Manifest>> {
        match self.manifest(key) {
            Err(INVALID) => Ok(None),
            result => result,
        }
    }

    pub fn verified(&self, asset: &Asset, previous: Option<&Manifest>) -> Result<bool> {
        let path = self.path.join(&asset.name);
        let Some(mut file) = existing(&path)? else {
            return Ok(false);
        };
        let result = verify(&mut file, asset);
        same(&file, &path)?;
        match result {
            Ok(()) => Ok(true),
            // Only a previously authenticated receipt for these exact bytes permits
            // replacing a damaged package. A name collision alone is never enough.
            Err(INVALID) if previous.is_some_and(|old| &old.asset == asset) => {
                fs::remove_file(path).map_err(|_| STORAGE)?;
                Ok(false)
            }
            Err(error) => Err(error),
        }
    }

    fn discard(&self, asset: &Asset) {
        // Only remove an exact previously signed package, never enumerate the directory.
        if let Ok(Some(_file)) = self.checked(asset) {
            let _ = fs::remove_file(self.path.join(&asset.name));
        }
    }

    pub fn remove_installed(&self, key: &VerifyingKey) -> Result<()> {
        if let Some(signed) = self.manifest(key)?
            && !signed.newer()?
        {
            self.discard(&signed.asset);
            fs::remove_file(self.path.join(RECORD)).map_err(|_| STORAGE)?;
        }
        Ok(())
    }

    pub fn publish(
        &self,
        key: &VerifyingKey,
        raw: &[u8],
        sig: &[u8],
        old: Option<&Manifest>,
        asset: &Asset,
    ) -> Result<()> {
        let mut part = self.create_part()?;
        for bytes in [&[sig.len() as u8][..], sig, raw] {
            part.file.write_all(bytes).map_err(|_| STORAGE)?;
        }
        // The previous record may have been replaced during the network transfer.
        if self.previous(key)?.as_ref() != old {
            return Err(STORAGE);
        }
        part.commit(RECORD)?;
        if let Some(old) = old
            && old.asset.name != asset.name
        {
            self.discard(&old.asset);
        }
        Ok(())
    }

    pub fn ready(&self, key: &VerifyingKey) -> Result<Option<(Value, Vec<u8>, File)>> {
        let Some(bytes) = self.record()? else {
            return Ok(None);
        };
        let signed = Manifest::from_record(key, &bytes, self.platform)?;
        if !signed.newer()? {
            self.remove_installed(key)?;
            return Ok(None);
        }
        signed.valid_now()?;
        let asset = &signed.asset;
        let mut file = self.checked(asset)?.ok_or(INVALID)?;
        file.rewind().map_err(|_| STORAGE)?;
        signed.valid_now()?;
        let path = self.path.join(&asset.name);
        let receipt = json!({"status":"ready", "version":signed.version, "build":signed.build,
            "path":path.to_str().ok_or(STORAGE)?, "sha256":asset.sha256});
        Ok(Some((receipt, bytes, file)))
    }

    pub fn receipt(&self, key: &VerifyingKey) -> Result<Value> {
        Ok(self
            .ready(key)?
            .map_or_else(current, |(receipt, _, _)| receipt))
    }
}

pub(super) struct Part {
    pub file: File,
    path: PathBuf,
}

impl Part {
    pub fn create(path: PathBuf) -> Result<Self> {
        let file = options()
            .write(true)
            .create_new(true)
            .open(&path)
            .map_err(|_| STORAGE)?;
        identity(&file)?;
        Ok(Self { file, path })
    }

    pub fn verify(&mut self, asset: &Asset) -> Result<()> {
        verify(&mut self.file, asset)?;
        same(&self.file, &self.path)
    }

    pub fn commit(self, name: &str) -> Result<()> {
        self.file.sync_all().map_err(|_| STORAGE)?;
        // Keep the handle open, but capture both identifiers before the rename.
        // Wine can lose the volume serial on the old handle after a rename.
        let original = identity(&self.file)?;
        check_identity(original, &self.path)?;
        let destination = self.path.with_file_name(name);
        if name != RECORD && existing(&destination)?.is_some() {
            return Err(STORAGE);
        }
        fs::rename(&self.path, &destination).map_err(|_| STORAGE)?;
        check_identity(original, &destination)
    }
}

impl Drop for Part {
    fn drop(&mut self) {
        if same(&self.file, &self.path).is_ok() {
            let _ = fs::remove_file(&self.path);
        }
    }
}
