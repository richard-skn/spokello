import Foundation

/// The picker confirms the destination. Write privately from the first byte
/// even in a shared folder, and replace a previous file only after the write.
enum PrivateExport {
    static func write(_ data: Data, to url: URL) throws {
        guard url.isFileURL else { throw CocoaError(.fileWriteInvalidFileName) }
        let parent = url.deletingLastPathComponent()
        let folder = open(parent.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        guard folder >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        defer { close(folder) }
        let name = url.lastPathComponent
        var old = stat()
        let exists = fstatat(folder, name, &old, AT_SYMLINK_NOFOLLOW) == 0
        guard exists ? (old.st_mode & S_IFMT) == S_IFREG : errno == ENOENT else {
            throw CocoaError(.fileWriteNoPermission)
        }
        let temp = ".spokello-" + UUID().uuidString
        let fd = openat(folder, temp, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, mode_t(0o600))
        guard fd >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var moved = false
        defer { if !moved { unlinkat(folder, temp, 0) } }
        try file.write(contentsOf: data)
        try file.close()
        if exists {
            var current = stat()
            guard fstatat(folder, name, &current, AT_SYMLINK_NOFOLLOW) == 0,
                current.st_ino == old.st_ino, current.st_dev == old.st_dev,
                renameat(folder, temp, folder, name) == 0
            else { throw CocoaError(.fileWriteUnknown) }
        } else {
            guard renameatx_np(folder, temp, folder, name, UInt32(RENAME_EXCL)) == 0 else {
                throw CocoaError(.fileWriteUnknown)
            }
        }
        moved = true
    }
}
