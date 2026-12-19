use std::{
    fs::{File, OpenOptions},
    io::Read,
    os::windows::fs::OpenOptionsExt,
    path::{Path, PathBuf},
};
use whisperless_library::windows::{file_info, open_directory, plain_name};
use windows_sys::Win32::Storage::FileSystem::{FILE_FLAG_OPEN_REPARSE_POINT, FILE_SHARE_READ};

pub(super) fn regular_file(path: &Path) -> Option<(File, File)> {
    if !plain_name(path.file_name()?) {
        return None;
    }
    let folder = open_directory(path.parent()?, false).ok()?;
    let file = OpenOptions::new()
        .read(true)
        .share_mode(FILE_SHARE_READ)
        .custom_flags(FILE_FLAG_OPEN_REPARSE_POINT)
        .open(path)
        .ok()?;
    let info = file_info(&file).ok()?;
    if info.nNumberOfLinks != 1 || (info.nFileSizeHigh == 0 && info.nFileSizeLow == 0) {
        return None;
    }
    Some((file, folder))
}

pub(super) fn runtime(app: &Path) -> Option<PathBuf> {
    let cli = app.parent()?.join("whisper-cli.exe");
    let mut magic = [0; 2];
    let (mut file, _folder) = regular_file(&cli)?;
    file.read_exact(&mut magic).ok()?;
    (magic == *b"MZ").then_some(cli)
}
