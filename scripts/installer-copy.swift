import Darwin
import Foundation
import Security

enum InstallerCopy {
    static let name = "Spokello.app"
    // Older updaters verify this key in the signed bundle before installing.
    static let versionKey = "WhisperlessVersion"
    private static let legacyName = "Whisperless.app"
    private static let directoryFlags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC

    static func locations(home: URL) -> [URL] {
        [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            home.appendingPathComponent("Applications", isDirectory: true),
        ]
    }

    // Treat broken links and unreadable destinations as occupied, never as space for a new app.
    static func copies(in locations: [URL]) -> [URL] {
        locations.flatMap { directory in
            [name, legacyName].map { directory.appendingPathComponent($0, isDirectory: true) }
        }.filter { url in
            var info = stat()
            return lstat(url.path, &info) == 0 || errno != ENOENT
        }
    }

    fileprivate struct DirectoryID: Equatable {
        let device: dev_t
        let inode: ino_t

        init?(_ directory: Int32, _ path: String) {
            var info = stat()
            guard fstatat(directory, path, &info, AT_SYMLINK_NOFOLLOW) == 0,
                info.st_mode & S_IFMT == S_IFDIR
            else { return nil }
            device = info.st_dev
            inode = info.st_ino
        }
    }

    fileprivate struct App: Equatable {
        let id: DirectoryID
        let filename: String
        let build: Int
        let codeHash: Data
        let updateRequirement: SecRequirement?
    }

    struct Update {
        fileprivate let installed: App
        fileprivate let source: App
        var oldBuild: Int { installed.build }
        var newBuild: Int { source.build }
        var migrates: Bool { installed.filename == InstallerCopy.legacyName }
    }

    enum Recovery: Error {
        case required(URL)
    }

    static func valid(_ app: URL) -> Bool { build(app) != nil }
    static func build(_ app: URL) -> Int? { inspect(app)?.build }

    // Keep this exact pair across the confirmation dialog, even if another copy has the same build.
    static func update(from installed: URL, to source: URL, allowMigration: Bool = false) -> Update? {
        let filename = allowMigration && installed.lastPathComponent == legacyName ? legacyName : name
        guard let old = inspect(installed, named: filename),
            let new = inspect(source, matching: old.updateRequirement), old.build < new.build
        else { return nil }
        return Update(installed: old, source: new)
    }

    // The caller supplies the embedded app. A valid ad-hoc signature alone does not identify a publisher.
    private static func inspect(
        _ source: URL, named filename: String = name, payload: String? = nil, matching previous: SecRequirement? = nil
    ) -> App? {
        guard source.isFileURL, source.lastPathComponent == filename else { return nil }
        // Only while the two directories are swapped can a payload have the other bundle's filename.
        let bundle = payload ?? filename
        let product = bundle == legacyName ? "Whisperless" : "Spokello"
        let fd = open(source.path, directoryFlags)
        guard fd >= 0 else { return nil }
        defer { close(fd) }

        let contents = source.appendingPathComponent("Contents")
        let buildInfo = contents.appendingPathComponent("Resources/Build.txt")
        var code: SecStaticCode?
        var requirement: SecRequirement?
        var signing: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        guard let id = DirectoryID(fd, "."), (try? checkFiles(source)) != nil,
            FileManager.default.isExecutableFile(atPath: contents.appendingPathComponent("MacOS/" + product).path),
            SecStaticCodeCreateWithPath(source as CFURL, [], &code) == errSecSuccess, let code,
            SecRequirementCreateWithString("identifier \"app.whisperless.macos\"" as CFString, [], &requirement)
                == errSecSuccess, let requirement,
            SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess,
            SecCodeCopySigningInformation(code, [], &signing) == errSecSuccess,
            let signing = signing as? [String: Any],
            let codeFlags = signing[kSecCodeInfoFlags as String] as? UInt32,
            let hash = signing[kSecCodeInfoUnique as String] as? Data,
            let info = signing[kSecCodeInfoPList as String] as? [String: Any],
            info["CFBundleIdentifier"] as? String == "app.whisperless.macos",
            info["CFBundlePackageType"] as? String == "APPL",
            info["CFBundleName"] as? String == product,
            info["CFBundleDisplayName"] as? String == product,
            info["CFBundleExecutable"] as? String == product,
            let number = info["CFBundleVersion"] as? String, let build = Int(number),
            build > 0, String(build) == number,
            let short = info["CFBundleShortVersionString"] as? String, !short.isEmpty,
            let version = info[versionKey] as? String,
            version == short || version.hasPrefix(short + "-") || version.hasPrefix(short + "+"),
            let stamp = try? String(contentsOf: buildInfo, encoding: .utf8),
            stamp.hasPrefix("\(product) \(version) (release)\n"),
            id == DirectoryID(AT_FDCWD, source.path)
        else { return nil }
        if bundle == legacyName {
            guard build < 10, short == "0.1.0",
                version.range(
                    of: #"^0\.1\.0-alpha\.\#(build)(?:\+local\.[1-9][0-9]{0,2})?\z"#,
                    options: .regularExpression) != nil
            else { return nil }
        } else if build < 10 { return nil }
        if let previous, SecStaticCodeCheckValidity(code, flags, previous) != errSecSuccess { return nil }
        // Ad-hoc requirements contain the old code hash. Allow the first migration, then
        // use the installed app's own requirement so a renewed Developer ID still works.
        var updateRequirement: SecRequirement?
        if codeFlags & SecCodeSignatureFlags.adhoc.rawValue == 0 {
            guard SecCodeCopyDesignatedRequirement(code, [], &updateRequirement) == errSecSuccess,
                updateRequirement != nil
            else { return nil }
        }
        return App(id: id, filename: bundle, build: build, codeHash: hash, updateRequirement: updateRequirement)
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

    static func install(
        _ source: URL, into directory: URL, replacing update: Update? = nil, canReplace: () -> Bool = { true }
    ) throws {
        guard geteuid() != 0, directory.isFileURL else { throw CocoaError(.fileWriteNoPermission) }
        guard let original = inspect(source), update == nil || update?.source == original else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let target = open(directory.path, directoryFlags)
        guard target >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        defer { close(target) }
        var volume = statfs()
        guard fstatfs(target, &volume) == 0, volume.f_flags & UInt32(MNT_LOCAL) != 0 else {
            throw CocoaError(.fileWriteNoPermission)
        }

        let temporary = ".spokello-install-" + UUID().uuidString
        guard mkdirat(target, temporary, 0o700) == 0, let stageID = DirectoryID(target, temporary)
        else { throw CocoaError(.fileWriteNoPermission) }
        defer {
            if DirectoryID(target, temporary) == stageID { unlinkat(target, temporary, AT_REMOVEDIR) }
        }
        let stage = openat(target, temporary, directoryFlags)
        guard stage >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        defer { close(stage) }
        var stagingInfo = stat()
        guard DirectoryID(stage, ".") == stageID, fstat(stage, &stagingInfo) == 0,
            stagingInfo.st_uid == geteuid(), stagingInfo.st_mode & 0o077 == 0
        else { throw CocoaError(.fileWriteNoPermission) }
        let copy = directory.appendingPathComponent(temporary).appendingPathComponent(name)
        let files = FileManager.default
        // Own the bundle directory before copying so even a partial copy can be safely removed.
        guard mkdirat(stage, name, 0o700) == 0, var disposable = DirectoryID(stage, name)
        else { throw CocoaError(.fileWriteNoPermission) }
        defer {
            if disposable == DirectoryID(stage, name) {
                removefileat(stage, name, nil, UInt32(REMOVEFILE_RECURSIVE))
            }
        }
        let from = open(source.path, directoryFlags)
        guard from >= 0 else { throw CocoaError(.fileReadCorruptFile) }
        defer { close(from) }
        let to = openat(stage, name, directoryFlags)
        guard to >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        defer { close(to) }
        guard DirectoryID(from, ".") == original.id, DirectoryID(to, ".") == disposable
        else { throw CocoaError(.fileReadCorruptFile) }
        for child in try files.contentsOfDirectory(at: source, includingPropertiesForKeys: nil) {
            try files.copyItem(at: child, to: copy.appendingPathComponent(child.lastPathComponent))
        }
        // Preserve bundle-level permissions and extended attributes, including quarantine.
        guard fcopyfile(from, to, nil, UInt32(COPYFILE_METADATA)) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        guard let staged = inspect(copy, matching: update?.installed.updateRequirement),
            staged.id == disposable, staged.codeHash == original.codeHash,
            files.contentsEqual(atPath: source.path, andPath: copy.path)
        else {
            throw CocoaError(.fileReadCorruptFile)
        }

        let currentName = update?.installed.filename ?? name
        let destination = directory.appendingPathComponent(currentName)
        // Serialize cooperating installers, then recheck the selected pair and the other app name.
        guard flock(target, LOCK_EX | LOCK_NB) == 0 else { throw CocoaError(.fileWriteFileExists) }
        if let update {
            guard inspect(destination, named: currentName) == update.installed
            else { throw CocoaError(.fileWriteFileExists) }
        }
        guard canReplace() else { throw CocoaError(.userCancelled) }
        var other = stat()
        guard fstatat(target, currentName == name ? legacyName : name, &other, AT_SYMLINK_NOFOLLOW) != 0,
            errno == ENOENT, DirectoryID(target, currentName) == update?.installed.id,
            DirectoryID(stage, name) == staged.id
        else { throw CocoaError(.fileWriteFileExists) }
        let flags = (update == nil ? RENAME_EXCL : RENAME_SWAP) | RENAME_NOFOLLOW_ANY
        guard renameatx_np(stage, name, target, currentName, UInt32(flags)) == 0 else {
            if errno == EEXIST || errno == ENOENT || errno == ELOOP { throw CocoaError(.fileWriteFileExists) }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        guard let update else { return }

        // Verify both sides before changing the old filename. An unexpected Spokello.app must
        // never be overwritten. Until the exclusive rename succeeds a swap restores the original.
        guard inspect(copy, payload: currentName) == update.installed,
            inspect(destination, named: currentName, payload: name) == staged,
            !update.migrates || renameatx_np(target, currentName, target, name, UInt32(RENAME_EXCL | RENAME_NOFOLLOW_ANY)) == 0
        else {
            guard DirectoryID(target, currentName) == staged.id,
                renameatx_np(stage, name, target, currentName, UInt32(RENAME_SWAP | RENAME_NOFOLLOW_ANY)) == 0,
                DirectoryID(stage, name) == staged.id
            else { throw Recovery.required(copy) }
            throw CocoaError(.fileWriteFileExists)
        }
        guard DirectoryID(target, name) == staged.id else { throw Recovery.required(copy) }
        disposable = update.installed.id
    }
}
