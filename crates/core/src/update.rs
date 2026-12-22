//! The GitHub listing only supplies asset IDs. Trust the publisher's signed bytes,
//! and repeat the verification from disk before every handoff to an installer.
mod cache;
mod github;
#[cfg(target_os = "linux")]
pub(crate) mod linux;

use base64::prelude::{BASE64_STANDARD, Engine as _};
use cache::Cache;
use github::Source;
use p256::{
    ecdsa::{Signature, VerifyingKey, signature::Verifier},
    pkcs8::DecodePublicKey,
};
use serde::Deserialize;
use serde_json::{Value, json};
use std::time::{SystemTime, UNIX_EPOCH};

type Result<T> = std::result::Result<T, &'static str>;
const INVALID: &str = "Das Update ist unvollständig, abgelaufen oder nicht vertrauenswürdig.";
const STORAGE: &str =
    "Der Update-Ordner ist nicht sicher zugänglich. Prüfe Speicherplatz und Zugriffsrechte.";
const MANIFEST: &str = "Spokello-Update-v1.json";
const SIGNATURE: &str = "Spokello-Update-v1.sig";
const MAX_MANIFEST: u64 = 64 * 1024;
const MAX_SIGNATURE: u64 = 72;
const MAX_RECORD: u64 = 1 + MAX_SIGNATURE + MAX_MANIFEST;
const MAX_PACKAGE: u64 = 512 * 1024 * 1024;

fn publisher() -> Result<VerifyingKey> {
    let der = BASE64_STANDARD
        .decode(include_str!("../../../updates/publisher.b64").trim())
        .map_err(|_| INVALID)?;
    VerifyingKey::from_public_key_der(&der).map_err(|_| INVALID)
}

fn installed_build() -> Result<u32> {
    include_str!("../../../macOS/Resources/Info.plist")
        .split_once("<key>CFBundleVersion</key>")
        .and_then(|(_, tail)| tail.trim_start().strip_prefix("<string>"))
        .and_then(|s| s.split_once("</string>"))
        .and_then(|(n, _)| n.parse().ok())
        .filter(|n| *n > 0)
        .ok_or(INVALID)
}

/// Keep release copy inside the installed binary. Remote descriptions are never UI input.
pub(super) fn release_notes() -> Result<(u32, Value)> {
    let build = installed_build()?;
    let version = env!("CARGO_PKG_VERSION");
    let source: Value =
        serde_json::from_str(include_str!("../../../locales/release.json")).map_err(|_| INVALID)?;
    let changes = source["changes"].as_array().ok_or(INVALID)?;
    let local: Vec<_> = changes
        .iter()
        .filter(|change| {
            change["platforms"]
                .as_array()
                .is_some_and(|platforms| platforms.iter().any(|name| name == std::env::consts::OS))
        })
        .collect();
    if source["version"] != version || source["build"] != build || !(1..=4).contains(&local.len()) {
        return Err(INVALID);
    }
    Ok((
        build,
        json!({"version": version, "build": build, "changes": local}),
    ))
}

// Keep the published alpha < beta < rc < stable policy in sync with Android.
fn version(value: &str) -> Option<[u32; 5]> {
    fn number(n: &str) -> Option<u32> {
        if n.len() > 8
            || !n.bytes().all(|b| b.is_ascii_digit())
            || (n.len() > 1 && n.starts_with('0'))
        {
            return None;
        }
        n.parse().ok()
    }
    let (base, channel, sequence) = match value.split_once('-') {
        None => (value, 3, 0),
        Some((base, suffix)) => {
            let (stage, n) = suffix.split_once('.')?;
            let stage = match stage {
                "alpha" => 0,
                "beta" => 1,
                "rc" => 2,
                _ => return None,
            };
            (base, stage, number(n)?)
        }
    };
    let mut parts = base.split('.');
    let result = [
        number(parts.next()?)?,
        number(parts.next()?)?,
        number(parts.next()?)?,
        channel,
        sequence,
    ];
    parts.next().is_none().then_some(result)
}

#[derive(Clone, Copy, Debug, PartialEq)]
enum Platform {
    Mac,
    Windows,
    #[cfg(target_os = "linux")]
    Linux(linux::Format),
}

impl Platform {
    fn local() -> Result<Self> {
        match (std::env::consts::OS, std::env::consts::ARCH) {
            ("macos", "aarch64") => Ok(Self::Mac),
            ("windows", "x86_64") => Ok(Self::Windows),
            #[cfg(target_os = "linux")]
            ("linux", "x86_64") => Ok(Self::Linux(linux::Format::detect()?)),
            _ => Err("Für diese Plattform ist kein automatisches Update verfügbar."),
        }
    }

    fn filename(self, v: &str) -> String {
        match self {
            Self::Mac => format!("Spokello-{v}-macos-arm64.zip"),
            Self::Windows => format!("Spokello-{v}-windows-x86_64.exe"),
            #[cfg(target_os = "linux")]
            Self::Linux(format) => format.filename(v),
        }
    }
}

#[derive(Deserialize)]
struct SignedManifest {
    schema: u32,
    version: String,
    build: u32,
    expires: u64,
    assets: Assets,
}

#[derive(Deserialize)]
struct Assets {
    #[serde(rename = "macos-arm64")]
    macos: Option<Asset>,
    #[serde(rename = "windows-x86_64")]
    windows: Option<Asset>,
    #[cfg(target_os = "linux")]
    #[serde(flatten)]
    linux: linux::Assets,
}

#[derive(Deserialize, PartialEq)]
struct Asset {
    name: String,
    size: u64,
    sha256: String,
}

#[derive(PartialEq)]
struct Manifest {
    version: String,
    build: u32,
    expires: u64,
    asset: Asset,
}

impl Manifest {
    fn authenticate(
        key: &VerifyingKey,
        raw: &[u8],
        signature: &[u8],
        platform: Platform,
    ) -> Result<Self> {
        if !(1..=MAX_MANIFEST).contains(&(raw.len() as u64))
            || !(8..=MAX_SIGNATURE).contains(&(signature.len() as u64))
        {
            return Err(INVALID);
        }
        let signature = Signature::from_der(signature).map_err(|_| INVALID)?;
        key.verify(raw, &signature).map_err(|_| INVALID)?;
        let parsed: SignedManifest = serde_json::from_slice(raw).map_err(|_| INVALID)?;
        let asset = match platform {
            Platform::Mac => parsed.assets.macos,
            Platform::Windows => parsed.assets.windows,
            #[cfg(target_os = "linux")]
            Platform::Linux(format) => parsed.assets.linux.select(format),
        }
        .ok_or(INVALID)?;
        let expected = platform.filename(&parsed.version);
        // A signed Alpha receipt may still be in the shared cache after a manual
        // upgrade. Only the two old, superseded builds qualify for cleanup.
        // newer() rejects them before any handoff to an installer.
        let legacy = matches!(
            (parsed.version.as_str(), parsed.build),
            ("0.1.0-alpha.8", 8) | ("0.1.0-alpha.9", 9)
        ) && asset.name
            == expected
                .replace("Spokello", "Whisperless")
                .replace("spokello", "whisperless");
        if parsed.schema != 1
            || version(&parsed.version).is_none()
            || parsed.build == 0
            || (asset.name != expected && !legacy)
            || !(1..=MAX_PACKAGE).contains(&asset.size)
            || asset.sha256.len() != 64
            || !asset
                .sha256
                .bytes()
                .all(|b| b.is_ascii_hexdigit() && !b.is_ascii_uppercase())
        {
            return Err(INVALID);
        }
        Ok(Self {
            version: parsed.version,
            build: parsed.build,
            expires: parsed.expires,
            asset,
        })
    }

    fn from_record(key: &VerifyingKey, bytes: &[u8], platform: Platform) -> Result<Self> {
        let (length, rest) = bytes.split_first().ok_or(INVALID)?;
        let (signature, raw) = rest.split_at_checked(usize::from(*length)).ok_or(INVALID)?;
        Self::authenticate(key, raw, signature, platform)
    }

    fn newer(&self) -> Result<bool> {
        let installed = env!("CARGO_PKG_VERSION");
        Ok((installed.contains('-') || !self.version.contains('-'))
            && self.build > installed_build()?
            && version(&self.version).ok_or(INVALID)? > version(installed).ok_or(INVALID)?)
    }

    fn valid_now(&self) -> Result<()> {
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map_err(|_| INVALID)?;
        if !self.newer()? || self.expires <= now.as_secs() {
            return Err(INVALID);
        }
        Ok(())
    }
}

fn current() -> Value {
    json!({"status":"current"})
}

async fn download(source: &impl Source, cache: &Cache, key: &VerifyingKey) -> Result<Value> {
    let catalog = source.bytes(None, 2 * 1024 * 1024).await?;
    let Some(release) = github::newest(&catalog, cache.platform)? else {
        cache.remove_installed(key)?;
        return Ok(current());
    };
    let raw = source.bytes(Some(release.manifest), MAX_MANIFEST).await?;
    let sig = source.bytes(Some(release.signature), MAX_SIGNATURE).await?;
    let signed = Manifest::authenticate(key, &raw, &sig, cache.platform)?;
    signed.valid_now()?;
    let asset = &signed.asset;
    if release.tag != format!("v{}", signed.version) || release.package.size != asset.size {
        return Err(INVALID);
    }
    let old = cache.previous(key)?;
    if let Some(previous) = &old
        && (previous.build > signed.build
            || version(&previous.version) > version(&signed.version)
            || (previous.build == signed.build && previous.asset.sha256 != asset.sha256))
    {
        return Err(INVALID);
    }
    if !cache.verified(asset, old.as_ref())? {
        let mut part = cache.create_part()?;
        source
            .read(Some(release.package), asset.size, &mut part.file)
            .await?;
        part.verify(asset)?;
        part.commit(&asset.name)?;
    }
    cache.publish(key, &raw, &sig, old.as_ref(), asset)?;
    cache.receipt(key)
}

fn private_access(data: &Value) -> Result<bool> {
    match data.get("privateGitHub") {
        Some(Value::Bool(enabled)) => Ok(*enabled),
        None if data.is_object() => Ok(false),
        _ => Err("Die Update-Einstellung ist ungültig."),
    }
}

pub(super) fn check(data: &Value) -> Result<Value> {
    let private = private_access(data)?;
    let key = publisher()?;
    let cache = Cache::open(true)?.ok_or(STORAGE)?;
    let runtime = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
        .map_err(|_| github::NETWORK)?;
    runtime.block_on(async {
        let client = github::Client::new(private)?;
        download(&client, &cache, &key).await
    })
}

pub(super) fn cached() -> Result<Value> {
    match Cache::open(false)? {
        Some(cache) => cache.receipt(&publisher()?),
        None => Ok(current()),
    }
}
