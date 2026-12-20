//! Each speech provider owns a separate credential. No access token crosses back to the UI.
use zeroize::Zeroizing;

#[cfg(target_os = "linux")]
use crate::vault_linux as backend;
#[cfg(target_os = "macos")]
use macos as backend;
#[cfg(windows)]
mod windows;
#[cfg(windows)]
use windows as backend;

pub(super) const MAX_KEY_BYTES: usize = 512;

#[cfg(target_os = "macos")]
mod macos {
    use security_framework::{
        base::Error,
        passwords::{self, PasswordOptions},
    };
    use zeroize::Zeroizing;

    pub(super) const SERVICE: &str = "app.whisperless.macos.openai";
    const NOT_FOUND: i32 = -25300;

    fn query(service: &str) -> PasswordOptions {
        // A local login keychain item also works for the ad-hoc signed development build.
        let mut options = PasswordOptions::new_generic_password(service, super::account(service));
        options.set_access_synchronized(Some(false));
        options
    }

    fn explain(err: Error) -> String {
        match err.code() {
            NOT_FOUND => {
                "Bitte zuerst unter Anbieter den passenden API-Schlüssel hinterlegen.".into()
            }
            -128 | -25293 | -25308 => {
                "Kein Zugriff auf den Schlüsselbund. Entsperre ihn und erlaube Spokello den Zugriff.".into()
            }
            _ => format!(
                "Der Schlüsselbund ist nicht verfügbar (macOS {}).",
                err.code()
            ),
        }
    }

    pub(super) fn get(service: &str) -> Result<Option<Zeroizing<Vec<u8>>>, String> {
        match passwords::generic_password(query(service)) {
            Ok(bytes) => Ok(Some(Zeroizing::new(bytes))),
            Err(err) if err.code() == NOT_FOUND => Ok(None),
            Err(err) => Err(explain(err)),
        }
    }

    pub(super) fn save(service: &str, key: &[u8]) -> Result<(), String> {
        passwords::set_generic_password_options(key, query(service)).map_err(explain)
    }

    pub(super) fn erase(service: &str) -> Result<(), String> {
        match passwords::delete_generic_password_options(query(service)) {
            Err(e) if e.code() != NOT_FOUND => Err(explain(e)),
            _ => Ok(()),
        }
    }
}

fn valid(key: &[u8]) -> bool {
    (16..=MAX_KEY_BYTES).contains(&key.len()) && key.iter().all(u8::is_ascii_graphic)
}

// Service names are derived only from the speech adapter's fixed allowlist.
// The previous OpenAI item retains its service and case-sensitive account name.
fn service(model: &str) -> Result<String, String> {
    let provider = whisperless_speech::credential_provider(model)?;
    Ok(format!(
        "{}{provider}",
        backend::SERVICE.trim_end_matches("openai")
    ))
}

pub(super) fn account(service: &str) -> &str {
    match service.rsplit('.').next() {
        Some("openai") | None => "OpenAI",
        Some(name) => name,
    }
}

fn read(model: &str) -> Result<Option<Zeroizing<Vec<u8>>>, String> {
    let entry = backend::get(&service(model)?)?;
    if entry.as_deref().is_some_and(|key| !valid(key)) {
        return Err("Der gespeicherte Schlüssel ist ungültig. Bitte ersetze ihn.".into());
    }
    Ok(entry)
}

pub fn exists() -> Result<bool, String> {
    exists_for("gpt-transcribe")
}

pub fn exists_for(model: &str) -> Result<bool, String> {
    Ok(read(model)?.is_some())
}

// A Keychain prompt can outlive the dictation. Only the lookup runs on
// this worker. No audio, action or continuation can be sent after a timeout.
#[cfg(target_os = "macos")]
fn request_key(model: &str) -> Result<Option<Zeroizing<Vec<u8>>>, String> {
    use std::{
        sync::{Mutex, mpsc},
        thread,
        time::Duration,
    };
    use whisperless_speech::KEY_WAIT;
    static LOOKUP: Mutex<()> = Mutex::new(());
    let (send, receive) = mpsc::channel();
    let model = model.to_owned();
    thread::Builder::new()
        .name("credential-lookup".into())
        .spawn(move || {
            // Do not accumulate prompts after an ignored system dialog.
            let result = match LOOKUP.try_lock() {
                Ok(_guard) => read(&model),
                Err(_) => Err(KEY_WAIT.to_owned()),
            };
            // On timeout the receiver is gone, so the late result is zeroized.
            let _ = send.send(result);
        })
        .map_err(|_| KEY_WAIT)?;
    receive
        .recv_timeout(Duration::from_secs(12))
        .map_err(|_| KEY_WAIT)?
}

#[cfg(not(target_os = "macos"))]
use read as request_key;

pub fn with_model_key<T>(
    model: &str,
    job: impl FnOnce(&str) -> Result<T, String>,
) -> Result<T, String> {
    let token = request_key(model)?
        .ok_or("Hinterlege den passenden API-Schlüssel oder entsperre den Schlüsselbund.")?;
    job(std::str::from_utf8(&token).map_err(|_| "Der Schlüsselbundeintrag ist ungültig.")?)
}

pub fn replace_for(
    model: &str,
    key: &str,
    validate: impl FnOnce(&str) -> Result<(), String>,
) -> Result<(), String> {
    let service = service(model)?;
    let key = key.trim();
    if !valid(key.as_bytes()) {
        return Err("Der Schlüssel ist unvollständig oder enthält Leerzeichen.".into());
    }
    validate(key)?;
    backend::save(&service, key.as_bytes())
}

pub fn remove() -> Result<(), String> {
    remove_for("gpt-transcribe")
}

pub fn remove_for(model: &str) -> Result<(), String> {
    backend::erase(&service(model)?)
}
