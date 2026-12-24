import AppKit

final class InstallView: NSView {
    private var signalTime: TimeInterval = 0.25
    private let instruction = NSTextField(labelWithString: tr("Ziehe Spokello in den Ordner „Programme“."))
    private let message = NSTextField(labelWithString: "")
    private var dragging = false
    private var hover = false
    private var timer: Timer?
    private let source: URL
    private let applications: URL
    private let locations: [URL]
    private let copies: [URL]
    private let running: () -> Bool
    private let confirm: (InstallerCopy.Update) -> Bool
    private var pendingUpdate: InstallerCopy.Update?
    private var installed: URL?
    private(set) var copying = false
    var animating: Bool { timer != nil }

    private static func confirmUpdate(_ update: InstallerCopy.Update) -> Bool {
        let alert = NSAlert()
        if update.migrates {
            alert.messageText = tr("Bisherige Version durch Spokello ersetzen?")
            alert.informativeText = tr(
                "Spokello (Build {1}) ersetzt die bisherige Version (Build {0}). Einstellungen, Diktate und Notizen bleiben erhalten. macOS kann erneut nach Freigaben fragen.",
                update.oldBuild, update.newBuild)
            alert.addButton(withTitle: tr("Abbrechen"))
            alert.addButton(withTitle: tr("Ersetzen")).keyEquivalent = ""
            return alert.runModal() == .alertSecondButtonReturn
        }
        alert.messageText = tr("Spokello aktualisieren?")
        alert.informativeText =
            tr(
                "Build {0} wird durch Build {1} ersetzt. Die Einstellungen und deine Diktate bleiben erhalten.",
                update.oldBuild, update.newBuild)
        alert.addButton(withTitle: tr("Aktualisieren"))
        alert.addButton(withTitle: tr("Abbrechen")).keyEquivalent = "\u{1b}"
        return alert.runModal() == .alertFirstButtonReturn
    }

    private lazy var icon: InstallerSource = InstallerSource(
        frame: iconRect(InstallerArt.source), source: source,
        onDragging: { [weak self] moving in
            self?.dragging = moving
            self?.hover = false
            self?.icon.alphaValue = moving ? 0.38 : 1
            self?.needsDisplay = true
        },
        destination: folder
    )
    private lazy var folder: InstallerDestination = InstallerDestination(
        frame: iconRect(InstallerArt.destination), source: source,
        onHover: { [weak self] active in
            self?.hover = active
            self?.needsDisplay = true
        },
        onInstall: { [weak self] in self?.install() ?? false }
    )

    private func iconRect(_ p: NSPoint) -> NSRect { NSRect(x: p.x - 56, y: p.y - 56, width: 112, height: 112) }

    init(
        source: URL,
        locations: [URL] = InstallerCopy.locations(home: FileManager.default.homeDirectoryForCurrentUser),
        running: @escaping () -> Bool = {
            NSRunningApplication.runningApplications(withBundleIdentifier: "app.whisperless.macos").contains {
                !$0.isTerminated
            }
        },
        confirm: @escaping (InstallerCopy.Update) -> Bool = InstallView.confirmUpdate
    ) {
        self.source = source
        self.running = running
        self.confirm = confirm
        self.locations = locations
        let copies = InstallerCopy.copies(in: locations)
        self.copies = copies
        let existing = copies.first
        applications = existing?.deletingLastPathComponent() ?? locations[0]
        super.init(frame: NSRect(origin: .zero, size: InstallerArt.size))
        instruction.font = .systemFont(ofSize: 16)
        instruction.textColor = InstallerArt.color(0xD9D3E6)
        instruction.frame = NSRect(x: 10, y: 254, width: 620, height: 23)
        instruction.alignment = .center
        addSubview(instruction)
        addSubview(icon)
        addSubview(folder)
        folder.keyEquivalent = "\r"
        folder.focusRingType = .exterior
        message.alignment = .center
        message.font = .systemFont(ofSize: 13)
        message.textColor = InstallerArt.color(0xBEB8CD)
        message.frame = NSRect(x: 10, y: 26, width: 620, height: 22)
        addSubview(message)
        let build = InstallerCopy.build(source)
        if copies.count > 1 {
            block(tr("Mehrere App-Kopien gefunden. Es wurde nichts ersetzt."))
        } else if let existing, let update = InstallerCopy.update(from: existing, to: source, allowMigration: true) {
            pendingUpdate = update
            instruction.stringValue = update.migrates
                ? tr("Ziehe Spokello auf „Programme“, um die bisherige Version zu ersetzen.")
                : tr("Ziehe Spokello zum Aktualisieren auf „Programme“.")
            folder.setAccessibilityLabel(
                update.migrates ? tr("Bisherige Version durch Spokello ersetzen?") : tr("Spokello aktualisieren"))
            icon.allowsExternalCopy = false
            message.stringValue = tr(
                "Build {0} auf {1} aktualisieren · Oder klicke auf den Ordner.", update.oldBuild, update.newBuild)
        } else if let existing, let build, let old = InstallerCopy.build(existing) {
            if old >= build {
                showInstalled(
                    existing,
                    title: old == build
                        ? tr("Build {0} ist bereits installiert.", build)
                        : tr("Ein neuerer Build ist bereits installiert."))
            } else {
                block(tr("Die vorhandene App hat sich geändert. Öffne den Installer erneut."))
            }
        } else if existing != nil || build == nil {
            block(tr("Diese App lässt sich nicht prüfen. Es wurde nichts ersetzt."))
        } else {
            message.stringValue = tr("Oder klicke zum Installieren auf den Ordner.")
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(updateMotion),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil)
    }

    required init?(coder: NSCoder) { nil }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(
            self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        if let window {
            NotificationCenter.default.addObserver(
                self, selector: #selector(updateMotion),
                name: NSWindow.didChangeOcclusionStateNotification, object: window)
        }
        updateMotion()
    }

    @objc private func updateMotion() {
        setMotion(
            visible: window?.occlusionState.contains(.visible) == true,
            reduced: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    func setMotion(visible: Bool, reduced: Bool) {
        timer?.invalidate()
        timer = nil
        needsDisplay = true
        signalTime = 0.25
        guard visible && !reduced else { return }
        let start = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 1.0 / 24, repeats: true) { [weak self] tick in
            guard let self else {
                tick.invalidate()
                return
            }
            self.signalTime = 0.25 + ProcessInfo.processInfo.systemUptime - start
            self.setNeedsDisplay(InstallerArt.signalBounds)
        }
        timer.tolerance = 0.005
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func report(_ text: String) {
        message.stringValue = text
        NSAccessibility.post(element: message, notification: .valueChanged)
    }

    private func block(_ text: String) {
        folder.isEnabled = false
        icon.isEnabled = false
        instruction.stringValue = tr("Installation angehalten")
        report(text)
    }

    private func showInstalled(_ app: URL, title: String) {
        installed = app
        pendingUpdate = nil
        icon.allowsExternalCopy = false
        icon.setAccessibilityLabel(tr("Spokello ist installiert"))
        instruction.stringValue = title
        folder.setAccessibilityLabel(tr("Spokello im Finder zeigen"))
        report(tr("Klicke auf „Programme“, um die App im Finder zu zeigen."))
    }

    private func install() -> Bool {
        guard !copying, folder.isEnabled else { return false }
        if let installed {
            guard InstallerCopy.valid(installed) else {
                block(tr("Die installierte App hat sich geändert. Öffne den Installer erneut."))
                return false
            }
            NSWorkspace.shared.activateFileViewerSelecting([installed])
            return true
        }
        guard !running() else {
            report(Self.quitHint)
            return false
        }
        let update = pendingUpdate
        if let update, !confirm(update) {
            report(tr("Update abgebrochen. Deine Installation bleibt erhalten."))
            return false
        }
        guard !running() else {
            report(Self.quitHint)
            return false
        }
        copying = true
        icon.isEnabled = false
        folder.isEnabled = false
        report(tr("Spokello wird kopiert und geprüft …"))
        DispatchQueue.global(qos: .userInitiated).async { [source, applications, locations, copies, running] in
            let result = Result {
                try InstallerCopy.install(source, into: applications, replacing: update) {
                    !running() && InstallerCopy.copies(in: locations) == copies
                }
            }
            DispatchQueue.main.async { self.finish(result, updating: update != nil) }
        }
        return true
    }

    private static var quitHint: String {
        tr("Beende zuerst die laufende App über die Menüleiste und versuche es erneut.")
    }

    private func finish(_ result: Result<Void, Error>, updating: Bool) {
        copying = false
        folder.isEnabled = true
        icon.isEnabled = true
        do {
            try result.get()
            showInstalled(
                applications.appendingPathComponent(InstallerCopy.name),
                title: updating ? tr("Spokello wurde aktualisiert.") : tr("Spokello wurde installiert."))
        } catch CocoaError.userCancelled {
            if InstallerCopy.copies(in: locations) != copies {
                block(tr("Das Ziel hat sich geändert. Öffne den Installer erneut."))
            } else {
                report(Self.quitHint)
            }
        } catch CocoaError.fileWriteFileExists {
            block(tr("Das Ziel hat sich geändert. Öffne den Installer erneut."))
        } catch CocoaError.fileWriteNoPermission {
            report(tr("Im Programme-Ordner fehlt die Schreibberechtigung."))
        } catch CocoaError.fileReadCorruptFile {
            block(tr("Öffne eine unveränderte Kopie des Installationspakets."))
        } catch InstallerCopy.Recovery.required(let backup) {
            block(tr("Prüfe die gesicherte Kopie im Finder, bevor du fortfährst."))
            NSWorkspace.shared.activateFileViewerSelecting([backup])
        } catch {
            report(tr("Die Installation ist fehlgeschlagen. Prüfe den freien Speicherplatz."))
        }
    }

    private let background = NSImage(size: InstallerArt.size, flipped: false) { _ in
        InstallerArt.backdrop()
        return true
    }

    override func draw(_ dirtyRect: NSRect) {
        background.draw(at: .zero, from: .zero, operation: .copy, fraction: 1)
        InstallerArt.signal(time: signalTime, dragging: dragging, hover: hover)
        if hover {
            let target = NSBezierPath(roundedRect: folder.frame.insetBy(dx: -5, dy: -5), xRadius: 27, yRadius: 27)
            InstallerArt.color(0xB296FF, 0.18).setFill()
            target.fill()
            InstallerArt.color(0xD3BFFF).setStroke()
            target.lineWidth = 2
            target.stroke()
        }
        for (point, title) in [(InstallerArt.source, "Spokello"), (InstallerArt.destination, tr("Programme"))] {
            InstallerArt.text(title, x: point.x, y: 77, size: 15, weight: .medium, ink: 0xF1F6FF)
        }
    }
}

@main @MainActor
private final class InstallerApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow?
    static func main() {
        AppLanguage.system.activate()
        let app = NSApplication.shared
        let delegate = InstallerApp()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let source = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/Spokello.app")
        guard InstallerCopy.valid(source) else {
            let alert = NSAlert()
            alert.messageText = tr("Spokello konnte nicht geprüft werden.")
            alert.informativeText = tr("Öffne eine unveränderte Kopie des Installationspakets.")
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        let menu = NSMenu()
        let submenu = NSMenu()
        menu.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = submenu
        submenu.addItem(
            withTitle: tr("Fenster schließen"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        submenu.addItem(
            withTitle: tr("Installation beenden"), action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q")
        submenu.items.last?.target = NSApp
        NSApp.mainMenu = menu
        let panel = InstallView(source: source)
        let window = NSWindow(
            contentRect: panel.bounds,
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered,
            defer: false)
        window.title = tr("Spokello installieren")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.appearance = NSAppearance(named: .darkAqua)
        window.isMovableByWindowBackground = true
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.contentView = panel
        window.center()
        self.window = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private var copying: Bool { (window?.contentView as? InstallView)?.copying == true }

    func windowShouldClose(_ sender: NSWindow) -> Bool { !copying }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        copying ? .terminateCancel : .terminateNow
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
