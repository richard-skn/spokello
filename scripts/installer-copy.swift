import Darwin
import Foundation
import Security

enum InstallerCopy {
    private static let name = "Whisperless.app"
    private static let directoryFlags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC

    // The caller supplies the embedded app. A valid ad-hoc signature alone does not identify a publisher.
    static func valid(_ source: URL) -> Bool {
        guard source.isFileURL, source.lastPathComponent == name else { return false }
        let fd = open(source.path, directoryFlags)
        guard fd >= 0 else { return false }
        defer { close(fd) }

        let contents = source.appendingPathComponent("Contents")
        var code: SecStaticCode?
        var requirement: SecRequirement?
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        guard (try? checkFiles(source)) != nil,
            let data = try? Data(contentsOf: contents.appendingPathComponent("Info.plist")),
            let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
            info["CFBundleIdentifier"] as? String == "app.whisperless.macos",
            info["CFBundlePackageType"] as? String == "APPL",
            info["CFBundleName"] as? String == "Whisperless",
            info["CFBundleDisplayName"] as? String == "Whisperless",
            info["CFBundleExecutable"] as? String == "Whisperless",
            FileManager.default.isExecutableFile(atPath: contents.appendingPathComponent("MacOS/Whisperless").path),
            SecStaticCodeCreateWithPath(source as CFURL, [], &code) == errSecSuccess, let code,
            SecRequirementCreateWithString("identifier \"app.whisperless.macos\"" as CFString, [], &requirement)
                == errSecSuccess, let requirement
        else { return false }
        return SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
    }

    private static func checkFiles(_ folder: URL) throws {
        let children = try FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.fileResourceTypeKey])
        for item in children {
            switch try item.resourceValues(forKeys: [.fileResourceTypeKey]).fileResourceType {
            case .directory: try checkFiles(item)
            case .regular: break
            default: throw CocoaError(.fileReadCorruptFile)
            }
        }
    }

    static func install(_ source: URL, into directory: URL) throws {
        guard geteuid() != 0, directory.isFileURL else { throw CocoaError(.fileWriteNoPermission) }
        guard valid(source) else { throw CocoaError(.fileReadCorruptFile) }
        let target = open(directory.path, directoryFlags)
        guard target >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        defer { close(target) }
        var volume = statfs()
        guard fstatfs(target, &volume) == 0, volume.f_flags & UInt32(MNT_LOCAL) != 0 else {
            throw CocoaError(.fileWriteNoPermission)
        }

        let temporary = ".whisperless-install-" + UUID().uuidString
        guard mkdirat(target, temporary, 0o700) == 0 else { throw CocoaError(.fileWriteNoPermission) }
        defer { unlinkat(target, temporary, AT_REMOVEDIR) }
        let stage = openat(target, temporary, directoryFlags)
        guard stage >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        defer { close(stage) }
        var stagingInfo = stat()
        guard fstat(stage, &stagingInfo) == 0, stagingInfo.st_uid == geteuid(), stagingInfo.st_mode & 0o077 == 0
        else { throw CocoaError(.fileWriteNoPermission) }
        let copy = directory.appendingPathComponent(temporary).appendingPathComponent(name)
        let files = FileManager.default
        defer { removefileat(stage, name, nil, UInt32(REMOVEFILE_RECURSIVE)) }
        try files.copyItem(at: source, to: copy)
        guard valid(copy), files.contentsEqual(atPath: source.path, andPath: copy.path) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        // Publish the verified directory in one step, even if another install raced us.
        guard renameatx_np(stage, name, target, name, UInt32(RENAME_EXCL)) == 0 else {
            if errno == EEXIST { throw CocoaError(.fileWriteFileExists) }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }
}
