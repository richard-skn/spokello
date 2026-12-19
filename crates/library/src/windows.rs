//! Windows storage checks shared by the SQLite library and the model store.
use std::{
    ffi::OsStr,
    fs::{self, File, OpenOptions},
    io,
    os::windows::{fs::OpenOptionsExt, io::AsRawHandle},
    path::{Component, Path, Prefix},
};
use windows_sys::Win32::Storage::FileSystem::{
    BY_HANDLE_FILE_INFORMATION, FILE_ATTRIBUTE_DIRECTORY, FILE_ATTRIBUTE_REPARSE_POINT,
    FILE_FLAG_BACKUP_SEMANTICS, FILE_FLAG_OPEN_REPARSE_POINT, FILE_LIST_DIRECTORY,
    FILE_READ_ATTRIBUTES, FILE_SHARE_READ, FILE_SHARE_WRITE, GetFileInformationByHandle,
};

fn denied() -> io::Error {
    io::ErrorKind::PermissionDenied.into()
}

pub fn plain_name(name: &OsStr) -> bool {
    // No alternate data streams or names normalized differently by other Win32 APIs.
    let bytes = name.as_encoded_bytes();
    !bytes.contains(&b':') && !matches!(bytes.last(), None | Some(b'.' | b' '))
}

fn info(file: &File) -> io::Result<BY_HANDLE_FILE_INFORMATION> {
    let mut info = BY_HANDLE_FILE_INFORMATION::default();
    // SAFETY: file owns the handle for the duration of the call, info is writable.
    if unsafe { GetFileInformationByHandle(file.as_raw_handle(), &mut info) } == 0 {
        return Err(io::Error::last_os_error());
    }
    if info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT != 0 {
        return Err(denied());
    }
    Ok(info)
}

/// Inspect the actual open handle. The caller opens with FILE_FLAG_OPEN_REPARSE_POINT.
pub fn file_info(file: &File) -> io::Result<BY_HANDLE_FILE_INFORMATION> {
    let info = info(file)?;
    if info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY != 0 || !file.metadata()?.is_file() {
        return Err(denied());
    }
    Ok(info)
}

/// Only accept local drive paths. Pin each parent while opening the next component
/// so a junction cannot redirect creation. New directories inherit the profile ACL.
pub fn open_directory(path: &Path, create: bool) -> io::Result<File> {
    let mut components = path.components();
    let Some(Component::Prefix(prefix)) = components.next() else {
        return Err(denied());
    };
    if !matches!(prefix.kind(), Prefix::Disk(_) | Prefix::VerbatimDisk(_))
        || components.next() != Some(Component::RootDir)
    {
        return Err(denied());
    }
    let mut current = std::path::PathBuf::from(prefix.as_os_str());
    current.push(r"\");
    let mut parent = None;
    for component in components {
        let Component::Normal(name) = component else {
            return Err(denied());
        };
        if !plain_name(name) {
            return Err(denied());
        }
        current.push(name);
        if create
            && current == path
            && let Err(error) = fs::create_dir(&current)
            && error.kind() != io::ErrorKind::AlreadyExists
        {
            return Err(error);
        }
        let directory = OpenOptions::new()
            .access_mode(FILE_READ_ATTRIBUTES | FILE_LIST_DIRECTORY)
            .share_mode(FILE_SHARE_READ | FILE_SHARE_WRITE)
            .custom_flags(FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT)
            .open(&current)?;
        if info(&directory)?.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY == 0 {
            return Err(denied());
        }
        parent = Some(directory);
    }
    parent.ok_or_else(denied)
}
