import AppKit
import SwiftUI

/// This entry point replaces Main.swift and StatusMenu.swift only in the design build.
@MainActor
extension SetupSession: NSApplicationDelegate {
    func start(in directory: URL) {
        precondition(MacUpdateTarget.running == nil)
        model.start(directory: directory, isolated: true)
        precondition(model.isolated)
        guard model.startupError.isEmpty else { return }
        model.devices = [.init(uid: "demo", name: "Spokello Dev")]
        model.defaultMicrophoneName = "Spokello Dev"
        model.loadLocalModels()
        model.prefs.interfaceLanguage = .initial.resolved()
        model.prefs.languages = []
        model.prefs.selectModel("local/small")
        guard Bundle.main.bundleIdentifier == "app.whisperless.macos.dev",
            let saved = UserDefaults.standard.dictionary(forKey: "simulation")
        else { return }
        model.setup = false
        model.prefs = Preferences.read()
        model.micPermission = saved["microphone"] as? Bool == true ? .authorized : .notDetermined
        model.granted = saved["insertion"] as? Bool == true
        model.inputAccess = saved["keyboard"] as? Bool == true
        model.setAutostart(saved["login"] as? Bool == true)
        let installed = Set(saved["models"] as? [String] ?? [])
        for item in model.local.rows where installed.contains(item.id) { model.devInstall(item) }
        model.storedProviders = Set(saved["providers"] as? [String] ?? []).intersection(SpeechCatalog.providers)
        original = saved["original"] as? Bool == true
        model.prefs.choosingRoute = saved["route"] as? Bool == true
        model.setup = saved["setup"] as? Bool ?? true
    }

    func showSetup(original: Bool) {
        guard model.noteSession.flush() else {
            model.navigate(.notes)
            return
        }
        self.original = original
        go(.language)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if model.noteSession.flush() { return .terminateNow }
        model.navigate(.notes)
        return .terminateCancel
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) {
        defer { model.close() }
        guard model.isolated, model.startupError.isEmpty,
            Bundle.main.bundleIdentifier == "app.whisperless.macos.dev"
        else { return }
        // Preferences uses the bundle's own standard defaults domain.
        model.prefs.store()
        UserDefaults.standard.set(
            [
                "microphone": model.hasMic, "insertion": model.granted, "keyboard": model.inputAccess,
                "login": model.autostart == .enabled, "models": model.local.rows.filter(\.verified).map(\.id),
                "providers": Array(model.storedProviders), "original": original, "setup": model.setup,
                "route": model.prefs.choosingRoute == true,
            ] as [String: Any], forKey: "simulation")
    }
}

struct DevWindow: View {
    @ObservedObject var session: SetupSession
    @EnvironmentObject private var model: AppModel
    @UIState private var titleBarHeight: CGFloat?

    var body: some View {
        WindowContent(session: session)
            // SwiftUI adds the title bar to the content minimum. Keep 575 pt for the whole window.
            .frame(minWidth: 858, minHeight: titleBarHeight.map { max(0, 575 - $0) })
            .environment(\.locale, AppLanguage.locale).tint(Color.whisper)
            .ignoresSafeArea()
            .onGeometryChange(for: CGFloat.self) {
                $0.safeAreaInsets.top
            } action: {
                titleBarHeight = $0
            }
    }
}

#if !DEV_CHECK
    @main
    @MainActor
    struct SpokelloDev: App {
        @NSApplicationDelegateAdaptor(SetupSession.self) private var session
        @Environment(\.scenePhase) private var phase

        var body: some Scene {
            Window("Spokello Dev", id: "design") {
                DevWindow(session: session)
                    // Reserve the native toolbar row for the window buttons, including during setup.
                    .toolbar { Spacer() }
                    .environmentObject(session.model)
                    .onAppear {
                        guard !session.model.isolated else { return }
                        precondition(Bundle.main.bundleIdentifier == "app.whisperless.macos.dev")
                        let directory = URL.applicationSupportDirectory.appending(
                            path: "Spokello Dev", directoryHint: .isDirectory)
                        guard directory.resolvingSymlinksInPath() == directory.standardizedFileURL else {
                            session.model.startupError = "Der Ordner für Spokello Dev ist ein symbolischer Link."
                            return
                        }
                        session.start(in: directory)
                        session.model.mainVisible = true
                    }
            }
            .windowStyle(.hiddenTitleBar)
            .windowToolbarStyle(.unified(showsTitle: false))
            .defaultSize(width: 960, height: 680)
            .onChange(of: phase) { _, value in
                if value == .active { session.model.mainVisible = true } else { session.model.resignMainFocus() }
            }
            .commands {
                CommandMenu("Entwicklung") {
                    Button("Neuen Entwurf öffnen") { session.showSetup(original: false) }
                        .keyboardShortcut("1", modifiers: [.command, .shift])
                    Button("Bisherige Einrichtung öffnen") { session.showSetup(original: true) }
                        .keyboardShortcut("2", modifiers: [.command, .shift])
                    Button("Zur Übersicht") { session.model.navigate(.home) }
                        .keyboardShortcut("0", modifiers: [.command, .shift])
                    Divider()
                    Button("Direkt zum Beispieldiktat") {
                        let model = session.model
                        guard model.isolated, model.startupError.isEmpty, model.noteSession.flush() else { return }
                        session.original = false
                        session.go(.practice)
                        model.devAccess(true)
                        if let item = model.local.rows.first(where: { $0.id == model.prefs.batchModel }) {
                            model.devInstall(item)
                        } else if !model.prefs.isLocal {
                            model.storedProviders.insert(model.prefs.provider)
                        }
                    }
                    Button("Freigaben simulieren") { session.model.devAccess(true) }
                    Button("Simulierte Freigaben zurücksetzen") { session.model.devAccess(false) }
                    Divider()
                    ForEach([("System", "system"), ("Hell", "light"), ("Dunkel", "dark")], id: \.1) { label, value in
                        Button(label) { session.model.prefs.appearance = value }
                    }
                }
            }
        }
    }
#endif

extension AppModel {
    func devMeter() {
        guard isolated, !metering, !closing else { return }
        metering = true
        let end = DispatchWorkItem { [weak self] in self?.stopMeter() }
        meterTimeout = end
        DispatchQueue.main.asyncAfter(deadline: .now() + 12, execute: end)
        Task { @MainActor [weak self] in
            var tick = 0.0
            while let self, self.meterTimeout === end, self.metering {
                self.levels.value =
                    NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                    ? 0.5 : Float(0.48 + 0.32 * sin(tick) * cos(0.37 * tick))
                tick += 0.7
                do { try await Task.sleep(for: .milliseconds(110)) } catch { return }
            }
        }
    }

    func devAccess(_ allowed: Bool) {
        guard isolated, startupError.isEmpty else { return }
        stopMeter()
        micPermission = allowed ? .authorized : .notDetermined
        granted = allowed
        inputAccess = allowed
        blockedInsertionApp = nil
        clearPractice()
    }

    func devInstall(_ item: LocalModel, remove: Bool = false, activate: Bool = true) {
        precondition(isolated)
        guard let index = local.rows.firstIndex(where: { $0.id == item.id }) else { return }
        local.rows[index] = LocalModel([
            "id": item.id, "name": item.name, "file": item.file, "bytes": item.bytes,
            "sizeOK": !remove, "installed": !remove, "verified": !remove,
        ])
        if activate && !remove && setup { prefs.assignSpeech(item.id, to: .dictation) }
    }
}
