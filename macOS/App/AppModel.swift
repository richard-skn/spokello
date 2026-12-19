import AVFoundation
import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

struct Notice: Identifiable {
    let id = UUID()
    let text: String
    let error: Bool
}

final class InputLevel: ObservableObject {
    @Published var value: Float = 0
}

@MainActor
final class AppModel: NSObject, ObservableObject {
    @Published var prefs = Preferences() {
        didSet {
            if !isolated { prefs.store() }
            if oldValue.appearance != prefs.appearance { applyAppearance() }
            if oldValue.model != prefs.model || oldValue.textModel != prefs.textModel { keyResult = "" }
            if oldValue.microphone != prefs.microphone
                || oldValue.shortcuts.contains(where: \.enabled) != prefs.shortcuts.contains(where: \.enabled)
            {
                refreshMenu()
            }
        }
    }
    @Published var selected: SectionID = .home
    @Published var setup = true {
        didSet { if setup != oldValue { refreshMenu() } }
    }
    @Published var startupError = ""
    @Published var notice: Notice?
    @Published var keyPresent = false
    @Published var keyBusy = false
    private var keyLookupID = UUID()
    @Published var keyResult = ""
    @Published var keyProblem = false
    @Published var keyFieldID = UUID()
    @Published var granted = false
    @Published var micPermission = AVAuthorizationStatus.notDetermined
    @Published var autostart = SMAppService.Status.notRegistered
    @Published var devices: [MacMicrophone.Device] = []
    @Published var editingKey: Int?
    @Published var shortcutError = "" {
        didSet { if shortcutError != oldValue { refreshMenu() } }
    }
    @Published var practiceShortcutID: Int?
    @Published var practiceActive = false
    @Published var practiceLabel = ""
    @Published var probeMode = 0
    @Published var probeError = ""
    @Published var defaultMicrophoneName = ""
    @Published var probeResults: [Fields] = []
    @Published var preview = ""
    @Published var metering = false
    @Published var phase = Phase.idle
    @Published var settings: Fields = [:]
    @Published var stats: Fields = [:]
    @Published var history: [LocalItem] = []
    @Published var latest: [LocalItem] = []
    @Published var notes: [LocalItem] = []
    @Published var projects: [LocalItem] = []
    @Published var knowledge: [LocalItem] = []
    @Published var suggestions: [LocalItem] = []
    @Published var playingID: String?
    @Published var nextProject: String?
    @Published var pending: [Draft] = []
    @Published var reviewDraft: Draft?
    var collapse: DispatchWorkItem?
    @Published var noteToOpen: String?
    @Published var noteRequested = false
    @Published var projectsRequested = false
    @Published var transformBusy = false
    @Published var historyFilter = ""
    @Published var noteFilter = ""
    @Published var knowledgeFilter = ""
    @Published var knowledgeScope = "*"
    @Published var historyLimit = 75
    @Published var noteLimit = 100
    @Published var knowledgeLimit = 100
    @Published var historyHasMore = false
    @Published var notesHaveMore = false
    @Published var knowledgeHasMore = false

    enum Phase { case idle, listening, processing }
    let levels = InputLevel()
    let noteSession = NoteSession()
    let microphone = MacMicrophone()
    let shortcuts = MacHotkeys()
    let overlay = OverlayController()
    let accessHelper = AccessHelper()
    var showApp: () -> Void = {}
    var refreshMenu: () -> Void = {}
    var mainVisible = false
    // Losing keyboard focus leaves an open window and its lists on screen.
    private enum WindowRows { case released, prepared, open }
    private var windowRows = WindowRows.open
    var isolated = false
    var active: Taking?
    var observing: MacTextTarget?
    @Published var insertionCheck: Task<Void, Never>?
    var shortcutMonitor: Any?
    var meterTimeout: DispatchWorkItem?
    var pendingMeterAccess: UUID?
    var timeLimit: DispatchWorkItem?
    var partialTimer: Timer?
    var resetPractice: DispatchWorkItem?
    var currentCandidate: MacTextTarget?
    @Published var terminalCandidate: TerminalTarget?
    var candidateMonitor: Any?
    var pendingTargetRead: DispatchWorkItem?
    var player: AVAudioPlayer?
    @Published var isLocked = false
    var closing = false
    var projectLinks: [String: String] = [:]
    var lastContext: (identity: String, app: String)?
    private var expirationWatcher: Timer?
    var busy: Bool { phase != .idle || insertionCheck != nil }
    var privateMode: Bool { settings.flag("privateMode") }
    var hasMic: Bool { micPermission == .authorized }
    var microphoneAvailable: Bool {
        prefs.microphone.isEmpty ? !devices.isEmpty : devices.contains { $0.uid == prefs.microphone }
    }
    var shortcutsReady: Bool { shortcutError.isEmpty && prefs.shortcuts.contains(where: \.enabled) }
    var permissionsReady: Bool { hasMic && granted }
    var setupPending: Bool { setup || !prefs.complete }
    var ready: Bool {
        !isLocked && !setupPending && keyPresent && permissionsReady && microphoneAvailable && shortcutsReady
    }
    var status: String {
        if isLocked { return "Gesperrt" }
        if phase == .listening { return "Hört zu" }
        if phase == .processing { return "Verarbeitet" }
        if !pending.isEmpty { return "Diktat bereit" }
        if setupPending { return "Einrichtung" }
        if !shortcutsReady { return "Kürzel prüfen" }
        if !keyPresent { return "Schlüssel fehlt" }
        if !hasMic || !microphoneAvailable { return "Mikrofon prüfen" }
        if !granted { return "Einfügen fehlt" }
        return privateMode ? "Privatmodus" : "Bereit"
    }

    func start(directory: URL, isolated: Bool = false) {
        self.isolated = true
        prefs = isolated ? Preferences() : Preferences.read()
        self.isolated = isolated
        overlay.enabled = !isolated
        setup = !prefs.complete
        applyAppearance()
        do {
            try Core.call("open", ["directory": directory.path])
            try reload()
            if windowRows == .open { windowRows = .prepared }
        } catch {
            startupError = error.localizedDescription
            return
        }
        microphone.onLevel = { [weak self] level in self?.received(level) }
        microphone.onPCM = { [weak self] data in self?.received(data) }
        microphone.onError = { [weak self] reason in self?.audioError(reason) }
        shortcuts.onKey = { [weak self] id, down in self?.handle(id: id, down: down) }
        shortcuts.onEscape = { [weak self] in self?.cancel() }
        shortcuts.onModifierCancelled = { [weak self] id in
            guard let self else { return }
            if self.active?.shortcut.id == id { self.cancel(silent: true) }
            if self.practiceActive { self.clearPractice() }
        }
        overlay.onAction = { [weak self] id, action in
            guard let self, self.pending.first?.id == id else { return }
            self.draftAction(action)
        }
        guard !isolated else { return }
        for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(deviceListChanged(_:)), name: name, object: nil)
        }
        updateSystem()
        installKeys()
        refreshKeyStatus()
        let timer = Timer.scheduledTimer(withTimeInterval: 900, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                do {
                    if self.windowRows == .released || self.isLocked {
                        try Core.call("purge")
                    } else {
                        // Every library read also expires records before returning its rows.
                        try self.reload()
                    }
                } catch { self.showError(error) }
            }
        }
        timer.tolerance = 45
        expirationWatcher = timer
    }

    func applyAppearance() {
        let appearance: NSAppearance.Name?
        switch prefs.appearance {
        case "light": appearance = .aqua
        case "dark": appearance = .darkAqua
        default: appearance = nil
        }
        NSApp.appearance = appearance.flatMap(NSAppearance.init(named:))
    }

    @objc nonisolated private func deviceListChanged(_ note: Notification) {
        Task { @MainActor [weak self] in
            guard let self, !self.closing, !self.isLocked else { return }
            self.refreshMicrophones()
            self.refreshMenu()
        }
    }

    func refreshPermissions() {
        guard !isolated, !closing, !isLocked else { return }
        applyPermissions(microphone: MacMicrophone.permission, insertion: MacTextTarget.trusted)
    }

    func applyPermissions(microphone permission: AVAuthorizationStatus, insertion: Bool) {
        let changed = insertion != granted
        guard changed || permission != micPermission else { return }
        granted = insertion
        micPermission = permission
        if !hasMic {
            stopMeter()
            if let take = active, !take.retry, phase == .listening {
                cancel(silent: true)
                report("Der Mikrofonzugriff fehlt. Die Aufnahme wurde verworfen.", error: true)
            }
        }
        if insertion { accessHelper.close() }
        if changed {
            if !insertion {
                observing?.stopObserving()
                observing = nil
                lastContext = nil
                projectLinks.removeAll()
                stopCandidate()
                for draft in pending where draft.sample { forgetDraft(draft.id) }
            }
            if !busy && editingKey == nil && !shortcutError.isEmpty { installKeys() }
        }
        refreshMenu()
    }

    private func refreshMicrophones() {
        devices = MacMicrophone.devices()
        defaultMicrophoneName = AVCaptureDevice.default(for: .audio)?.localizedName ?? ""
    }

    func updateSystem() {
        guard !isolated, !closing, !isLocked else { return }
        refreshPermissions()
        refreshMicrophones()
        autostart = SMAppService.mainApp.status
        refreshMenu()
    }

    func navigate(_ page: SectionID) {
        if setup || selected != page { cancelListeningProbe() }
        accessHelper.close()
        endEditingKey()
        stopMeter()
        stopPlayback()
        clearPractice()
        setup = false
        selected = page
        showApp()
    }

    func dismissSetup() {
        cancelListeningProbe()
        accessHelper.close()
        stopMeter()
        clearPractice()
        endEditingKey()
        prefs.complete = true
        prefs.step = 0
        setup = false
        selected = .home
    }

    func resumeSetup() {
        guard !prefs.complete, !setup, !busy, !isLocked, !closing, reviewDraft == nil else { return }
        goToStep(prefs.step)
        showApp()
    }

    func goToStep(_ step: Int) {
        if !setup || step != prefs.step { cancelListeningProbe() }
        accessHelper.close()
        endEditingKey()
        clearPractice()
        stopMeter()
        prefs.step = max(0, min(Preferences.lastSetupStep, step))
        setup = true
        updateSystem()
    }

    func report(_ message: String, error: Bool = false, probe: Bool = false) {
        if error && probe && showsProbe {
            probeError = message
            return
        }
        let item = Notice(text: message, error: error)
        notice = item
        if !mainVisible && !busy && !isLocked { overlay.toast(message, error: error) }
        DispatchQueue.main.asyncAfter(deadline: .now() + (error ? 9 : 4)) { [weak self] in
            if self?.notice?.id == item.id { self?.notice = nil }
        }
    }

    func showError(_ error: Error, probe: Bool = false) {
        report(error.localizedDescription, error: true, probe: probe)
    }

    func searchInput(_ value: String) -> String {
        // Reject the whole value. A prefix can produce unrelated matches or hide a sensitive suffix.
        guard value.utf8.count <= 512 else {
            report("Suche aufgehoben. Bitte kürze den Suchtext auf höchstens 512 Byte.", error: true)
            return ""
        }
        guard !value.utf8.contains(0) else {
            report("Suche aufgehoben. Der Suchtext enthält ein ungültiges Zeichen.", error: true)
            return ""
        }
        return value
    }

    func releaseWindowRows() {
        windowRows = .released
        clearHistoryRows()
        clearNoteRows()
        clearKnowledgeRows()
    }

    func prepareForWindowOpen() {
        guard windowRows == .released, !isLocked, !closing, startupError.isEmpty else { return }
        // SwiftUI may open the first note before the window receives keyboard focus.
        windowRows = .prepared
        refresh()
    }

    func refreshForKeyWindow() {
        if windowRows == .prepared {
            windowRows = .open
        } else if !busy {
            refresh()
        }
    }

    func reload() throws {
        do {
            settings = try Core.object("settings")
            stats = try Core.object("stats")
            projects = try Core.list("projects", ["limit": 500])
        } catch {
            stats = [:]
            projects = []
            clearHistoryRows()
            clearNoteRows()
            clearKnowledgeRows()
            throw error
        }
        let valid = Set(projects.map(\.id))
        projectLinks = projectLinks.filter { valid.contains($0.value) }
        if knowledgeScope != "*" && !knowledgeScope.isEmpty && !valid.contains(knowledgeScope) {
            knowledgeScope = "*"
        }
        if let nextProject, !valid.contains(nextProject) { self.nextProject = nil }
        guard windowRows != .released else { return }
        // A rejected query in one section must not freeze the other sections after a write.
        var firstError: Error?
        for load in [reloadHistoryAndOverview, reloadNotes, reloadKnowledge] {
            do { try load() } catch { firstError = firstError ?? error }
        }
        if let firstError { throw firstError }
    }

    private func items(_ name: String, limit: Int, filter: Fields) throws -> [LocalItem] {
        var result: [LocalItem] = []
        while result.count <= limit {
            var payload = filter
            let count = min(500, limit + 1 - result.count)
            payload["limit"] = count
            payload["offset"] = result.count
            let page = try Core.list(name, payload)
            result.append(contentsOf: page)
            if page.count < count { break }
        }
        return result
    }

    private func clearHistoryRows() {
        history = []
        latest = []
        historyHasMore = false
    }

    private func clearNoteRows() {
        notes = []
        notesHaveMore = false
    }

    private func clearKnowledgeRows() {
        knowledge = []
        suggestions = []
        knowledgeHasMore = false
    }

    private func reloadHistoryAndOverview() throws {
        try reloadHistory()
        latest = []
        if !privateMode {
            latest = historyFilter.isEmpty ? Array(history.prefix(3)) : try Core.list("history", ["limit": 3])
        }
    }

    func reloadHistory() throws {
        guard windowRows != .released else { return }
        do {
            let items = try items("history", limit: historyLimit, filter: ["query": historyFilter])
            historyHasMore = items.count > historyLimit
            history = Array(items.prefix(historyLimit))
        } catch {
            clearHistoryRows()
            historyFilter = ""
            throw error
        }
    }

    func reloadNotes() throws {
        guard windowRows != .released else { return }
        do {
            let items = try items("notes", limit: noteLimit, filter: ["query": noteFilter])
            notesHaveMore = items.count > noteLimit
            notes = Array(items.prefix(noteLimit))
        } catch {
            clearNoteRows()
            noteFilter = ""
            throw error
        }
    }

    func reloadKnowledge() throws {
        guard windowRows != .released else { return }
        var filter: Fields = ["query": knowledgeFilter]
        if knowledgeScope.isEmpty {
            filter["projectId"] = NSNull()
        } else if knowledgeScope != "*" {
            filter["projectId"] = knowledgeScope
        }
        do {
            let items = try items("knowledge", limit: knowledgeLimit, filter: filter)
            suggestions = try Core.list("suggestions")
            knowledgeHasMore = items.count > knowledgeLimit
            knowledge = Array(items.prefix(knowledgeLimit))
        } catch {
            clearKnowledgeRows()
            knowledgeFilter = ""
            throw error
        }
    }

    func refresh() {
        do { try reload() } catch { showError(error) }
    }

    func refreshAfterWrite(_ load: () throws -> Void, message: String? = nil) {
        do {
            try load()
            if let message { report(message) }
        } catch {
            let result = message ?? "Änderung gespeichert."
            report("\(result) Die Ansicht konnte nicht vollständig aktualisiert werden.", error: true)
        }
    }

    @discardableResult
    func change(_ op: String, _ fields: Fields = [:], message: String? = nil) -> Bool {
        guard !isLocked, !closing else { return false }
        do {
            let result = try Core.call(op, fields)
            // Keep the committed privacy settings even when a later read fails.
            if op == "setSettings", let updated = result as? Fields {
                settings = updated
                if fields["historyDays"] != nil { limitHistoryDrafts(keepingDays: settings.int("historyDays")) }
            }
            if op == "clearText" || op == "clearHistory" { limitHistoryDrafts(keepingDays: 0) }
        } catch {
            showError(error)
            return false
        }
        refreshAfterWrite(reload, message: message)
        return true
    }

    func storage(_ name: String, _ value: Any) {
        guard !isLocked, !closing else { return }
        guard !busy else {
            report("Beende zuerst dein Diktat.", error: true)
            return
        }
        stopPlayback()
        if name == "privateMode" || name == "learning" {
            observing?.stopObserving()
            observing = nil
            projectLinks.removeAll()
            lastContext = nil
            nextProject = nil
        }
        if change("setSettings", [name: value]) { refreshMenu() }
    }

    func project(_ id: String?) -> String {
        projects.first { $0.id == id }?.name ?? "Ohne Projekt"
    }

    func copy(_ text: String) {
        guard !text.isEmpty, !isLocked, !closing, !isolated else { return }
        let board = NSPasteboard.general
        board.clearContents()
        if board.setString(text, forType: .string) {
            report("Text kopiert.")
        } else {
            report("Kopieren fehlgeschlagen.", error: true)
        }
    }

    func play(_ item: LocalItem) {
        let wasPlaying = playingID == item.id
        stopPlayback()
        guard !wasPlaying, !busy, !metering, !isLocked, !closing, !isolated else { return }
        do {
            let audio = try AVAudioPlayer(data: Core.audio(item.id))
            guard audio.play() else { throw AppError("Die Aufnahme lässt sich nicht abspielen.") }
            player = audio
            playingID = item.id
            DispatchQueue.main.asyncAfter(deadline: .now() + audio.duration + 0.15) { [weak self, weak audio] in
                if let audio, self?.player === audio { self?.stopPlayback() }
            }
        } catch { showError(error) }
    }

    func stopPlayback() {
        player?.stop()
        player = nil
        playingID = nil
    }

    func setAutostart(_ enabled: Bool) {
        guard !isolated, !isLocked, !closing else { return }
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            report(
                "Autostart ließ sich nicht ändern. Prüfe die Anmeldeobjekte in den Systemeinstellungen.", error: true)
        }
        autostart = SMAppService.mainApp.status
    }

    func refreshKeyStatus() {
        guard !keyBusy, !isolated, !closing, !isLocked else { return }
        let lookup = UUID()
        keyLookupID = lookup
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try Core.call("hasKey") as? Bool == true }
            DispatchQueue.main.async {
                guard let self, self.keyLookupID == lookup, !self.keyBusy, !self.closing else { return }
                switch result {
                case .success(let found): self.keyPresent = found
                case .failure(let error):
                    self.keyPresent = false
                    self.showError(error)
                }
                self.refreshMenu()
            }
        }
    }

    func checkKey(_ candidate: String? = nil, textModel: Bool = false) {
        guard !keyBusy, !busy, !transformBusy, !isLocked, !closing, !isolated else { return }
        keyLookupID = UUID()
        let model = textModel ? prefs.textModel : prefs.model
        keyBusy = true
        keyResult = ""
        let start = ProcessInfo.processInfo.systemUptime
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result {
                if let candidate {
                    try Core.validateAndSave(candidate, model: model)
                } else {
                    try Core.call("checkKey", ["model": model])
                }
            }
            let ms = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
            DispatchQueue.main.async {
                guard let self else { return }
                self.keyBusy = false
                switch result {
                case .success:
                    self.keyPresent = true
                    self.keyProblem = false
                    self.keyResult =
                        "\(model) erreichbar · \(ms) ms" + (candidate != nil ? " · Schlüssel gesichert" : "")
                case .failure(let error):
                    self.keyProblem = true
                    if candidate == nil && self.keyPresent { self.refreshKeyStatus() }
                    self.keyResult =
                        error.localizedDescription
                        + (candidate != nil && self.keyPresent ? " Dein bisheriger Schlüssel bleibt erhalten." : "")
                }
                self.refreshMenu()
            }
        }
    }

    func removeKey() {
        guard !busy, !keyBusy, !transformBusy, !isLocked, !closing, !isolated else { return }
        do {
            keyLookupID = UUID()
            try Core.call("removeKey")
            keyPresent = false
            keyResult = ""
            keyProblem = false
            refreshMenu()
            report("Der lokale Schlüssel wurde entfernt.")
        } catch { showError(error) }
    }

    func suspend() {
        if !isolated { MacMenuPaste.finishPending() }
        insertionCheck?.cancel()
        insertionCheck = nil
        accessHelper.close()
        keyFieldID = UUID()
        shortcuts.resetInput()
        if busy { cancel(silent: true) }
        stopMeter()
        stopPlayback()
        clearPractice()
        endEditingKey()
        observing?.stopObserving()
        observing = nil
        overlay.hide()
        stopCandidate()
        reviewDraft = nil
        pending = []
        lastContext = nil
        projectLinks.removeAll()
        nextProject = nil
        probeResults = []
        probeError = ""
        preview = ""
    }

    func close() {
        closing = true
        NotificationCenter.default.removeObserver(self)
        expirationWatcher?.invalidate()
        suspend()
        shortcuts.uninstall()
        pending.removeAll()
    }
}
