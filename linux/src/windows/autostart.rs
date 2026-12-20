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
const NAME: PCWSTR = w!("Spokello");
const LEGACY: PCWSTR = w!("Whisperless");
const FAILED: &str = "Windows konnte den Autostart für dein Konto nicht ändern.";
const FOREIGN: &str =
    "Der bestehende Autostart-Eintrag gehört zu einem anderen Pfad und bleibt erhalten.";

fn command() -> Result<Vec<u16>> {
    let path = env::current_exe().map_err(|_| FAILED)?;
    let mut units = vec![b'"' as u16];
    units.extend(path.as_os_str().encode_wide());
    units.extend("\" --background\0".encode_utf16());
    if units.len() > 260 {
        return Err(tr!("Der Installationspfad ist für den Windows-Autostart zu lang.").into());
    }
    Ok(units)
}

fn read(name: PCWSTR, expected: &[u16]) -> Result<bool> {
    let mut value = [0u16; 261];
    let mut bytes = size_of_val(&value) as u32;
    // SAFETY: both names are constant null-terminated UTF-16 strings. Only the
    // current user's own fixed value is read, into a bounded UTF-16 buffer.
    let status = unsafe {
        RegGetValueW(
            HKEY_CURRENT_USER,
            RUN,
            name,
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
    command().is_ok_and(|cmd| {
        [NAME, LEGACY]
            .iter()
            .any(|&name| read(name, &cmd) == Ok(true))
    })
}

pub fn set_autostart(enabled: bool) -> Result<()> {
    let cmd = command()?;
    // Keep an existing entry under its original name. Renaming a Run value could
    // circumvent a user's decision to disable it in Windows startup settings.
    let active = [NAME, LEGACY].map(|name| (name, read(name, &cmd)));
    if active.iter().any(|(_, state)| *state == Ok(true)) {
        if !enabled {
            for (name, state) in active {
                if state == Ok(true) {
                    // SAFETY: only delete a fixed value with our exact command.
                    if !read(name, &cmd)?
                        || unsafe { RegDeleteKeyValueW(HKEY_CURRENT_USER, RUN, name) }
                            != ERROR_SUCCESS
                        || read(name, &cmd)?
                    {
                        return Err(FAILED.into());
                    }
                }
            }
        }
        return Ok(());
    }
    for (_, state) in active {
        state?;
    }
    if !enabled {
        return Ok(());
    }
    // SAFETY: the value includes the final NUL and the count is in bytes.
    let status = unsafe {
        RegSetKeyValueW(
            HKEY_CURRENT_USER,
            RUN,
            NAME,
            REG_SZ,
            cmd.as_ptr().cast(),
            size_of_val(cmd.as_slice()) as u32,
        )
    };
    if status == ERROR_SUCCESS && read(NAME, &cmd)? {
        Ok(())
    } else {
        Err(FAILED.into())
    }
}
