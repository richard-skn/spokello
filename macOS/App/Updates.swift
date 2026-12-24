import AppKit
import CryptoKit
import Darwin

/// Only the Rust verifier produces a receipt. Never accept archives from open events,
/// command line arguments, defaults or a helper process.
struct MacUpdate: Equatable {
    let version: String
    let build: Int
    let sha256: String
    let archive: URL
}

struct InstalledRelease {
    let version: String
    let changes: [Fields]

    var bullets: [String] {
        changes.compactMap { $0[AppLanguage.current.rawValue] as? String ?? $0["en"] as? String }
    }
}

struct MacUpdateTarget {
    private let application: URL
    private let cache: URL
    let version: String
    let build: Int
    private let locations: [URL]
    private let original: Identity?
    private static let directoryFlags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC

    private struct Identity: Equatable {
        let device: dev_t
        let inode: ino_t

        init(_ info: stat) {
            device = info.st_dev
            inode = info.st_ino
        }
    }

    static var running: Self? {
        let bundle = Bundle.main
        guard bundle.bundleIdentifier == "app.whisperless.macos",
            let info = bundle.infoDictionary,
            info.string("CFBundleExecutable") == "Spokello",
            let build = Int(info.string("CFBundleVersion")), build >= 10,
            let version = info[InstallerCopy.versionKey] as? String,
            let stamp = bundle.url(forResource: "Build", withExtension: "txt"),
            (try? String(contentsOf: stamp, encoding: .utf8))?.hasPrefix("Spokello \(version) (release)\n") == true
        else { return nil }
        return Self(
            application: bundle.bundleURL, home: FileManager.default.homeDirectoryForCurrentUser,
            version: version, build: build)
    }

    init(application: URL, home: URL, version: String, build: Int) {
        self.application = application
        self.version = version
        self.build = build
        cache = home.appendingPathComponent("Library/Caches/app.whisperless.macos/Updates", isDirectory: true)
        locations = InstallerCopy.locations(home: home)
        let allowed = locations.map { $0.appendingPathComponent(InstallerCopy.name, isDirectory: true).path }
        original = allowed.contains(application.path) ? Self.identity(application) : nil
    }

    private static func identity(_ application: URL) -> Identity? {
        let folder = open(application.deletingLastPathComponent().path, directoryFlags)
        guard folder >= 0 else { return nil }
        defer { close(folder) }
        var parent = stat()
        var app = stat()
        guard getuid() == geteuid(), getuid() != 0, fstat(folder, &parent) == 0,
            parent.st_uid == getuid() || parent.st_uid == 0, parent.st_mode & 0o002 == 0,
            faccessat(folder, ".", W_OK | X_OK, 0) == 0,
            fstatat(folder, InstallerCopy.name, &app, AT_SYMLINK_NOFOLLOW) == 0,
            app.st_mode & S_IFMT == S_IFDIR, app.st_uid == getuid(), app.st_mode & 0o022 == 0
        else { return nil }
        return Identity(app)
    }

    var writable: Bool {
        original != nil && original == Self.identity(application)
            && InstallerCopy.copies(in: locations).map(\.path) == [application.path]
    }

    // Launch Services would otherwise reactivate the departing process. Only the fixed
    // application path and this process's PID are passed as positional arguments.
    func reopenAfterExit() throws {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.environment = ["PATH": "/usr/bin:/bin"]
        task.arguments = [
            "-c", """
            n=0
            while kill -0 "$1" 2>/dev/null; do
                [ "$n" -lt 300 ] || exit 1
                /bin/sleep 0.1
                n=$((n + 1))
            done
            exec /usr/bin/open "$2"
            """, "spokello-restart", String(getpid()), application.path,
        ]
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        try task.run()
    }

    func release(_ result: Fields) throws -> MacUpdate? {
        if result.string("status") == "current" { return nil }
        let name = result.string("version")
        let sha = result.string("sha256")
        let next = result.int("build")
        guard result.string("status") == "ready", next > build, name != version,
            (5...96).contains(name.utf8.count), name.utf8.allSatisfy(Self.versionCharacter),
            sha.utf8.count == 64, sha.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
        else { throw CocoaError(.fileReadCorruptFile) }
        let archive = cache.appendingPathComponent("Spokello-\(name)-macos-arm64.zip", isDirectory: false)
        guard archive.path == result.string("path") else { throw CocoaError(.fileReadInvalidFileName) }
        return MacUpdate(version: name, build: next, sha256: sha, archive: archive)
    }

    private static func versionCharacter(_ byte: UInt8) -> Bool {
        (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte)
            || byte == 45 || byte == 46 || byte == 43
    }

    // An ad-hoc code signature alone is not proof of origin. Ask Rust to verify the
    // publisher's signed cached manifest again, without any network access during quit.
    func apply(_ update: MacUpdate, cached: () throws -> Fields, canReplace: () -> Bool) throws {
        guard writable, canReplace(), try release(cached()) == update else { throw CocoaError(.userCancelled) }
        let folder = open(cache.path, Self.directoryFlags)
        guard folder >= 0 else { throw CocoaError(.fileReadNoPermission) }
        defer { close(folder) }
        var directory = stat()
        guard fstat(folder, &directory) == 0, directory.st_uid == getuid(), directory.st_mode & 0o777 == 0o700
        else { throw CocoaError(.fileReadNoPermission) }
        let file = update.archive.lastPathComponent
        let input = openat(folder, file, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard input >= 0 else { throw CocoaError(.fileReadNoPermission) }
        defer { close(input) }
        var info = stat()
        guard fstat(input, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1,
            info.st_uid == getuid(), info.st_mode & 0o777 == 0o600, info.st_size > 0, info.st_size <= 512 << 20
        else { throw CocoaError(.fileReadNoPermission) }

        let work = ".apply-" + UUID().uuidString
        var created = stat()
        guard mkdirat(folder, work, 0o700) == 0, fstatat(folder, work, &created, AT_SYMLINK_NOFOLLOW) == 0,
            created.st_mode & S_IFMT == S_IFDIR, created.st_uid == getuid(), created.st_mode & 0o077 == 0
        else { throw CocoaError(.fileWriteNoPermission) }
        defer {
            var current = stat()
            if fstatat(folder, work, &current, AT_SYMLINK_NOFOLLOW) == 0, Identity(created) == Identity(current) {
                removefileat(folder, work, nil, UInt32(REMOVEFILE_RECURSIVE))
            }
        }

        let staging = cache.appendingPathComponent(work, isDirectory: true)
        try extract(input, size: info.st_size, sha256: update.sha256, into: staging)
        let source = staging.appendingPathComponent(InstallerCopy.name, isDirectory: true)
        guard try FileManager.default.contentsOfDirectory(atPath: staging.path) == [InstallerCopy.name],
            let pair = InstallerCopy.update(from: application, to: source),
            pair.oldBuild == build, pair.newBuild == update.build,
            try Self.metadata(application).string(InstallerCopy.versionKey) == version,
            try Self.compatible(source, version: update.version)
        else { throw CocoaError(.fileReadCorruptFile) }
        try InstallerCopy.install(source, into: application.deletingLastPathComponent(), replacing: pair) {
            writable && canReplace()
        }

        var remaining = stat()
        if fstatat(folder, file, &remaining, AT_SYMLINK_NOFOLLOW) == 0, Identity(info) == Identity(remaining) {
            unlinkat(folder, file, 0)
        }
    }

    private static func metadata(_ application: URL) throws -> Fields {
        let data = try Data(contentsOf: application.appendingPathComponent("Contents/Info.plist"))
        return try PropertyListSerialization.propertyList(from: data, format: nil) as? Fields ?? [:]
    }

    private static func compatible(_ source: URL, version: String) throws -> Bool {
        let details = try metadata(source)
        let minimum = details.string("LSMinimumSystemVersion")
        let system = ProcessInfo.processInfo.operatingSystemVersion
        let running = "\(system.majorVersion).\(system.minorVersion).\(system.patchVersion)"
        return details.string(InstallerCopy.versionKey) == version && !minimum.isEmpty
            && running.compare(minimum, options: .numeric) != .orderedAscending
            && Bundle(url: source)?.executableArchitectures?.contains(
                NSNumber(value: NSBundleExecutableArchitectureARM64)) == true
    }

    // Hash exactly what the extractor sees. Its input is an anonymous, private file:
    // another writer cannot swap the ZIP by name between verification and extraction.
    private func extract(_ fd: Int32, size: off_t, sha256: String, into directory: URL) throws {
        let snapshot = directory.appendingPathComponent("archive").path
        let output = open(snapshot, O_CREAT | O_EXCL | O_NOFOLLOW_ANY | O_RDWR | O_CLOEXEC, 0o600)
        guard output >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        defer { close(output) }
        guard unlink(snapshot) == 0 else { throw CocoaError(.fileWriteNoPermission) }
        let file = FileHandle(fileDescriptor: output, closeOnDealloc: false)
        let input = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        var hash = SHA256()
        var bytes = 0
        while let part = try input.read(upToCount: 512 * 1024), !part.isEmpty {
            guard bytes != 0 || part.starts(with: [0x50, 0x4b, 0x03, 0x04]), bytes + part.count <= size
            else { throw CocoaError(.fileReadCorruptFile) }
            bytes += part.count
            hash.update(data: part)
            try file.write(contentsOf: part)
        }
        guard bytes == size, hash.finalize().map({ String(format: "%02x", $0) }).joined() == sha256
        else { throw CocoaError(.fileReadCorruptFile) }
        try file.seek(toOffset: 0)
        let tar = Process()
        tar.executableURL = URL(fileURLWithPath: "/usr/bin/bsdtar")
        tar.arguments = [
            "-xf", "-", "-C", directory.path, "--safe-writes", "--no-same-owner", "--no-same-permissions",
            "--no-acls", "--no-fflags", "--no-xattrs", "--no-mac-metadata",
        ]
        tar.environment = ["PATH": "/usr/bin:/bin", "LANG": "C"]
        tar.standardInput = file
        tar.standardOutput = FileHandle.nullDevice
        tar.standardError = FileHandle.nullDevice
        try tar.run()
        tar.waitUntilExit()
        guard tar.terminationReason == .exit, tar.terminationStatus == 0 else {
            throw CocoaError(.fileReadCorruptFile)
        }
    }
}

@MainActor
final class MacUpdates: ObservableObject {
    static let shared = MacUpdates(target: .running)

    private let target: MacUpdateTarget?
    private var timer: Timer?
    private var revision = 0
    private var started = false
    @Published private var pending: MacUpdate?
    @Published private(set) var installed: InstalledRelease?
    @Published var showChanges = false
    private(set) var restartRequested = false
    @Published private(set) var checking = false
    @Published private(set) var automatic = true
    @Published private(set) var privateGitHub = false
    @Published private(set) var manualDownload = false
    @Published private(set) var awaitingApproval = false
    @Published private var statusText: () -> String = { tr("Für lokale Testversionen sind Updates deaktiviert.") }
    var status: String { statusText() }
    var available: Bool { target != nil }
    var readyVersion: String? {
        started && !checking && !manualDownload ? pending?.version : nil
    }

    private init(target: MacUpdateTarget?) {
        self.target = target
        guard target != nil else { return }
        let defaults = UserDefaults.standard
        automatic = defaults.object(forKey: "automaticUpdates") as? Bool ?? true
        privateGitHub = defaults.bool(forKey: "privateGitHubUpdates")
        statusText = { tr("Noch nicht geprüft.") }
    }

    func start() {
        guard available, !started else { return }
        started = true
        configure()
    }

    func openedWindow(configured: Bool) {
        guard started, installed == nil, let target,
            let result = try? Core.object(
                "desktopRelease", ["configured": configured, "build": target.build, "version": target.version]),
            let changes = result["changes"] as? [Fields]
        else { return }
        installed = InstalledRelease(version: target.version, changes: changes)
        showChanges = result.flag("updated")
    }

    func setAutomatic(_ enabled: Bool) {
        guard started else { return }
        automatic = enabled
        UserDefaults.standard.set(enabled, forKey: "automaticUpdates")
        configure()
    }

    func setPrivateGitHub(_ enabled: Bool) {
        guard started, privateGitHub != enabled else { return }
        privateGitHub = enabled
        UserDefaults.standard.set(enabled, forKey: "privateGitHubUpdates")
        configure(explicitCheck: true)
    }

    private func configure(explicitCheck: Bool = false) {
        revision += 1
        timer?.invalidate()
        pending = nil
        awaitingApproval = false
        manualDownload = false
        statusText = { tr("Automatische Updates sind ausgeschaltet.") }
        guard automatic else {
            // A manual download from an earlier session is still available offline.
            check(cacheOnly: !explicitCheck)
            return
        }
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.check() }
        }
        timer?.tolerance = 600
        check()
    }

    func check(cacheOnly: Bool = false) {
        guard let target, started, !checking else { return }
        checking = true
        if !cacheOnly { statusText = { tr("GitHub wird geprüft …") } }
        let token = revision
        let useLogin = privateGitHub
        Task {
            let result = await Task.detached(priority: .utility) { () throws -> (MacUpdate?, Bool) in
                if cacheOnly {
                    return (try? target.release(Core.object("cachedUpdate")), true)
                }
                do {
                    return (try target.release(Core.object("checkUpdate", ["privateGitHub": useLogin])), false)
                } catch {
                    // The signed cache can still be installed explicitly while offline.
                    guard let cached = try? target.release(Core.object("cachedUpdate")) else { throw error }
                    return (cached, true)
                }
            }.result
            checking = false
            guard started else { return }
            guard token == revision else {
                check(cacheOnly: !automatic)
                return
            }
            pending = nil
            manualDownload = false
            awaitingApproval = false
            switch result {
            case .failure:
                statusText = {
                    useLogin
                        ? tr("Prüfung fehlgeschlagen. Prüfe Verbindung und GitHub-Anmeldung.")
                        : tr("Prüfung fehlgeschlagen. Prüfe Verbindung und GitHub-Zugriff.")
                }
            case .success((nil, true)):
                statusText = { tr("Automatische Updates sind ausgeschaltet.") }
            case .success((nil, false)):
                let date = Date()
                statusText = {
                    tr(
                        "Aktuell · {0}",
                        date.formatted(
                            .dateTime.year().month(.abbreviated).day().hour().minute().locale(AppLanguage.locale)))
                }
            case .success((let update?, let fromCache)):
                pending = update
                if !target.writable || UserDefaults.standard.string(forKey: "failedUpdate") == update.sha256 {
                    manualDownload = true
                    statusText = { tr("{0} ist verfügbar. Bitte installiere es manuell.", update.version) }
                } else if automatic && !fromCache {
                    approve()
                } else {
                    awaitingApproval = true
                    statusText = { tr("{0} ist geladen. macOS kann erneut nach Freigaben fragen.", update.version) }
                }
            }
        }
    }

    func approve() {
        guard let pending, !manualDownload, !checking else { return }
        awaitingApproval = false
        statusText = {
            tr("{0} wird beim Beenden installiert. macOS kann erneut nach Freigaben fragen.", pending.version)
        }
    }

    func restart() {
        guard readyVersion != nil, !restartRequested else { return }
        restartRequested = true
        defer { restartRequested = false }
        NSApp.terminate(nil)
    }

    // Called only after the delegate has flushed the editor and accepted the restart.
    // A failed recheck cancels termination and keeps the current app available.
    func installForRestart() -> Bool {
        guard let target, let pending, readyVersion != nil else { return false }
        do {
            try install(target, pending)
        } catch {
            self.pending = nil
            statusText = { tr("Das Update konnte nicht installiert werden. Prüfe erneut.") }
            return false
        }
        self.pending = nil
        do {
            try target.reopenAfterExit()
        } catch {
            let alert = NSAlert()
            alert.messageText = tr("Update installiert. Öffne Spokello erneut.")
            alert.runModal()
        }
        return true
    }

    private func install(_ target: MacUpdateTarget, _ update: MacUpdate) throws {
        try target.apply(
            update, cached: { try Core.object("cachedUpdate") },
            canReplace: {
                !NSRunningApplication.runningApplications(withBundleIdentifier: "app.whisperless.macos")
                    .contains { $0.processIdentifier != getpid() && !$0.isTerminated }
            })
        UserDefaults.standard.removeObject(forKey: "failedUpdate")
    }

    func finish() {
        guard started else { return }
        started = false
        timer?.invalidate()
        guard let target, let pending, !checking, !manualDownload, !awaitingApproval else { return }
        do {
            try install(target, pending)
        } catch CocoaError.userCancelled {
            // Expired manifest, changed destination or another instance. Try again on the next launch.
        } catch {
            // Avoid endlessly retrying an installation that macOS denied. Offer the installer instead.
            UserDefaults.standard.set(pending.sha256, forKey: "failedUpdate")
        }
    }
}
