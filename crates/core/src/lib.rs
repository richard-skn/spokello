//! Local Rust coordinator. Platform clients own windows and hardware handles.
//! The in-process C interface uses owned JSON results and borrowed buffers.
//! All network work runs on a worker thread, never in the audio callback.
mod diagnostics;
mod engine;
mod gestures;
mod layout;
mod meeting_audio;
pub use meeting_audio::meeting_tail_bytes;
mod meeting_site;
pub use meeting_site::meeting_platform;
mod models;
pub use models::LOCAL_MODELS;
mod safety;
mod update;
mod vault;
#[cfg(target_os = "linux")]
mod vault_linux;
mod wording;

pub use engine::Engine;
use serde_json::{Value, json};
pub use spokello_speech::{BATCH_MODELS, CHAT_MODELS, TEXT_MODELS, text_credential_model};
use std::{
    ffi::{CStr, CString, c_char},
    panic::{AssertUnwindSafe, catch_unwind},
    path::Path,
    ptr, slice,
    sync::OnceLock,
};
#[cfg(target_os = "linux")]
pub use update::linux::{install_linux_update, installed_linux_app, receive_linux_update};
pub use vault::{
    exists as has_key, exists_for as has_model_key, remove as remove_key,
    remove_for as remove_model_key,
};
use zeroize::Zeroize;

/// Decide from the speech route alone, never from an optional text provider.
pub fn openai_speech(model: &str) -> bool {
    spokello_speech::provider_for_model(model).as_deref() == Ok("openai")
}

/// Local test artifacts keep the public package version and update counter.
/// Only an explicit numeric build suffix can enter the UI or a support report.
pub fn display_version() -> String {
    let base = env!("CARGO_PKG_VERSION");
    match option_env!("SPOKELLO_LOCAL_REVISION").or(option_env!("WHISPERLESS_LOCAL_REVISION")) {
        Some(r)
            if (1..=3).contains(&r.len())
                && !r.starts_with('0')
                && r.bytes().all(|b| b.is_ascii_digit()) =>
        {
            format!("{base}+local.{r}")
        }
        _ => base.to_owned(),
    }
}

static APP: OnceLock<Engine> = OnceLock::new();
const UNAVAILABLE: &str = "Spokello ist noch nicht eingerichtet.";
const INVALID: &str = "Ungültige Anfrage an die lokale App.";
type ApiResult = Result<Value, String>;

fn app() -> Result<&'static Engine, String> {
    APP.get().ok_or_else(|| UNAVAILABLE.into())
}

// Keep internal details and untrusted input out of panic/error messages.
fn reply(action: impl FnOnce() -> ApiResult) -> *mut c_char {
    let response = match catch_unwind(AssertUnwindSafe(action)) {
        Ok(Ok(value)) => json!({"value":value}),
        Ok(Err(error)) => {
            let code = spokello_speech::failure_code(&error);
            json!({"error":error,"failureCode":code})
        }
        Err(_) => {
            json!({"error":"Die Aktion wurde sicherheitshalber abgebrochen. Bitte neu starten."})
        }
    };
    CString::new(response.to_string()).map_or(ptr::null_mut(), CString::into_raw)
}

unsafe fn input<'a>(p: *const c_char) -> Result<&'a str, String> {
    if p.is_null() {
        return Err(INVALID.into());
    }
    // SAFETY: the bridge passes an immutable, NUL-terminated UTF-8 string for the duration of this call.
    unsafe { CStr::from_ptr(p) }
        .to_str()
        .map_err(|_| INVALID.into())
}

/// # Safety
/// Both strings must remain valid and NUL-terminated until return.
/// Release the result with sp_free.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sp_call(operation: *const c_char, args: *const c_char) -> *mut c_char {
    reply(|| {
        let (op, arg) = unsafe { (input(operation)?, input(args)?) };
        let data: Value = serde_json::from_str(arg).map_err(|_| INVALID)?;
        if op == "open" {
            let folder = Path::new(data["directory"].as_str().ok_or(INVALID)?);
            if !folder.is_absolute() || folder.is_symlink() {
                return Err(INVALID.into());
            }
            let engine = Engine::open(&folder.join("library.sqlite3"))?;
            APP.set(engine)
                .map_err(|_| "Die Bibliothek ist bereits geöffnet.")?;
            return Ok(json!(true));
        }
        app()?.call(op, data)
    })
}

/// Validate the chosen model before replacing the OS credential. Call on a worker thread.
pub fn validate_and_save_key(token: &str, model: &str) -> Result<(), String> {
    vault::replace_for(model, token, |key| spokello_speech::check_key(key, model))
}

/// Check the OS credential without opening the local dictation library.
pub fn check_saved_key(model: &str) -> Result<(), String> {
    vault::with_model_key(model, |key| spokello_speech::check_key(key, model))
}

/// # Safety
/// key and model are UTF-8 strings borrowed only during this call. Release the result with sp_free.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sp_validate_key(key: *const c_char, model: *const c_char) -> *mut c_char {
    reply(|| {
        let (token, model) = unsafe { (input(key)?, input(model)?) };
        validate_and_save_key(token, model)?;
        Ok(json!(true))
    })
}

/// # Safety
/// Both pointers borrow their respective byte counts for this call only.
/// A zero result preserves the original boundary on malformed input.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sp_meeting_tail_bytes(
    before: *const u8,
    left: usize,
    after: *const u8,
    right: usize,
) -> usize {
    if before.is_null() || after.is_null() || left.max(right) > safety::MAX_SAMPLES * 2 {
        return 0;
    }
    catch_unwind(|| unsafe {
        meeting_tail_bytes(
            slice::from_raw_parts(before, left),
            slice::from_raw_parts(after, right),
        )
    })
    .unwrap_or(0)
}

/// # Safety
/// id is a C string. pcm points to length bytes of little-endian signed mono PCM.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sp_append(id: *const c_char, pcm: *const u8, length: usize) -> i32 {
    catch_unwind(|| {
        if pcm.is_null() || length > safety::MAX_SAMPLES * 2 {
            return 2;
        }
        let (Ok(engine), Ok(name)) = (app(), unsafe { input(id) }) else {
            return 2;
        };
        engine.feed(name, unsafe { slice::from_raw_parts(pcm, length) })
    })
    .unwrap_or(2)
}

/// # Safety
/// id is a C string. count must point to a writable size_t.
/// On success release the returned buffer with sp_free_samples using the returned sample count.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sp_samples(id: *const c_char, count: *mut usize) -> *mut i16 {
    if count.is_null() {
        return ptr::null_mut();
    }
    unsafe {
        *count = 0;
    }
    catch_unwind(|| {
        let (Ok(engine), Ok(name)) = (app(), unsafe { input(id) }) else {
            return ptr::null_mut();
        };
        let Ok(buffer) = engine.samples(name) else {
            return ptr::null_mut();
        };
        if buffer.is_empty() {
            return ptr::null_mut();
        }
        unsafe {
            *count = buffer.len();
        }
        Box::into_raw(buffer.into_boxed_slice()).cast::<i16>()
    })
    .unwrap_or(ptr::null_mut())
}

/// # Safety
/// p and count must be an unmodified result of sp_samples. Only call once.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sp_free_samples(p: *mut i16, count: usize) {
    if !p.is_null() {
        let mut samples = unsafe { Box::from_raw(ptr::slice_from_raw_parts_mut(p, count)) };
        samples.zeroize();
    }
}

/// # Safety
/// p must be an unmodified output of sp_call or sp_validate_key. Only call once.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sp_free(p: *mut c_char) {
    if !p.is_null() {
        let mut bytes = unsafe { CString::from_raw(p) }.into_bytes_with_nul();
        bytes.zeroize();
    }
}
