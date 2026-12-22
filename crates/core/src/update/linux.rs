//! No caller-controlled path crosses the Polkit boundary. The privileged process
//! verifies the signed record and the complete package again in a private folder.
mod package;

use super::{
    Asset, Cache, INVALID, MAX_PACKAGE, MAX_RECORD, Manifest, Platform, Result, STORAGE, cache,
};
use p256::ecdsa::VerifyingKey;
use serde::Deserialize;
use serde_json::Value;
#[cfg(target_os = "linux")]
use std::process::{Command, Stdio};
use std::{
    fs::{self, DirBuilder, File},
    io::{self, Read, Write},
    os::unix::fs::{DirBuilderExt, MetadataExt},
    path::{Path, PathBuf},
};

#[cfg(target_os = "linux")]
const FLAG: &str = "--install-verified-linux-update";
#[cfg(target_os = "linux")]
const INSTALL: &str = "Der Paketmanager konnte das Update nicht bestätigen. Prüfe das installierte Paket und seine Abhängigkeiten.";
const HANDOFF: &str = "Die Update-Übergabe wurde abgebrochen. Prüfe die Freigabe durch Polkit.";

const MARKER: &str = "/usr/share/whisperless/package-format";
const BINARY: &str = "/usr/bin/whisperless-gtk";
const PACMAN: &str = "/usr/bin/pacman";
const DPKG: &str = "/usr/bin/dpkg";
const RPM: &str = "/usr/bin/rpm";
#[cfg(target_os = "linux")]
const PKEXEC: &str = "/usr/bin/pkexec";

#[derive(Clone, Copy, Debug, PartialEq)]
pub(super) enum Format {
    Arch,
    Deb,
    Rpm,
}

impl Format {
    fn parse(bytes: &[u8]) -> Result<Self> {
        match bytes {
            b"arch\n" => Ok(Self::Arch),
            b"deb\n" => Ok(Self::Deb),
            b"rpm\n" => Ok(Self::Rpm),
            _ => Err(INVALID),
        }
    }

    #[cfg(target_os = "linux")]
    pub(super) fn detect() -> Result<Self> {
        use std::os::unix::fs::OpenOptionsExt;
        let marker = trusted(MARKER)?;
        let file = fs::OpenOptions::new()
            .read(true)
            .custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK)
            .open(MARKER)
            .map_err(|_| INVALID)?;
        let meta = file.metadata().map_err(|_| INVALID)?;
        if meta.mode() & 0o7777 != 0o644
            || meta.gid() != 0
            || meta.nlink() != 1
            || (meta.dev(), meta.ino()) != (marker.dev(), marker.ino())
        {
            return Err(INVALID);
        }
        let mut bytes = Vec::new();
        file.take(6).read_to_end(&mut bytes).map_err(|_| INVALID)?;
        let format = Self::parse(&bytes)?;
        trusted(BINARY)?;
        trusted(match format {
            Self::Arch => PACMAN,
            Self::Deb => DPKG,
            Self::Rpm => RPM,
        })?;
        Ok(format)
    }

    fn version(self, v: &str) -> String {
        let suffix = if self == Self::Arch { "" } else { "~" };
        format!("{}-1", v.replace('-', suffix))
    }

    pub(super) fn filename(self, v: &str) -> String {
        // GitHub may normalize punctuation. Keep the internal DEB/RPM version separate.
        let pkgver = self.version(v).replace('~', "-");
        // Old clients require the package name "whisperless". A separate asset
        // family keeps them from downloading a package they cannot install.
        let prefix = match v {
            "0.1.0-alpha.8" | "0.1.0-alpha.9" | "0.1.0" | "0.1.1" => "spokello",
            _ => "spokello-desktop",
        };
        match self {
            Self::Arch => format!("{prefix}-{pkgver}-x86_64.pkg.tar.zst"),
            Self::Deb => format!("{prefix}_{pkgver}_amd64.deb"),
            Self::Rpm => format!("{prefix}-{pkgver}.x86_64.rpm"),
        }
    }

    fn staging_name(self) -> &'static str {
        match self {
            Self::Arch => "spokello.pkg.tar.zst",
            Self::Deb => "spokello.deb",
            Self::Rpm => "spokello.rpm",
        }
    }
}

#[cfg(target_os = "linux")]
pub fn installed_linux_app() -> std::result::Result<&'static str, &'static str> {
    trusted(BINARY)?;
    Ok(BINARY)
}

#[derive(Deserialize)]
pub(super) struct Assets {
    #[serde(rename = "arch-x86_64")]
    arch: Option<Asset>,
    #[serde(rename = "debian-x86_64")]
    deb: Option<Asset>,
    #[serde(rename = "fedora-x86_64")]
    rpm: Option<Asset>,
}

impl Assets {
    pub(super) fn select(self, format: Format) -> Option<Asset> {
        match format {
            Format::Arch => self.arch,
            Format::Deb => self.deb,
            Format::Rpm => self.rpm,
        }
    }
}

#[cfg(target_os = "linux")]
fn trusted(path: &str) -> Result<fs::Metadata> {
    let target = Path::new(path);
    for dir in target.ancestors().skip(1) {
        let meta = dir.symlink_metadata().map_err(|_| INVALID)?;
        if !meta.is_dir() || meta.uid() != 0 || meta.mode() & 0o022 != 0 {
            return Err(INVALID);
        }
    }
    let meta = target.symlink_metadata().map_err(|_| INVALID)?;
    if !meta.is_file()
        || meta.uid() != 0
        || meta.mode() & 0o022 != 0
        || (path != MARKER && meta.mode() & 0o111 == 0)
    {
        return Err(INVALID);
    }
    Ok(meta)
}

pub(super) struct Transfer {
    record: Vec<u8>,
    package: File,
}

impl Transfer {
    pub(super) fn open(cache: &Cache, expected: &Value, key: &VerifyingKey) -> Result<Self> {
        let (receipt, record, package) = cache.ready(key)?.ok_or(INVALID)?;
        if &receipt != expected {
            return Err(INVALID);
        }
        Ok(Self { record, package })
    }

    pub(super) fn send(self, mut output: impl Write) -> Result<()> {
        let size = self.package.metadata().map_err(|_| STORAGE)?.len();
        if !(1..=MAX_PACKAGE).contains(&size) {
            return Err(INVALID);
        }
        output
            .write_all(&(self.record.len() as u32).to_be_bytes())
            .map_err(|_| HANDOFF)?;
        output.write_all(&self.record).map_err(|_| HANDOFF)?;
        if io::copy(&mut self.package.take(size), &mut output).map_err(|_| HANDOFF)? != size {
            return Err(HANDOFF);
        }
        Ok(())
    }
}

/// Call on a worker only after the user's explicit installation request.
#[cfg(target_os = "linux")]
pub fn install_linux_update(expected: &Value) -> std::result::Result<(), String> {
    // SAFETY: getuid/geteuid have no arguments.
    if unsafe { libc::getuid() == 0 || libc::geteuid() != libc::getuid() } {
        return Err(HANDOFF.into());
    }
    let cache = Cache::open(false)?.ok_or(INVALID)?;
    let transfer = Transfer::open(&cache, expected, &super::publisher()?)?;
    trusted(PKEXEC)?;
    let mut child = Command::new(PKEXEC)
        .args(["--disable-internal-agent", BINARY, FLAG])
        .current_dir("/")
        .env_clear()
        .env("PATH", "/usr/bin")
        .env("LANG", "C")
        .stdin(Stdio::piped())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|_| HANDOFF)?;
    // Close the pipe before wait, including when the user dismissed the prompt.
    let sent = child
        .stdin
        .take()
        .ok_or(HANDOFF)
        .and_then(|pipe| transfer.send(pipe));
    let status = child.wait().map_err(|_| HANDOFF)?;
    if matches!(status.code(), Some(126 | 127)) {
        return Err(HANDOFF.into());
    }
    sent?;
    if !status.success() {
        return Err(INSTALL.into());
    }
    Ok(())
}

struct Staging(PathBuf);
impl Drop for Staging {
    fn drop(&mut self) {
        let _ = fs::remove_dir(&self.0);
    }
}

pub(super) fn receive(
    mut input: impl Read,
    key: &VerifyingKey,
    root: &Path,
    format: Format,
    install: impl FnOnce(&Path, &Manifest) -> Result<()>,
) -> Result<()> {
    let mut prefix = [0; 4];
    input.read_exact(&mut prefix).map_err(|_| INVALID)?;
    let length = u32::from_be_bytes(prefix);
    if !(1..=MAX_RECORD).contains(&u64::from(length)) {
        return Err(INVALID);
    }
    let mut record = vec![0; length as usize];
    input.read_exact(&mut record).map_err(|_| INVALID)?;
    let signed = Manifest::from_record(key, &record, Platform::Linux(format))?;
    signed.valid_now()?;
    let asset = &signed.asset;
    let mut random = [0; 16];
    getrandom::fill(&mut random).map_err(|_| STORAGE)?;
    let folder = root.join(format!(".whisperless-{:032x}", u128::from_le_bytes(random)));
    DirBuilder::new()
        .mode(0o700)
        .create(&folder)
        .map_err(|_| STORAGE)?;
    let work = Staging(folder);
    let meta = work.0.symlink_metadata().map_err(|_| STORAGE)?;
    // SAFETY: geteuid takes no arguments. The production receiver has already checked uid 0.
    if !meta.is_dir() || meta.mode() & 0o7777 != 0o700 || meta.uid() != unsafe { libc::geteuid() } {
        return Err(STORAGE);
    }
    let path = work.0.join(format.staging_name());
    let mut package = cache::Part::create(path.clone())?;
    let length =
        io::copy(&mut input.take(asset.size + 1), &mut package.file).map_err(|_| STORAGE)?;
    if length != asset.size {
        return Err(INVALID);
    }
    package.file.sync_all().map_err(|_| STORAGE)?;
    package.verify(asset)?;
    signed.valid_now()?;
    install(&path, &signed)
}

#[cfg(target_os = "linux")]
fn run(program: &str, args: &[&str]) -> Result<Vec<u8>> {
    trusted(program)?;
    let output = Command::new(program)
        .args(args)
        .current_dir("/")
        .env_clear()
        .env("PATH", "/usr/sbin:/usr/bin")
        .env("LANG", "C")
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .output()
        .map_err(|_| INSTALL)?;
    if !output.status.success() {
        return Err(INSTALL);
    }
    Ok(output.stdout)
}

/// Handle this one mode before GTK, profile initialization or any other app operation.
#[cfg(target_os = "linux")]
pub fn receive_linux_update() -> std::result::Result<(), String> {
    // SAFETY: neither uid query takes arguments. No setuid or environment-based authorization.
    if unsafe { libc::getuid() != 0 || libc::geteuid() != 0 }
        || !std::env::args_os().skip(1).eq([std::ffi::OsStr::new(FLAG)])
    {
        return Err(INVALID.into());
    }
    let root = Path::new("/var/tmp");
    for ancestor in root.ancestors() {
        let meta = ancestor.symlink_metadata().map_err(|_| STORAGE)?;
        if !meta.is_dir()
            || meta.uid() != 0
            || (meta.mode() & 0o022 != 0 && meta.mode() & 0o1000 == 0)
        {
            return Err(STORAGE.into());
        }
    }
    let Platform::Linux(format) = Platform::local()? else {
        return Err(INVALID.into());
    };
    receive(
        io::stdin().lock(),
        &super::publisher()?,
        root,
        format,
        |path, signed| {
            let process = fs::metadata("/proc/self/exe").map_err(|_| INVALID)?;
            let installed = trusted(BINARY)?;
            if (process.dev(), process.ino()) != (installed.dev(), installed.ino())
                || Format::detect()? != format
            {
                return Err(INVALID);
            }
            package::install(format, path, signed, run)?;
            if Format::detect()? != format {
                return Err(INVALID);
            }
            Ok(())
        },
    )
    .map_err(Into::into)
}
