//! Windows Credential Manager. Generic credentials are scoped to this local user's sessions.
use windows_sys::Win32::{
    Foundation::{ERROR_NOT_FOUND, GetLastError},
    Security::Credentials::{
        CRED_PERSIST_LOCAL_MACHINE, CRED_TYPE_GENERIC, CREDENTIALW, CredDeleteW, CredFree,
        CredReadW, CredWriteW,
    },
};
use zeroize::{Zeroize, Zeroizing};

pub(super) const SERVICE: &str = "app.whisperless.windows.openai";
const UNAVAILABLE: &str = "Kein Zugriff auf die Windows-Anmeldeinformationsverwaltung.";

fn target(service: &str) -> Vec<u16> {
    service.encode_utf16().chain([0]).collect()
}

pub(super) fn get(service: &str) -> Result<Option<Zeroizing<Vec<u8>>>, String> {
    let name = target(service);
    let mut ptr = std::ptr::null_mut();
    // SAFETY: name is NUL-terminated, ptr is writable, and the returned allocation
    // including its blob is valid until the single matching CredFree below.
    unsafe {
        if CredReadW(name.as_ptr(), CRED_TYPE_GENERIC, 0, &mut ptr) == 0 {
            return if GetLastError() == ERROR_NOT_FOUND {
                Ok(None)
            } else {
                Err(UNAVAILABLE.into())
            };
        }
        let item = ptr.as_ref().ok_or(UNAVAILABLE)?;
        let len = item.CredentialBlobSize as usize;
        let result = if len == 0 || item.CredentialBlob.is_null() {
            Err(UNAVAILABLE.into())
        } else {
            let bytes = std::slice::from_raw_parts_mut(item.CredentialBlob, len);
            let key = (len <= super::MAX_KEY_BYTES).then(|| Zeroizing::new(bytes.to_vec()));
            bytes.zeroize();
            key.map(Some).ok_or_else(|| UNAVAILABLE.to_owned())
        };
        CredFree(ptr.cast());
        result
    }
}

pub(super) fn save(service: &str, key: &[u8]) -> Result<(), String> {
    let mut name = target(service);
    let mut account: Vec<_> = super::account(service).encode_utf16().chain([0]).collect();
    let item = CREDENTIALW {
        Type: CRED_TYPE_GENERIC,
        Persist: CRED_PERSIST_LOCAL_MACHINE,
        TargetName: name.as_mut_ptr(),
        UserName: account.as_mut_ptr(),
        CredentialBlob: key.as_ptr().cast_mut(),
        CredentialBlobSize: key.len() as u32,
        ..Default::default()
    };
    // SAFETY: CredWriteW reads the buffers synchronously. The generic blob is length-delimited.
    if unsafe { CredWriteW(&item, 0) } == 0 {
        return Err(UNAVAILABLE.into());
    }
    Ok(())
}

pub(super) fn erase(service: &str) -> Result<(), String> {
    let name = target(service);
    // SAFETY: name is NUL-terminated and valid through the call.
    if unsafe {
        CredDeleteW(name.as_ptr(), CRED_TYPE_GENERIC, 0) == 0 && GetLastError() != ERROR_NOT_FOUND
    } {
        return Err(UNAVAILABLE.into());
    }
    Ok(())
}
