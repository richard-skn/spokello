import AVFoundation
import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

struct RetryText: Identifiable {
    let id = UUID()
    let text: String
    let warning: String
}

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
            if oldValue.microphone != prefs.microphone || oldValue.excluded != prefs.excluded
                || oldValue.meetingApps != prefs.meetingApps
            {
                if meeting.armedFor != nil { meeting.removeSource() }
                meeting.suggestion = nil
            }
            if oldValue.detectsMeetings != prefs.detectsMeetings || oldValue.excluded != prefs.excluded
                || oldValue.complete != prefs.complete || oldValue.meetingApps != prefs.meetingApps
            {
                updateMeetingDetection()
            }
            if oldValue.model != prefs.model || oldValue.textModel != prefs.textModel
                || oldValue.allowOpenAIText != prefs.allowOpenAIText
            {
                keyResult = ""
                clearProbe()
            }
            if oldValue.microphone != prefs.microphone || oldValue.languages != prefs.languages
                || oldValue.advancedModes != prefs.advancedModes || oldValue.liveTempo != prefs.liveTempo
                || oldValue.correctWithOpenAI != prefs.correctWithOpenAI
            {
                clearProbe()
            }
            if oldValue.useContext && !prefs.useContext {
                projectLinks.removeAll()
                lastContext = nil
            }
            let routesChanged = SpeechUse.allCases.contains {
                oldValue[$0].speech != prefs[$0].speech || oldValue.textChoice(for: $0) != prefs.textChoice(for: $0)
            }
            let providerChanged = oldValue.provider != prefs.provider
            if providerChanged {
                keyFieldID = UUID()
                keyProblem = false
            }
            if routesChanged || providerChanged || oldValue.allowOpenAIText != prefs.allowOpenAIText
                || (prefs.isLocal && oldValue.model != prefs.model)
            {
                refreshKeyStatus()
                refreshMenu()
            }
            if oldValue.microphone != prefs.microphone || oldValue.model != prefs.model
                || oldValue.correctWithOpenAI != prefs.correctWithOpenAI
                || oldValue.visibleShortcuts.contains(where: \.enabled)
                    != prefs.visibleShortcuts.contains(where: \.enabled)
            {
                refreshMenu()
            }
        }
    }
    @Published var selected: SectionID = .home
    @Published var setup = true {
        didSet {
            if setup != oldValue {
                refreshMenu()
                updateMeetingDetection()
            }
        }
    }
    @Published var startupError = ""
    @Published var notice: Notice?
    @Published var storedProviders = Set<String>()
    @Published var keyProvider = ""
    func connected(_ provider: String) -> Bool { storedProviders.contains(provider) }
    var correctDictations: Bool { correctionModel(for: .dictation) != nil }
    func correctionModel(for use: SpeechUse) -> String? {
        guard use != .meeting, !prefs.forUse(use).isLocal else { return nil }
        // A note's manual summary setting is not consent to upload every note automatically.
        if use == .note && (prefs[.note].speech != nil || prefs[.note].text != nil) { return nil }
        let id = prefs.textChoice(for: .dictation)
        guard !id.isEmpty, connected(SpeechCatalog.provider(id)) else { return nil }
        return id
    }
    func canUseText(_ use: SpeechUse) -> Bool {
        let id = prefs.textChoice(for: use)
        return !id.isEmpty && connected(SpeechCatalog.provider(id))
    }
    var canEditText: Bool { canUseText(.note) }
    @Published var local = LocalModelState()
    var speechReady: Bool { speechReady(for: .dictation) }
    func speechReady(for use: SpeechUse) -> Bool {
        let route = prefs.forUse(use)
        if route.isLocal { return local.ready(route.batchModel) }
        return connected(route.provider)
    }
    let meeting = MeetingSession()
    let meetingDetection = MeetingDetection()
    @Published var keyBusy = false
    var keyLookupID = UUID()
    @Published var keyResult = ""
    @Published var keyProblem = false
    @Published var keyFieldID = UUID()
    @Published var granted = false
    @Published var inputAccess = false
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
    @Published var metering = false {
        didSet { if metering { overlay.dismissMeetingHint() } }
    }
    @Published var phase = Phase.idle {
        didSet { if phase != .idle { overlay.dismissMeetingHint() } }
    }
    @Published var settings: Fields = [:] {
        didSet {
            if oldValue.flag("privateMode") != privateMode { updateMeetingDetection() }
        }
    }
    @Published var stats: Fields = [:]
    @Published var retryResult: RetryText?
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
    @Published var searchRequest = 0
    @Published var historyFilter = ""
    private var loadedHistoryFilter = ""
    var historySearchPending: Bool { historyFilter != loadedHistoryFilter }
    @Published var noteFilter = ""
    @Published var knowledgeFilter = ""
    @Published var knowledgeScope = "*"
    @Published var historyMonths: [LocalItem] = []
    @Published var historyArchived = false
    @Published var historyOldest = false
    static let historyPageSize = 75
    @Published var historyOffset = 0
    private var historyLimit = AppModel.historyPageSize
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
    @Published var isLocked = false {
        didSet { if isLocked != oldValue { updateMeetingDetection() } }
    }
    var closing = false
    var projectLinks: [String: String] = [:]
    var lastContext: (identity: String, app: String)?
    private var expirationWatcher: Timer?
    var busy: Bool { phase != .idle || insertionCheck != nil || meeting.active }
    var privateMode: Bool { settings.flag("privateMode") }
    var hasMic: Bool { micPermission == .authorized }
    var microphoneAvailable: Bool {
        prefs.microphone.isEmpty ? !devices.isEmpty : devices.contains { $0.uid == prefs.microphone }
    }
    var shortcutsReady: Bool { shortcutError.isEmpty && prefs.visibleShortcuts.contains(where: \.enabled) }
    var permissionsReady: Bool { hasMic && granted }
    var setupPending: Bool { setup || !prefs.complete }
    var ready: Bool {
        !isLocked && !setupPending && speechReady && permissionsReady && microphoneAvailable && shortcutsReady
    }
    var status: String {
        if isLocked { return "Gesperrt" }
        if meeting.active { return meeting.recording ? "Meeting läuft" : "Meeting" }
        if phase == .listening { return "Hört zu" }
        if phase == .processing { return "Verarbeitet" }
        if !pending.isEmpty { return "Diktat bereit" }
        if setupPending { return "Einrichtung" }
        if !shortcutsReady { return "Kürzel prüfen" }
        if !speechReady { return prefs.isLocal ? "Modell prüfen" : "Schlüssel fehlt" }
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
        meeting.onTranscribed = { [weak self] text, plan in
            guard let self, plan == MeetingPlan(self.prefs) else { return }
            self.meeting.analysis.analyze(text, using: plan.automaticText, model: self)
        }
        meeting.onStateChange = { [weak self] in
            self?.overlay.dismissMeetingHint()
            self?.objectWillChange.send()
            self?.refreshMenu()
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
        updateMeetingDetection()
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
        let input = CGPreflightListenEventAccess()
        if inputAccess != input {
            inputAccess = input
            if !busy && editingKey == nil && !isolated { installKeys() }
        }
    }

    func applyPermissions(microphone permission: AVAuthorizationStatus, insertion: Bool) {
        let changed = insertion != granted
        guard changed || permission != micPermission else { return }
        granted = insertion
        micPermission = permission
        if !hasMic {
            stopMeter()
            meeting.microphoneRevoked()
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
        overlay.dismissMeetingHint()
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
        // Older word lists remain on disk until the owner clears them explicitly.
        if !knowledge.isEmpty || !suggestions.isEmpty || knowledgeHasMore { clearKnowledgeRows() }
        knowledgeFilter = ""
        for load in [reloadHistoryAndOverview, reloadNotes] {
            do { try load() } catch { firstError = firstError ?? error }
        }
        if let firstError { throw firstError }
    }

    private func items(_ name: String, limit: Int, filter: Fields, offset: Int = 0) throws -> [LocalItem] {
        var result: [LocalItem] = []
        while result.count <= limit {
            var payload = filter
            let count = min(500, limit + 1 - result.count)
            payload["limit"] = count
            payload["offset"] = offset + result.count
            let page = try Core.list(name, payload)
            result.append(contentsOf: page)
            if page.count < count { break }
        }
        return result
    }

    private func clearHistoryRows() {
        retryResult = nil
        loadedHistoryFilter = ""
        history = []
        historyMonths = []
        historyOffset = 0
        historyLimit = Self.historyPageSize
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
            latest = try Core.list("history", ["limit": 3, "favoritesFirst": false])
        }
    }

    func showHistory(offset: Int = 0, more: Bool = false) throws {
        let size = Self.historyPageSize
        if more {
            guard historyHasMore, !historySearchPending else { return }
            // Keep a previous page as a scroll anchor. Re-read this bounded window
            // together so expired or edited entries cannot linger in older pages.
            if historyLimit >= size * 2 {
                historyOffset += size
            } else {
                historyLimit += size
            }
        } else {
            historyOffset = max(0, offset)
            historyLimit = size
        }
        try reloadHistory()
    }

    func reloadHistory() throws {
        guard windowRows != .released else { return }
        do {
            let filter: Fields = ["query": historyFilter, "archived": historyArchived, "oldest": historyOldest]
            if selected == .history {
                historyMonths = try Core.list("historyMonths", filter)
                if historyOffset >= historyMonths.reduce(0, { $0 + $1.value.int("count") }) { historyOffset = 0 }
            }
            let items = try items("history", limit: historyLimit, filter: filter, offset: historyOffset)
            loadedHistoryFilter = historyFilter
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
            }
            if op == "clearText" || op == "clearHistory" {
                observing?.stopObserving()
                observing = nil
            }
        } catch {
            showError(error)
            return false
        }
        refreshAfterWrite(reload, message: message)
        return true
    }

    func storage(_ name: String, _ value: Any, discardMeeting: UUID? = nil) {
        guard !isLocked, !closing else { return }
        guard !busy else {
            report("Beende zuerst dein Diktat.", error: true)
            return
        }
        if name == "privateMode", value as? Bool == true, meeting.hasUnsavedContent, discardMeeting != meeting.draftID
        {
            navigate(.meetings)
            report("Sichere oder verwirf zuerst dein Meeting. Der Privatmodus ist noch aus.", error: true)
            return
        }
        stopPlayback()
        if name == "privateMode" || name == "learning" || (name == "historyDays" && (value as? Int) == 0) {
            observing?.stopObserving()
            observing = nil
        }
        if name == "privateMode" || name == "learning" {
            projectLinks.removeAll()
            lastContext = nil
            nextProject = nil
        }
        if change("setSettings", [name: value]) {
            if name == "privateMode", privateMode { meeting.discard() }
            refreshMenu()
        }
    }

    func project(_ id: String?) -> String {
        projects.first { $0.id == id }?.name ?? "Ohne Projekt"
    }

    func copy(_ text: String, silently: Bool = false) {
        guard !text.isEmpty, !isLocked, !closing, !isolated else { return }
        let board = NSPasteboard.general
        board.clearContents()
        if board.setString(text, forType: .string) {
            if !silently { report("Text kopiert.") }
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

    func clearProbe() {
        probeResults = []
        probeError = ""
    }

    func suspend() {
        retryResult = nil
        meetingDetection.stop()
        meeting.discard()
        if closing { stopDownload() }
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
