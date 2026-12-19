import AppKit
import Carbon.HIToolbox
import SwiftUI

@main
@MainActor
enum WhisperlessApplication {
    static func main() {
        let app = NSApplication.shared
        let delegate = MacDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class MacDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate, NSMenuItemValidation {
    let model = AppModel()
    private var window: NSWindow?
    private var item: NSStatusItem?
    static let idleIcon: NSImage = {
        let icon = NSImage(size: NSSize(width: 19, height: 18), flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.setFillColor(NSColor.black.cgColor)
            context.addPath(SoundSymbol().path(in: rect.insetBy(dx: 0.5, dy: 1)).cgPath)
            context.fillPath()
            return true
        }
        icon.isTemplate = true
        icon.accessibilityDescription = "Whisperless"
        return icon
    }()
    private var locked = false
    private var sleeping = false
    private var displayAsleep = false
    private var sessionInactive = false
    private var loginStart = false
    private var accessWatch: Task<Void, Never>?

    func applicationWillFinishLaunching(_ notification: Notification) {
        if let event = NSAppleEventManager.shared().currentAppleEvent {
            loginStart =
                event.paramDescriptor(forKeyword: AEKeyword(keyAELaunchedAsLogInItem)) != nil
                || event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue
                    == OSType(keyAELaunchedAsLogInItem)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let id = Bundle.main.bundleIdentifier,
            let other = NSRunningApplication.runningApplications(withBundleIdentifier: id)
                .first(where: { $0.processIdentifier != getpid() && !$0.isTerminated && $0.isFinishedLaunching })
        {
            if let url = other.bundleURL {
                NSWorkspace.shared.openApplication(at: url, configuration: .init(), completionHandler: nil)
            }
            NSApp.terminate(nil)
            return
        }
        setMainMenu()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.item = item
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        model.showApp = { [weak self] in self?.show() }
        model.refreshMenu = { [weak self] in self?.updateStatus() }
        let data = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Whisperless", isDirectory: true)
        if loginStart { model.releaseWindowRows() }
        model.start(directory: data)
        if model.startupError.isEmpty && !model.isolated { MacUpdates.shared.start() }
        updateStatus()
        watchSession()
        if loginStart && model.startupError.isEmpty {
            NSApp.setActivationPolicy(.accessory)
        } else {
            show()
        }
    }

    private func setMainMenu() {
        let bar = NSMenu()
        func menu(_ title: String) -> NSMenu {
            let item = NSMenuItem()
            let child = NSMenu(title: title)
            bar.addItem(item)
            item.submenu = child
            return child
        }
        let app = menu("Whisperless")
        app.addItem(
            withTitle: "Über Whisperless", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: "")
        if Self.notices != nil {
            app.addItem(
                withTitle: "Hinweise zu den Rust-Paketen …", action: #selector(showNotices), keyEquivalent: ""
            )
            .target = self
        }
        app.addItem(.separator())
        app.addItem(withTitle: "Einstellungen …", action: #selector(settings), keyEquivalent: ",").target = self
        app.addItem(.separator())
        app.addItem(
            withTitle: "Whisperless ausblenden", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(
            withTitle: "Whisperless beenden", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let file = menu("Ablage")
        file.addItem(withTitle: "Neue Notiz", action: #selector(newNote), keyEquivalent: "n").target = self
        file.addItem(withTitle: "Fenster schließen", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let edit = menu("Bearbeiten")
        edit.addItem(withTitle: "Widerrufen", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Wiederholen", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Ausschneiden", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Kopieren", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Einsetzen", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Alles auswählen", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Suchen …", action: #selector(focusSearch), keyEquivalent: "f").target = self
        let windowMenu = menu("Fenster")
        windowMenu.addItem(
            withTitle: "Im Dock ablegen", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoomen", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        NSApp.windowsMenu = windowMenu
        NSApp.mainMenu = bar
    }

    private var canSearch: Bool {
        guard let window, window.isKeyWindow, window.attachedSheet == nil, !model.isLocked, !model.setup,
            model.startupError.isEmpty
        else { return false }
        return [.history, .notes].contains(model.selected)
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        menuItem.action != #selector(focusSearch) || canSearch
    }

    @objc private func focusSearch() {
        guard canSearch else { return }
        model.searchRequest &+= 1
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        model.refreshPermissions()
        populateStatusMenu(menu)
    }

    private func updateStatus() {
        guard let button = item?.button else { return }
        let systemName: String
        if model.isLocked {
            systemName = "lock.fill"
        } else if !model.startupError.isEmpty {
            systemName = "exclamationmark.triangle"
        } else if model.meeting.active {
            systemName = model.meeting.recording ? "record.circle.fill" : "ellipsis.circle"
        } else if model.phase == .listening {
            systemName = "waveform.circle.fill"
        } else if model.phase == .processing {
            systemName = "ellipsis.circle"
        } else if !model.pending.isEmpty {
            systemName = "text.bubble.fill"
        } else {
            systemName = model.privateMode ? "lock.fill" : "waveform"
        }
        let image =
            systemName == "waveform"
            ? Self.idleIcon : NSImage(systemSymbolName: systemName, accessibilityDescription: "Whisperless")
        image?.isTemplate = true
        button.image = image
        let detail: String
        if model.isLocked {
            detail = "Gesperrt"
        } else if !model.startupError.isEmpty {
            detail = "Start prüfen"
        } else if model.busy, let take = model.active {
            detail = model.status + " · " + (take.probe ? "Probediktat" : take.shortcut.name)
        } else {
            detail = model.status
        }
        button.toolTip = "Whisperless · " + detail
        button.setAccessibilityLabel("Whisperless, " + detail)
    }

    private static var notices: URL? {
        Bundle.main.url(forResource: "ThirdPartyNotices", withExtension: "txt")
    }

    @objc private func showNotices() {
        guard !model.isLocked, let url = Self.notices else { return }
        if !NSWorkspace.shared.open(url) {
            model.report("Die Lizenzhinweise konnten nicht geöffnet werden.", error: true)
        }
    }

    @objc func settings() { model.navigate(.general) }
    @objc func quit() { NSApp.terminate(nil) }
    @objc func newNote() {
        guard model.startupError.isEmpty else {
            show()
            return
        }
        model.noteRequested = true
        model.navigate(.notes)
    }

    static func makeWindow(model: AppModel) -> NSWindow {
        let bounds = NSScreen.main?.visibleFrame.size ?? .init(width: 1100, height: 850)
        let size = NSSize(
            width: min(bounds.width, model.setup ? 874 : 1120), height: min(bounds.height, model.setup ? 724 : 794))
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .resizable, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered,
            defer: false)
        window.title = "Whisperless"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.minSize = NSSize(width: 858, height: 575)
        let host = NSHostingView(rootView: RootView().environmentObject(model))
        host.sizingOptions = []
        window.contentView = host
        window.center()
        return window
    }

    @objc func show() {
        guard !model.isLocked else { return }
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        if window == nil {
            model.prepareForWindowOpen()
            let created = Self.makeWindow(model: model)
            created.delegate = self
            created.setFrameAutosaveName("WhisperlessMain")
            window = created
        }
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        accessWatch?.cancel()
        model.mainVisible = true
        if model.selected == .meetings { model.overlay.dismissMeetingHint() }
        guard model.startupError.isEmpty, !model.isLocked else { return }
        model.updateSystem()
        model.refreshForKeyWindow()
        updateStatus()
    }

    func windowDidResignKey(_ notification: Notification) {
        model.resignMainFocus()
        // When Settings is beside our window, reflect grants and revocations without polling at idle.
        accessWatch?.cancel()
        guard !model.isolated, model.startupError.isEmpty,
            model.setup || [.home, .permissions, .general, .audio].contains(model.selected)
        else { return }
        accessWatch = Task { @MainActor [weak self] in
            for _ in 0..<60 {
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                guard let self, self.window?.isVisible == true, !self.model.mainVisible,
                    !self.model.isLocked, !self.model.closing
                else { return }
                self.model.refreshPermissions()
            }
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        flush()
    }

    func windowWillClose(_ notification: Notification) {
        guard let sender = notification.object as? NSWindow else { return }
        // Release the hosting view and its field editors. The status item and the
        // dictation model outlive the window, including outstanding destination requests.
        sender.delegate = nil
        accessWatch?.cancel()
        accessWatch = nil
        model.prepareForWindowClose()
        sender.contentView = nil
        model.releaseWindowRows()
        window = nil
        if !model.isolated { NSApp.setActivationPolicy(.accessory) }
    }

    private func flush() -> Bool {
        guard !model.noteSession.flush() else { return true }
        model.navigate(.notes)
        model.report(
            "Die Notiz konnte nicht gesichert werden. Prüfe deine Änderungen vor dem Schließen.", error: true)
        return false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return false
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard flush() else { return .terminateCancel }
        guard model.meeting.hasUnsavedContent && !model.isLocked else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Meeting vor dem Beenden sichern?"
        alert.informativeText =
            "Beim Beenden gehen die ungesicherte Aufnahme und alle Einträge dieses Meetings verloren."
        alert.addButton(withTitle: "Zum Meeting")
        alert.addButton(withTitle: "Verwerfen und beenden").hasDestructiveAction = true
        alert.addButton(withTitle: "Abbrechen")
        switch alert.runModal() {
        case .alertSecondButtonReturn: return .terminateNow
        case .alertFirstButtonReturn: if !model.isLocked { model.navigate(.meetings) }
        default: break
        }
        return .terminateCancel
    }
    func applicationWillTerminate(_ notification: Notification) {
        accessWatch?.cancel()
        model.close()
        DistributedNotificationCenter.default().removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        if let item { NSStatusBar.system.removeStatusItem(item) }
        // This notification is sent only once quitting has been accepted, after the save guards.
        MacUpdates.shared.finish()
    }

    private func watchSession() {
        let local = NSWorkspace.shared.notificationCenter
        for name in [
            NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
            NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
            NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification,
            NSWorkspace.didActivateApplicationNotification,
        ] {
            local.addObserver(self, selector: #selector(sessionChanged(_:)), name: name, object: nil)
        }
        for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
            DistributedNotificationCenter.default().addObserver(
                self, selector: #selector(sessionChanged(_:)), name: .init(name), object: nil)
        }
    }

    @objc private func sessionChanged(_ note: Notification) {
        switch note.name {
        case NSWorkspace.didActivateApplicationNotification:
            model.applicationActivated()
            return
        case NSWorkspace.willSleepNotification: sleeping = true
        case NSWorkspace.didWakeNotification: sleeping = false
        case NSWorkspace.screensDidSleepNotification: displayAsleep = true
        case NSWorkspace.screensDidWakeNotification: displayAsleep = false
        case NSWorkspace.sessionDidResignActiveNotification: sessionInactive = true
        case NSWorkspace.sessionDidBecomeActiveNotification: sessionInactive = false
        case .init("com.apple.screenIsLocked"): locked = true
        case .init("com.apple.screenIsUnlocked"): locked = false
        default: return
        }
        let pause = locked || sleeping || displayAsleep || sessionInactive
        guard model.isLocked != pause else { return }
        model.isLocked = pause
        if pause {
            model.suspend()
            _ = model.noteSession.flush()
        } else {
            model.updateSystem()
            if model.startupError.isEmpty {
                model.refreshKeyStatus()
                model.refresh()
            }
        }
        updateStatus()
    }
}
