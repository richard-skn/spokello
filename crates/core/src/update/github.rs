use super::{
    INVALID, MANIFEST, MAX_MANIFEST, MAX_PACKAGE, MAX_SIGNATURE, Platform, Result, SIGNATURE,
    STORAGE, version,
};
use reqwest::{
    RequestBuilder, StatusCode, Url,
    header::{ACCEPT, ACCEPT_ENCODING, AUTHORIZATION, HeaderValue, LOCATION},
    redirect::Policy,
};
use serde::Deserialize;
use std::{
    io::{Read, Write},
    path::{Path, PathBuf},
    process::{Command, Stdio},
    time::{Duration, Instant},
};
use zeroize::Zeroizing;

const API: &str = "https://api.github.com/repos/richard-skn/spokello/releases";
pub(super) const NETWORK: &str =
    "Die Update-Prüfung ist fehlgeschlagen. Prüfe die Verbindung zu GitHub.";
const ACCESS: &str = "Kein Zugriff auf die Releases. Prüfe deine Anmeldung bei der GitHub CLI.";

#[derive(Deserialize)]
struct Listing {
    tag_name: String,
    draft: bool,
    prerelease: bool,
    assets: Vec<Entry>,
}

#[derive(Deserialize)]
struct Entry {
    name: String,
    #[serde(flatten)]
    remote: Remote,
}

#[derive(Clone, Copy, Deserialize)]
pub(super) struct Remote {
    pub id: u64,
    pub size: u64,
}

pub(super) struct Release {
    pub tag: String,
    pub manifest: Remote,
    pub signature: Remote,
    pub package: Remote,
}

pub(super) fn newest(bytes: &[u8], platform: Platform) -> Result<Option<Release>> {
    let releases: Vec<Listing> = serde_json::from_slice(bytes).map_err(|_| INVALID)?;
    let mut best = version(env!("CARGO_PKG_VERSION")).ok_or(INVALID)?;
    let stable = !env!("CARGO_PKG_VERSION").contains('-');
    let mut selected = None;
    let mut incomplete = false;
    for entry in releases {
        let Some(v) = entry.tag_name.strip_prefix('v') else {
            continue;
        };
        let Some(candidate) = version(v) else {
            continue;
        };
        // A higher base version must never opt a stable installation back into previews.
        if entry.draft || candidate <= best || (stable && (entry.prerelease || v.contains('-'))) {
            continue;
        }
        let find = |name: &str, limit| -> Result<Option<Remote>> {
            let mut matches = entry.assets.iter().filter(|item| item.name == name);
            let Some(item) = matches.next() else {
                return Ok(None);
            };
            if matches.next().is_some()
                || item.remote.id == 0
                || !(1..=limit).contains(&item.remote.size)
            {
                return Err(INVALID);
            }
            Ok(Some(item.remote))
        };
        // A release may deliberately target just one platform. Only a package for this
        // installation requires a complete signed catalog.
        let Some(package) = find(&platform.filename(v), MAX_PACKAGE)? else {
            continue;
        };
        if let (Some(manifest), Some(signature)) = (
            find(MANIFEST, MAX_MANIFEST)?,
            find(SIGNATURE, MAX_SIGNATURE)?,
        ) {
            best = candidate;
            selected = Some(Release {
                tag: entry.tag_name,
                manifest,
                signature,
                package,
            });
        } else {
            incomplete = true;
        }
    }
    if incomplete && selected.is_none() {
        return Err(INVALID);
    }
    Ok(selected)
}

// Never resolve gh from a launcher's PATH or use a shell. Homebrew links into its Cellar.
fn cli() -> Result<PathBuf> {
    #[cfg(target_os = "macos")]
    const PATHS: &[&str] = &["/opt/homebrew/bin/gh", "/usr/local/bin/gh"];
    #[cfg(windows)]
    const PATHS: &[&str] = &[r"C:\Program Files\GitHub CLI\gh.exe"];
    #[cfg(not(any(target_os = "macos", windows)))]
    const PATHS: &[&str] = &["/usr/bin/gh"];
    PATHS
        .iter()
        .find_map(|path| {
            let path = Path::new(path);
            #[cfg(unix)]
            {
                use std::os::unix::fs::MetadataExt;
                let real = path.canonicalize().ok()?;
                let meta = real.metadata().ok()?;
                // SAFETY: geteuid takes no arguments.
                let user = unsafe { libc::geteuid() };
                let homebrew = cfg!(target_os = "macos")
                    && (real.starts_with("/opt/homebrew/Cellar/gh")
                        || real.starts_with("/usr/local/Cellar/gh"))
                    && real.ends_with("bin/gh");
                (meta.is_file()
                    && meta.mode() & 0o022 == 0
                    && (meta.uid() == 0 || (cfg!(target_os = "macos") && meta.uid() == user))
                    && (real == path || homebrew))
                    .then_some(real)
            }
            #[cfg(windows)]
            {
                use std::os::windows::fs::MetadataExt;
                use windows_sys::Win32::Storage::FileSystem::FILE_ATTRIBUTE_REPARSE_POINT;
                (path.is_file()
                    && path.ancestors().all(|p| {
                        p.symlink_metadata()
                            .is_ok_and(|m| m.file_attributes() & FILE_ATTRIBUTE_REPARSE_POINT == 0)
                    }))
                .then(|| path.to_owned())
            }
        })
        .ok_or(ACCESS)
}

// gh may block on an unavailable keyring. Tokens fit in a single pipe buffer.
// Bound both the subprocess lifetime and the length of its private output.
fn credential(command: &mut Command, timeout: Duration) -> Result<Zeroizing<Vec<u8>>> {
    let mut child = command
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .stdout(Stdio::piped())
        .spawn()
        .map_err(|_| ACCESS)?;
    let start = Instant::now();
    loop {
        match child.try_wait() {
            Ok(Some(status)) if status.success() => break,
            Ok(Some(_)) => return Err(ACCESS),
            Ok(None) if start.elapsed() < timeout => std::thread::sleep(Duration::from_millis(30)),
            _ => {
                let _ = child.kill();
                let _ = child.wait();
                return Err(ACCESS);
            }
        }
    }
    let mut raw = Zeroizing::new(Vec::with_capacity(515));
    child
        .stdout
        .take()
        .ok_or(ACCESS)?
        .take(515)
        .read_to_end(&mut raw)
        .map_err(|_| ACCESS)?;
    if raw.len() > 514 {
        return Err(ACCESS);
    }
    Ok(raw)
}

fn authorization() -> Result<HeaderValue> {
    let mut command = Command::new(cli()?);
    // Keep ambient GH_TOKEN, GH_DEBUG, pagers and extension settings out of this child.
    command.env_clear();
    for key in [
        "HOME",
        "XDG_CONFIG_HOME",
        "XDG_RUNTIME_DIR",
        "DBUS_SESSION_BUS_ADDRESS",
        "APPDATA",
        "LOCALAPPDATA",
        "USERPROFILE",
        "SystemRoot",
    ] {
        if let Some(value) = std::env::var_os(key) {
            command.env(key, value);
        }
    }
    #[cfg(unix)]
    command.env("PATH", "/usr/bin:/bin");
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        command.creation_flags(0x08000000); // CREATE_NO_WINDOW
    }
    command
        .args(["auth", "token", "--hostname", "github.com"])
        .env("GH_PROMPT_DISABLED", "1")
        .env("GH_NO_UPDATE_NOTIFIER", "1");
    let raw = credential(&mut command, Duration::from_secs(10))?;
    let token = raw.trim_ascii_end();
    if !(16..=512).contains(&token.len())
        || !token
            .iter()
            .all(|b| b.is_ascii_alphanumeric() || *b == b'_')
    {
        return Err(ACCESS);
    }
    let mut bearer = Zeroizing::new(Vec::with_capacity(token.len() + 7));
    bearer.extend_from_slice(b"Bearer ");
    bearer.extend_from_slice(token);
    let mut header = HeaderValue::from_bytes(&bearer).map_err(|_| ACCESS)?;
    header.set_sensitive(true);
    Ok(header)
}

pub(super) trait Source {
    async fn read(&self, remote: Option<Remote>, limit: u64, out: &mut impl Write) -> Result<()>;

    async fn bytes(&self, remote: Option<Remote>, limit: u64) -> Result<Vec<u8>> {
        let mut data = Vec::new();
        self.read(remote, limit, &mut data).await?;
        Ok(data)
    }
}

pub(super) struct Client {
    http: reqwest::Client,
    authorization: Option<HeaderValue>,
}

impl Client {
    pub fn new(private: bool) -> Result<Self> {
        let http = reqwest::Client::builder()
            .user_agent(concat!("Spokello/", env!("CARGO_PKG_VERSION")))
            .https_only(true)
            .redirect(Policy::none())
            .connect_timeout(Duration::from_secs(10))
            .read_timeout(Duration::from_secs(30))
            .timeout(Duration::from_secs(300))
            .build()
            .map_err(|_| NETWORK)?;
        Ok(Self {
            http,
            authorization: private.then(authorization).transpose()?,
        })
    }

    fn request(&self, asset: Option<Remote>) -> RequestBuilder {
        let url = match asset {
            Some(remote) => format!("{API}/assets/{}", remote.id),
            None => format!("{API}?per_page=20"),
        };
        let mut request = self
            .http
            .get(url)
            .header(ACCEPT_ENCODING, "identity")
            .header(
                ACCEPT,
                if asset.is_some() {
                    "application/octet-stream"
                } else {
                    "application/vnd.github+json"
                },
            )
            .header("X-GitHub-Api-Version", "2026-03-10");
        if let Some(bearer) = &self.authorization {
            request = request.header(AUTHORIZATION, bearer);
        }
        request
    }

    fn redirected(&self, location: &str) -> Result<RequestBuilder> {
        let (authority, _) = location
            .strip_prefix("https://")
            .and_then(|s| s.split_once('/'))
            .ok_or(NETWORK)?;
        if location.len() > 8192
            || !matches!(
                authority,
                "release-assets.githubusercontent.com"
                    | "objects.githubusercontent.com"
                    | "github-releases.githubusercontent.com"
            )
        {
            return Err(NETWORK);
        }
        let url = Url::parse(location).map_err(|_| NETWORK)?;
        if url.host_str() != Some(authority) || url.fragment().is_some() {
            return Err(NETWORK);
        }
        // Start a fresh request. No API credentials, cookies or Referer on the CDN.
        Ok(self
            .http
            .get(url)
            .header(ACCEPT_ENCODING, "identity")
            .header(ACCEPT, "application/octet-stream"))
    }
}

impl Source for Client {
    async fn read(&self, remote: Option<Remote>, limit: u64, out: &mut impl Write) -> Result<()> {
        let mut response = self.request(remote).send().await.map_err(|_| NETWORK)?;
        if remote.is_some() && response.status() == StatusCode::FOUND {
            let location = response
                .headers()
                .get(LOCATION)
                .and_then(|h| h.to_str().ok())
                .ok_or(NETWORK)?;
            response = self
                .redirected(location)?
                .send()
                .await
                .map_err(|_| NETWORK)?;
        }
        match response.status() {
            StatusCode::OK => {}
            StatusCode::UNAUTHORIZED | StatusCode::FORBIDDEN | StatusCode::NOT_FOUND => {
                return Err(if self.authorization.is_some() {
                    ACCESS
                } else {
                    NETWORK
                });
            }
            _ => return Err(NETWORK),
        }
        let max = remote.map_or(limit, |r| r.size.min(limit));
        if response.content_length().is_some_and(|n| n > max) {
            return Err(INVALID);
        }
        let mut length = 0;
        while let Some(chunk) = response.chunk().await.map_err(|_| NETWORK)? {
            length += chunk.len() as u64;
            if length > max {
                return Err(INVALID);
            }
            out.write_all(&chunk).map_err(|_| STORAGE)?;
        }
        if remote.is_some_and(|r| r.size != length) {
            return Err(INVALID);
        }
        Ok(())
    }
}
