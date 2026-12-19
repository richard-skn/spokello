import AppKit

private final class InstallView: NSView {
    private let start = ProcessInfo.processInfo.systemUptime
    private let message = NSTextField(labelWithString: "")
    private var dragging = false
    private var hover = false
    private var timer: Timer?
    private let source: URL
    private let applications = URL(fileURLWithPath: "/Applications", isDirectory: true)
    private var alreadyPresent: Bool {
        let own = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
        return [applications, own].contains { base in
            FileManager.default.fileExists(atPath: base.appendingPathComponent("Whisperless.app").path)
        }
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

    init(source: URL) {
        self.source = source
        super.init(frame: NSRect(origin: .zero, size: InstallerArt.size))
        let instruction = NSTextField(labelWithString: InstallerArt.instruction)
        instruction.font = .systemFont(ofSize: 16)
        instruction.textColor = InstallerArt.color(0xC4D2EB)
        instruction.frame = NSRect(x: 10, y: 254, width: 620, height: 23)
        instruction.alignment = .center
        addSubview(instruction)
        addSubview(icon)
        addSubview(folder)
        folder.keyEquivalent = "\r"
        folder.focusRingType = .exterior
        message.alignment = .center
        message.font = .systemFont(ofSize: 13)
        message.textColor = InstallerArt.color(0xB5C2DB)
        message.frame = NSRect(x: 10, y: 26, width: 620, height: 22)
        addSubview(message)
        if alreadyPresent {
            message.stringValue = "Whisperless ist bereits installiert."
        } else {
            message.stringValue = "Oder klicke zum Installieren auf den Ordner."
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
        timer?.invalidate()
        timer = nil
        needsDisplay = true
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
            window?.occlusionState.contains(.visible) == true
        else { return }
        let timer = Timer(timeInterval: 1.0 / 24, repeats: true) { [weak self] _ in
            self?.setNeedsDisplay(NSRect(x: 204, y: 92, width: 212, height: 138))
        }
        timer.tolerance = 0.005
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func install() -> Bool {
        func report(_ text: String) {
            message.stringValue = text
            NSAccessibility.post(element: message, notification: .valueChanged)
        }
        guard !alreadyPresent else {
            report("Schon installiert. Die vorhandene App bleibt unverändert.")
            return false
        }
        do {
            try InstallerCopy.install(source, into: applications)
            report("Installiert. Du kannst Whisperless jetzt aus „Programme“ öffnen.")
            return true
        } catch CocoaError.fileWriteFileExists {
            report("Das Ziel ist belegt. Es wurde nichts ersetzt.")
        } catch CocoaError.fileWriteNoPermission {
            report("Schreibrecht fehlt. Verwende die DMG-Datei im Finder.")
        } catch CocoaError.fileReadCorruptFile {
            report("App-Prüfung fehlgeschlagen. Öffne ein unverändertes Installationspaket.")
        } catch {
            report("Die Installation ist fehlgeschlagen. Prüfe den freien Speicherplatz.")
        }
        return false
    }

    private let background = NSImage(size: InstallerArt.size, flipped: false) { _ in
        InstallerArt.backdrop()
        return true
    }

    override func draw(_ dirtyRect: NSRect) {
        background.draw(at: .zero, from: .zero, operation: .copy, fraction: 1)
        let elapsed = timer == nil ? 0.25 : ProcessInfo.processInfo.systemUptime - start
        InstallerArt.signal(time: elapsed, dragging: dragging, hover: hover)
        if hover {
            let target = NSBezierPath(roundedRect: folder.frame.insetBy(dx: -5, dy: -5), xRadius: 27, yRadius: 27)
            InstallerArt.color(0x73BFFF, 0.18).setFill()
            target.fill()
            InstallerArt.color(0x96CFFF).setStroke()
            target.lineWidth = 2
            target.stroke()
        }
        for (point, title) in [(InstallerArt.source, "Whisperless"), (InstallerArt.destination, "Programme")] {
            InstallerArt.text(title, x: point.x, y: 77, size: 15, weight: .medium, ink: 0xF1F6FF)
        }
    }
}

@main @MainActor
private final class InstallerApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow?
    static func main() {
        let app = NSApplication.shared
        let delegate = InstallerApp()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let source = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/Whisperless.app")
        guard InstallerCopy.valid(source) else {
            let alert = NSAlert()
            alert.messageText = "Whisperless konnte nicht geprüft werden."
            alert.informativeText = "Öffne eine unveränderte Kopie des Installationspakets."
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        let menu = NSMenu()
        let submenu = NSMenu()
        menu.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = submenu
        submenu.addItem(
            withTitle: "Fenster schließen", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        submenu.addItem(
            withTitle: "Installation beenden", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        submenu.items.last?.target = NSApp
        NSApp.mainMenu = menu
        let panel = InstallView(source: source)
        let window = NSWindow(
            contentRect: panel.bounds,
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "Whisperless installieren"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.appearance = NSAppearance(named: .darkAqua)
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.contentView = panel
        window.center()
        self.window = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
