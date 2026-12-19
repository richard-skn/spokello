use crate::Result;
use std::{env, os::windows::ffi::OsStrExt, ptr};
use windows_sys::{
    Win32::{
        Foundation::{ERROR_FILE_NOT_FOUND, ERROR_SUCCESS},
        System::Registry::*,
    },
    core::{PCWSTR, w},
};

const RUN: PCWSTR = w!(r"Software\Microsoft\Windows\CurrentVersion\Run");
const NAME: PCWSTR = w!("Whisperless");
const FAILED: &str = "Windows konnte den Autostart für dein Konto nicht ändern.";
const FOREIGN: &str =
    "Der bestehende Autostart-Eintrag gehört zu einem anderen Pfad und bleibt erhalten.";

fn command() -> Result<Vec<u16>> {
    let path = env::current_exe().map_err(|_| FAILED)?;
    let mut units = vec![b'"' as u16];
    units.extend(path.as_os_str().encode_wide());
    units.extend("\" --background\0".encode_utf16());
    if units.len() > 260 {
        return Err("Der Installationspfad ist für den Windows-Autostart zu lang.".into());
    }
    Ok(units)
}

fn read(expected: &[u16]) -> Result<bool> {
    let mut value = [0u16; 261];
    let mut bytes = size_of_val(&value) as u32;
    // SAFETY: both names are constant null-terminated UTF-16 strings. Only the
    // current user's own fixed value is read, into a bounded UTF-16 buffer.
    let status = unsafe {
        RegGetValueW(
            HKEY_CURRENT_USER,
            RUN,
            NAME,
            RRF_RT_REG_SZ | RRF_NOEXPAND,
            ptr::null_mut(),
            value.as_mut_ptr().cast(),
            &mut bytes,
        )
    };
    match status {
        ERROR_FILE_NOT_FOUND => Ok(false),
        ERROR_SUCCESS if bytes as usize == size_of_val(expected) && value.starts_with(expected) => {
            Ok(true)
        }
        _ => Err(FOREIGN.into()),
    }
}

pub fn autostart_enabled() -> bool {
    command().and_then(|v| read(&v)).unwrap_or(false)
}

pub fn set_autostart(enabled: bool) -> Result<()> {
    let cmd = command()?;
    if enabled == read(&cmd)? {
        return Ok(());
    }
    // SAFETY: the value includes the final NUL and the count is in bytes. A
    // changed or foreign value fails the preflight above and is never replaced.
    let status = unsafe {
        if enabled {
            RegSetKeyValueW(
                HKEY_CURRENT_USER,
                RUN,
                NAME,
                REG_SZ,
                cmd.as_ptr().cast(),
                size_of_val(cmd.as_slice()) as u32,
            )
        } else {
            RegDeleteKeyValueW(HKEY_CURRENT_USER, RUN, NAME)
        }
    };
    if status == ERROR_SUCCESS && read(&cmd)? == enabled {
        Ok(())
    } else {
        Err(FAILED.into())
    }
}
