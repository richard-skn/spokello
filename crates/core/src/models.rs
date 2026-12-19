//! Local model management. Only catalog IDs cross the bridge, never a path or a download URL.
//! An install becomes visible only after the exact size and SHA-256 have both been checked.
use reqwest::{Client, Url, redirect::Policy};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::{
    collections::HashMap,
    fs::{self, OpenOptions},
    io::{Read, Write},
    path::{Path, PathBuf},
    sync::{
        Arc, Mutex,
        atomic::{AtomicU64, Ordering},
    },
    time::Duration,
};
#[cfg(unix)]
use std::{
    fs::{DirBuilder, File, Metadata},
    io,
    os::unix::fs::{DirBuilderExt, MetadataExt, OpenOptionsExt},
};
use tokio::sync::watch;

#[cfg(windows)]
mod windows;
#[cfg(windows)]
use windows::{Stamp, file_stamp, open_model};

const SOURCES: &str =
    "https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1";
const INVALID: &str = "Wähle ein lokales Modell aus der Liste.";
const BUSY: &str = "Eine Modellinstallation ist noch aktiv.";
const FILE: &str = "Der Modellordner ist nicht zugänglich. Prüfe freien Platz und Zugriffsrechte.";
const MISSING: &str = "Lade zuerst das lokale Modell unter Anbieter herunter.";
const CORRUPT: &str =
    "Das lokale Modell ist unvollständig oder verändert. Entferne es und lade es erneut.";
const NETWORK: &str =
    "Download fehlgeschlagen. Prüfe die Verbindung zu Hugging Face und versuche es erneut.";
const CANCELED: &str = "Download abgebrochen.";
type Result<T> = std::result::Result<T, String>;

pub struct Model {
    pub id: &'static str,
    pub name: &'static str,
    pub bytes: u64,
    file: &'static str,
    sha: &'static str,
}

// Multilingual OpenAI Whisper weights, GGML quantizations distributed by whisper.cpp (MIT).
pub const LOCAL_MODELS: &[Model] = &[
    Model {
        id: "local/tiny",
        name: "Whisper Tiny",
        bytes: 32_152_673,
        file: "ggml-tiny-q5_1.bin",
        sha: "818710568da3ca15689e31a743197b520007872ff9576237bda97bd1b469c3d7",
    },
    Model {
        id: "local/base",
        name: "Whisper Base",
        bytes: 59_707_625,
        file: "ggml-base-q5_1.bin",
        sha: "422f1ae452ade6f30a004d7e5c6a43195e4433bc370bf23fac9cc591f01a8898",
    },
    Model {
        id: "local/small",
        name: "Whisper Small",
        bytes: 190_085_487,
        file: "ggml-small-q5_1.bin",
        sha: "ae85e4a935d7a567bd102fe55afc16bb595bdb618e11b2fc7591bc08120411bb",
    },
    Model {
        id: "local/medium",
        name: "Whisper Medium",
        bytes: 539_212_467,
        file: "ggml-medium-q5_0.bin",
        sha: "19fea4b380c3a618ec4723c3eef2eb785ffba0d0538cf43f8f235e7b3b34220f",
    },
    Model {
        id: "local/turbo",
        name: "Whisper Large v3 Turbo",
        bytes: 574_041_195,
        file: "ggml-large-v3-turbo-q5_0.bin",
        sha: "394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2",
    },
    Model {
        id: "local/large-v3",
        name: "Whisper Large v3",
        bytes: 1_081_140_203,
        file: "ggml-large-v3-q5_0.bin",
        sha: "d75795ecff3f83b5faa89d1900604ad8c780abd5739fae406de19f23ecd98ad1",
    },
    Model {
        id: "local/base-q8",
        name: "Whisper Base · Q8",
        bytes: 81_768_585,
        file: "ggml-base-q8_0.bin",
        sha: "c577b9a86e7e048a0b7eada054f4dd79a56bbfa911fbdacf900ac5b567cbb7d9",
    },
    Model {
        id: "local/base-f16",
        name: "Whisper Base · F16",
        bytes: 147_951_465,
        file: "ggml-base.bin",
        sha: "60ed5bc3dd14eea856493d334349b405782ddcaf0028d4b5df4088345fba2efe",
    },
    Model {
        id: "local/large-v1-f16",
        name: "Whisper Large v1 · F16",
        bytes: 3_094_623_691,
        file: "ggml-large-v1.bin",
        sha: "7d99f41a10525d0206bddadd86760181fa920438b6b33237e3118ff6c83bb53d",
    },
    Model {
        id: "local/large-v2",
        name: "Whisper Large v2",
        bytes: 1_080_732_091,
        file: "ggml-large-v2-q5_0.bin",
        sha: "3a214837221e4530dbc1fe8d734f302af393eb30bd0ed046042ebf4baf70f6f2",
    },
    Model {
        id: "local/large-v2-q8",
        name: "Whisper Large v2 · Q8",
        bytes: 1_656_129_691,
        file: "ggml-large-v2-q8_0.bin",
        sha: "fef54e6d898246a65c8285bfa83bd1807e27fadf54d5d4e81754c47634737e8c",
    },
    Model {
        id: "local/large-v2-f16",
        name: "Whisper Large v2 · F16",
        bytes: 3_094_623_691,
        file: "ggml-large-v2.bin",
        sha: "9a423fe4d40c82774b6af34115b8b935f34152246eb19e80e376071d3f999487",
    },
    Model {
        id: "local/turbo-q8",
        name: "Whisper Large v3 Turbo · Q8",
        bytes: 874_188_075,
        file: "ggml-large-v3-turbo-q8_0.bin",
        sha: "317eb69c11673c9de1e1f0d459b253999804ec71ac4c23c17ecf5fbe24e259a1",
    },
    Model {
        id: "local/turbo-f16",
        name: "Whisper Large v3 Turbo · F16",
        bytes: 1_624_555_275,
        file: "ggml-large-v3-turbo.bin",
        sha: "1fc70f774d38eb169993ac391eea357ef47c88757ef72ee5943879b7e8e2bc69",
    },
    Model {
        id: "local/large-v3-f16",
        name: "Whisper Large v3 · F16",
        bytes: 3_095_033_483,
        file: "ggml-large-v3.bin",
        sha: "64d182b440b98d5203c4f9bd541544d84c605196c4f7b845dfa11fb23594d1e2",
    },
    Model {
        id: "local/medium-q8",
        name: "Whisper Medium · Q8",
        bytes: 823_369_779,
        file: "ggml-medium-q8_0.bin",
        sha: "42a1ffcbe4167d224232443396968db4d02d4e8e87e213d3ee2e03095dea6502",
    },
    Model {
        id: "local/medium-f16",
        name: "Whisper Medium · F16",
        bytes: 1_533_763_059,
        file: "ggml-medium.bin",
        sha: "6c14d5adee5f86394037b4e4e8b59f1673b6cee10e3cf0b11bbdbee79c156208",
    },
    Model {
        id: "local/small-q8",
        name: "Whisper Small · Q8",
        bytes: 264_464_607,
        file: "ggml-small-q8_0.bin",
        sha: "49c8fb02b65e6049d5fa6c04f81f53b867b5ec9540406812c643f177317f779f",
    },
    Model {
        id: "local/small-f16",
        name: "Whisper Small · F16",
        bytes: 487_601_967,
        file: "ggml-small.bin",
        sha: "1be3a9b2063867b937e64e2ec7483364a79917e157fa98c5d94b5c1fffea987b",
    },
    Model {
        id: "local/tiny-q8",
        name: "Whisper Tiny · Q8",
        bytes: 43_537_433,
        file: "ggml-tiny-q8_0.bin",
        sha: "c2085835d3f50733e2ff6e4b41ae8a2b8d8110461e18821b09a15c40c42d1cca",
    },
    Model {
        id: "local/tiny-f16",
        name: "Whisper Tiny · F16",
        bytes: 77_691_713,
        file: "ggml-tiny.bin",
        sha: "be07e048e1e599ad46341c8d2a135645097a538221678b7acdd1b1919c6e1b21",
    },
];

pub fn find(id: &str) -> Result<&'static Model> {
    LOCAL_MODELS
        .iter()
        .find(|m| m.id == id)
        .ok_or_else(|| INVALID.into())
}

const SEARCH_FAILED: &str =
    "Hugging Face ist gerade nicht erreichbar. Die geprüften Modelle bleiben verfügbar.";

fn search_url(query: &str) -> Result<Url> {
    let query = query.trim();
    if !(2..=80).contains(&query.len())
        || whisperless_credentials::sensitive(query)
        || query
            .split([' ', '/', '.'])
            .any(|token| whisperless_credentials::classify(token).is_some())
        || !query
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b" ._/-".contains(&b))
    {
        return Err("Gib nur einen Modellnamen ein, zum Beispiel whisper-small.".into());
    }
    let mut url = Url::parse("https://huggingface.co/api/models").map_err(|_| SEARCH_FAILED)?;
    url.query_pairs_mut()
        .append_pair("search", query)
        .append_pair("filter", "automatic-speech-recognition")
        .append_pair("sort", "downloads")
        .append_pair("direction", "-1")
        .append_pair("limit", "12")
        // Ask for only the fields used to approve public speech model cards.
        .append_pair("expand", "pipeline_tag")
        .append_pair("expand", "private");
    Ok(url)
}

// Public search results may link to model cards, never supply file paths or download URLs.
fn search_results(data: &[u8]) -> Result<Value> {
    let rows: Vec<Value> = serde_json::from_slice(data).map_err(|_| SEARCH_FAILED)?;
    let mut results = Vec::new();
    for item in rows.into_iter().take(12) {
        let Some(id) = item["id"].as_str() else {
            continue;
        };
        if item["private"] != false
            || item["pipeline_tag"] != "automatic-speech-recognition"
            || id.len() > 160
            || id.matches('/').count() != 1
            || id.contains("..")
            || !id.split('/').all(|part| {
                part.as_bytes()
                    .first()
                    .is_some_and(u8::is_ascii_alphanumeric)
                    && part
                        .bytes()
                        .all(|b| b.is_ascii_alphanumeric() || b"-._".contains(&b))
            })
        {
            continue;
        }
        if !results.iter().any(|r: &Value| r["id"] == id) {
            results.push(json!({"id":id}));
        }
    }
    Ok(Value::Array(results))
}

pub fn search(query: &str) -> Result<Value> {
    let url = search_url(query)?;
    tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
        .map_err(|_| SEARCH_FAILED)?
        .block_on(async {
            let client = Client::builder()
                .https_only(true)
                .redirect(Policy::none())
                .timeout(Duration::from_secs(12))
                .build()
                .map_err(|_| SEARCH_FAILED)?;
            let mut response = client.get(url).send().await.map_err(|_| SEARCH_FAILED)?;
            if response.status() != reqwest::StatusCode::OK {
                return Err(SEARCH_FAILED.into());
            }
            let mut body = Vec::new();
            while let Some(chunk) = response.chunk().await.map_err(|_| SEARCH_FAILED)? {
                if body.len() + chunk.len() > 64 * 1024 {
                    return Err(SEARCH_FAILED.into());
                }
                body.extend_from_slice(&chunk);
            }
            search_results(&body)
        })
}

fn permitted(url: &Url) -> bool {
    url.scheme() == "https"
        && url.username().is_empty()
        && url.password().is_none()
        && url.port().is_none()
        && url
            .host_str()
            .is_some_and(|h| h == "huggingface.co" || h.ends_with(".hf.co"))
}

struct Transfer {
    model: &'static Model,
    bytes: Arc<AtomicU64>,
    stop: watch::Sender<bool>,
}

struct Partial(PathBuf);
impl Drop for Partial {
    fn drop(&mut self) {
        let _ = fs::remove_file(&self.0);
    }
}

// File identity must survive between verification and use. Recheck after replacement or edits.
#[cfg(unix)]
#[derive(PartialEq, Eq, Clone, Copy)]
struct Stamp {
    bytes: u64,
    identity: (u64, u64),
    changed: (i64, i64),
    modified: (i64, i64),
}

#[cfg(unix)]
fn stamp(meta: &Metadata) -> Stamp {
    Stamp {
        bytes: meta.len(),
        identity: (meta.dev(), meta.ino()),
        changed: (meta.ctime(), meta.ctime_nsec()),
        modified: (meta.mtime(), meta.mtime_nsec()),
    }
}

#[cfg(unix)]
fn file_stamp(file: &File) -> Result<Stamp> {
    Ok(stamp(&file.metadata().map_err(|_| FILE)?))
}

#[cfg(unix)]
fn open_model(path: &Path) -> io::Result<File> {
    OpenOptions::new()
        .read(true)
        .custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK)
        .open(path)
}

#[cfg(unix)]
fn owned(meta: &Metadata) -> bool {
    // SAFETY: geteuid has no arguments or preconditions.
    meta.uid() == unsafe { libc::geteuid() } && meta.mode() & 0o022 == 0
}

fn matches_digest(hash: Sha256, expected: &str) -> bool {
    const HEX: &[u8; 16] = b"0123456789abcdef";
    expected.bytes().eq(hash
        .finalize()
        .into_iter()
        .flat_map(|byte| [HEX[usize::from(byte >> 4)], HEX[usize::from(byte & 15)]]))
}

pub struct Models {
    dir: PathBuf,
    transfer: Mutex<Option<Transfer>>,
    verified: Mutex<HashMap<&'static str, Stamp>>,
}

impl Models {
    pub fn new(database: &Path) -> Result<Self> {
        let parent = database
            .parent()
            .filter(|p| !p.as_os_str().is_empty())
            .unwrap_or(Path::new("."));
        #[cfg(unix)]
        let parent = parent.canonicalize().map_err(|_| FILE)?;
        let dir = parent.join("models");
        let models = Self {
            dir,
            transfer: Mutex::default(),
            verified: Mutex::default(),
        };
        if let Ok(folder) = models.directory(false)
            && folder.try_lock().is_ok()
        {
            for model in LOCAL_MODELS {
                models.discard_partial(model);
            }
        }
        Ok(models)
    }

    #[cfg(unix)]
    fn directory(&self, create: bool) -> Result<File> {
        if create
            && let Err(error) = DirBuilder::new().mode(0o700).create(&self.dir)
            && error.kind() != io::ErrorKind::AlreadyExists
        {
            return Err(FILE.into());
        }
        let f = OpenOptions::new()
            .read(true)
            .custom_flags(libc::O_DIRECTORY | libc::O_NOFOLLOW)
            .open(&self.dir)
            .map_err(|e| {
                if e.kind() == io::ErrorKind::NotFound {
                    MISSING
                } else {
                    FILE
                }
            })?;
        let meta = f.metadata().map_err(|_| FILE)?;
        if !meta.is_dir() || !owned(&meta) {
            return Err(FILE.into());
        }
        Ok(f)
    }

    fn partial_path(&self, model: &Model) -> PathBuf {
        self.dir.join(format!(".whisperless-{}.part", model.file))
    }

    // Only while holding the cross-process folder lock. Never enumerate arbitrary .part
    // files. A crash can occur after linking the verified file but before unlinking the temp.
    #[cfg(unix)]
    fn discard_partial(&self, model: &Model) {
        let path = self.partial_path(model);
        let Ok(part) = path.symlink_metadata() else {
            return;
        };
        if !part.is_file()
            || !owned(&part)
            || part.mode() & 0o7777 != 0o600
            || part.len() > model.bytes
        {
            return;
        }
        let linked = part.nlink() == 2
            && self
                .dir
                .join(model.file)
                .symlink_metadata()
                .is_ok_and(|dest| dest.ino() == part.ino() && dest.dev() == part.dev());
        if part.nlink() == 1 || linked {
            let _ = fs::remove_file(path);
        }
    }

    #[cfg(unix)]
    fn metadata(&self, m: &Model) -> Result<Option<Stamp>> {
        match self.dir.join(m.file).symlink_metadata() {
            Ok(meta) if meta.is_file() && owned(&meta) && meta.nlink() == 1 => {
                Ok(Some(stamp(&meta)))
            }
            Ok(_) => Err(FILE.into()),
            Err(error) if error.kind() == io::ErrorKind::NotFound => Ok(None),
            Err(_) => Err(FILE.into()),
        }
    }

    pub fn catalog(&self) -> Result<Value> {
        let transfer = self.transfer.lock().map_err(|_| BUSY)?;
        let folder = self.directory(false);
        if let Err(reason) = &folder
            && reason != MISSING
        {
            return Err(reason.clone());
        }
        let verified = self.verified.lock().map_err(|_| FILE)?;
        let mut rows = Vec::with_capacity(LOCAL_MODELS.len());
        for model in LOCAL_MODELS {
            let info = if folder.is_ok() {
                self.metadata(model)?
            } else {
                None
            };
            let current = transfer.as_ref().filter(|x| x.model.id == model.id);
            let valid = info.as_ref().is_some_and(|meta| {
                meta.bytes == model.bytes && verified.get(model.id) == Some(meta)
            });
            rows.push(json!({
                "id": model.id, "name": model.name, "bytes": model.bytes, "file": model.file,
                "installed": info.is_some(), "verified": valid,
                "sizeOK": info.is_some_and(|file| file.bytes == model.bytes),
                "downloading": current.is_some(),
                "received": current.map_or(0, |x| x.bytes.load(Ordering::Relaxed))
            }));
        }
        drop(verified);
        drop(transfer);
        Ok(json!({"models":rows, "runtime":whisperless_speech::local_runtime_available()}))
    }

    pub fn checked(&self, m: &Model) -> Result<PathBuf> {
        let _folder = self.directory(false)?;
        let path = self.dir.join(m.file);
        let current = self.metadata(m)?.ok_or(MISSING)?;
        if current.bytes != m.bytes {
            return Err(CORRUPT.into());
        }
        if self.verified.lock().map_err(|_| FILE)?.get(m.id) == Some(&current) {
            return Ok(path);
        }
        let mut input = open_model(&path).map_err(|_| FILE)?;
        if file_stamp(&input)? != current {
            return Err(CORRUPT.into());
        }
        let mut hash = Sha256::new();
        let mut buf = vec![0u8; 128 * 1024];
        let mut remaining = m.bytes;
        while remaining > 0 {
            let n = input.read(&mut buf).map_err(|_| FILE)?;
            if n == 0 || n as u64 > remaining {
                return Err(CORRUPT.into());
            }
            hash.update(&buf[..n]);
            remaining -= n as u64;
        }
        if !matches_digest(hash, m.sha) || self.metadata(m)?.ok_or(MISSING)? != current {
            return Err(CORRUPT.into());
        }
        self.verified
            .lock()
            .map_err(|_| FILE)?
            .insert(m.id, current);
        Ok(path)
    }

    pub fn ready(&self, id: &str) -> Result<()> {
        self.checked(find(id)?)?;
        if !whisperless_speech::local_runtime_available() {
            return Err(
                "Die lokale Erkennung braucht whisper-cli. Prüfe die Installation von whisper.cpp."
                    .into(),
            );
        }
        Ok(())
    }

    pub fn cancel(&self, id: &str) -> Result<bool> {
        let lock = self.transfer.lock().map_err(|_| BUSY)?;
        if let Some(active) = lock.as_ref().filter(|t| t.model.id == id) {
            active.stop.send_replace(true);
            return Ok(true);
        }
        Ok(false)
    }

    pub fn remove(&self, id: &str) -> Result<()> {
        let m = find(id)?;
        let dir = self.directory(false)?;
        dir.try_lock().map_err(|_| BUSY)?;
        self.metadata(m)?.ok_or(MISSING)?;
        fs::remove_file(self.dir.join(m.file)).map_err(|_| FILE)?;
        self.verified.lock().map_err(|_| FILE)?.remove(m.id);
        Ok(())
    }

    pub fn download(&self, id: &str) -> Result<()> {
        let m = find(id)?;
        let dir = self.directory(true)?;
        dir.try_lock().map_err(|_| BUSY)?;
        self.discard_partial(m);
        if self.metadata(m)?.is_some() {
            self.checked(m)?;
            return Ok(());
        }
        let (stop, mut signal) = watch::channel(false);
        let bytes = Arc::new(AtomicU64::new(0));
        {
            let mut lock = self.transfer.lock().map_err(|_| BUSY)?;
            if lock.is_some() {
                return Err(BUSY.into());
            }
            *lock = Some(Transfer {
                model: m,
                bytes: bytes.clone(),
                stop,
            });
        }
        let result = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .map_err(|_| NETWORK.to_string())
            .and_then(|runtime| {
                runtime.block_on(async {
                    tokio::select! {
                        biased;
                        _=signal.changed()=>Err(CANCELED.into()),
                        result=self.fetch(m,&bytes)=>result,
                    }
                })
            });
        *self.transfer.lock().map_err(|_| BUSY)? = None;
        result
    }

    async fn fetch(&self, m: &Model, bytes: &AtomicU64) -> Result<()> {
        let client = Client::builder()
            .https_only(true)
            .connect_timeout(Duration::from_secs(15))
            .read_timeout(Duration::from_secs(60))
            .timeout(Duration::from_secs(1800))
            .redirect(Policy::custom(|step| {
                if step.previous().len() < 5 && permitted(step.url()) {
                    step.follow()
                } else {
                    step.stop()
                }
            }))
            .build()
            .map_err(|_| NETWORK)?;
        let url = format!("{SOURCES}/{}", m.file);
        let mut response = client.get(url).send().await.map_err(|_| NETWORK)?;
        if response.status() != reqwest::StatusCode::OK || !permitted(response.url()) {
            return Err(NETWORK.into());
        }
        if response.content_length().is_some_and(|n| n != m.bytes) {
            return Err(CORRUPT.into());
        }
        let part = self.partial_path(m);
        let mut options = OpenOptions::new();
        options.write(true).create_new(true);
        #[cfg(unix)]
        options.mode(0o600).custom_flags(libc::O_NOFOLLOW);
        let mut file = options.open(&part).map_err(|_| FILE)?;
        let temp = Partial(part);
        let mut hash = Sha256::new();
        let mut size = 0u64;
        while let Some(chunk) = response.chunk().await.map_err(|_| NETWORK)? {
            size += chunk.len() as u64;
            if size > m.bytes {
                return Err(CORRUPT.into());
            }
            hash.update(&chunk);
            file.write_all(&chunk).map_err(|_| FILE)?;
            bytes.store(size, Ordering::Relaxed);
        }
        if size != m.bytes || !matches_digest(hash, m.sha) {
            return Err(CORRUPT.into());
        }
        file.sync_all().map_err(|_| FILE)?;
        let path = self.dir.join(m.file);
        fs::hard_link(&temp.0, &path).map_err(|_| FILE)?;
        // A Windows unlink can remain pending until the last write handle closes.
        #[cfg(windows)]
        drop(file);
        drop(temp);
        #[cfg(unix)]
        {
            let installed = file_stamp(&file)?;
            self.verified
                .lock()
                .map_err(|_| FILE)?
                .insert(m.id, installed);
        }
        #[cfg(windows)]
        self.checked(m)?;
        Ok(())
    }
}
