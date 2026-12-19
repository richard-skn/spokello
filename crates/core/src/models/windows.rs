use super::{FILE, MISSING, Model, Models, Result};
use std::{
    fs::{self, File, OpenOptions},
    io,
    os::windows::{fs::OpenOptionsExt, io::AsRawHandle},
    path::Path,
};
use whisperless_library::windows::{file_info, open_directory};
use windows_sys::Win32::Storage::FileSystem::{
    FILE_BASIC_INFO, FILE_FLAG_OPEN_REPARSE_POINT, FILE_SHARE_READ, FILE_SHARE_WRITE,
    FileBasicInfo, GetFileInformationByHandleEx,
};

#[derive(PartialEq, Eq, Clone, Copy)]
pub(super) struct Stamp {
    pub(super) bytes: u64,
    identity: (u32, u32, u32),
    changed: i64,
    modified: i64,
}

pub(super) fn file_stamp(file: &File) -> Result<Stamp> {
    let info = file_info(file).map_err(|_| FILE)?;
    let mut basic = FILE_BASIC_INFO::default();
    // SAFETY: the file handle and the correctly sized output are live for the entire call.
    if info.nNumberOfLinks != 1
        || unsafe {
            GetFileInformationByHandleEx(
                file.as_raw_handle(),
                FileBasicInfo,
                (&raw mut basic).cast(),
                size_of::<FILE_BASIC_INFO>() as u32,
            )
        } == 0
    {
        return Err(FILE.into());
    }
    Ok(Stamp {
        bytes: (u64::from(info.nFileSizeHigh) << 32) | u64::from(info.nFileSizeLow),
        identity: (
            info.dwVolumeSerialNumber,
            info.nFileIndexHigh,
            info.nFileIndexLow,
        ),
        changed: basic.ChangeTime,
        modified: basic.LastWriteTime,
    })
}

pub(super) fn open_model(path: &Path) -> io::Result<File> {
    OpenOptions::new()
        .read(true)
        .share_mode(FILE_SHARE_READ)
        .custom_flags(FILE_FLAG_OPEN_REPARSE_POINT)
        .open(path)
}

// LockFileEx needs a regular file. Pin the checked directory while holding its lock file.
pub(super) struct Directory {
    _folder: File,
    lock: File,
}

impl Directory {
    pub(super) fn try_lock(&self) -> std::result::Result<(), fs::TryLockError> {
        self.lock.try_lock()
    }
}

impl Models {
    pub(super) fn directory(&self, create: bool) -> Result<Directory> {
        let folder = open_directory(&self.dir, create).map_err(|e| {
            if e.kind() == io::ErrorKind::NotFound {
                MISSING
            } else {
                FILE
            }
        })?;
        let lock = OpenOptions::new()
            .read(true)
            .write(true)
            .create(true)
            .truncate(false)
            .share_mode(FILE_SHARE_READ | FILE_SHARE_WRITE)
            .custom_flags(FILE_FLAG_OPEN_REPARSE_POINT)
            .open(self.dir.join(".whisperless.lock"))
            .map_err(|_| FILE)?;
        if file_info(&lock).map_err(|_| FILE)?.nNumberOfLinks != 1 {
            return Err(FILE.into());
        }
        Ok(Directory {
            _folder: folder,
            lock,
        })
    }

    pub(super) fn metadata(&self, m: &Model) -> Result<Option<Stamp>> {
        match open_model(&self.dir.join(m.file)) {
            Ok(file) => file_stamp(&file).map(Some),
            Err(error) if error.kind() == io::ErrorKind::NotFound => Ok(None),
            Err(_) => Err(FILE.into()),
        }
    }

    pub(super) fn discard_partial(&self, model: &Model) {
        let path = self.partial_path(model);
        let Ok(file) = open_model(&path) else { return };
        let Ok(part) = file_info(&file) else { return };
        let size = (u64::from(part.nFileSizeHigh) << 32) | u64::from(part.nFileSizeLow);
        if size > model.bytes {
            return;
        }
        let linked = part.nNumberOfLinks == 2
            && open_model(&self.dir.join(model.file))
                .and_then(|dest| file_info(&dest))
                .is_ok_and(|dest| {
                    dest.dwVolumeSerialNumber == part.dwVolumeSerialNumber
                        && dest.nFileIndexHigh == part.nFileIndexHigh
                        && dest.nFileIndexLow == part.nFileIndexLow
                });
        drop(file);
        if part.nNumberOfLinks == 1 || linked {
            let _ = fs::remove_file(path);
        }
    }
}
