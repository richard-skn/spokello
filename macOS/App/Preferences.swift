import AppKit
import Foundation

enum SectionID: String, CaseIterable, Identifiable {
    case home = "Übersicht"
    case history = "Verlauf"
    case notes = "Notizen"
    case meetings = "Meetings"
    case dictionary = "Wörterbuch"
    case shortcuts = "Tastenkürzel"
    case audio = "Audio & Sprache"
    case account = "Anbieter"
    case privacy = "Datenschutz"
    case general = "Allgemein"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .home: "house"
        case .history: "clock.arrow.circlepath"
        case .notes: "note.text"
        case .meetings: "person.2"
        case .dictionary: "character.book.closed"
        case .shortcuts: "keyboard"
        case .audio: "mic"
        case .account: "key.horizontal"
        case .privacy: "hand.raised"
        case .general: "gearshape"
        }
    }
}

enum GestureStyle: String, Codable, CaseIterable, Identifiable {
    case hold, toggle, hybrid
    var id: Self { self }
    var name: String {
        switch self {
        case .hold: tr("Halten")
        case .toggle: tr("Umschalten")
        case .hybrid: tr("Kombiniert")
        }
    }
    var hint: String {
        switch self {
        case .hold: tr("Gedrückt halten, sprechen und loslassen.")
        case .toggle: tr("Einmal drücken zum Starten, erneut drücken zum Beenden.")
        case .hybrid: tr("Gedrückt halten oder doppeltippen, um freihändig zu sprechen. Erneut drücken zum Beenden.")
        }
    }
    var icon: String {
        switch self {
        case .hold: "hand.tap"
        case .toggle: "switch.2"
        case .hybrid: "hand.tap.fill"
        }
    }
}

enum Destination: String, Codable, CaseIterable, Identifiable {
    case ask, field, fallbackNote, note
    var id: Self { self }
    var name: String {
        switch self {
        case .ask: tr("Automatisch einfügen")
        case .field: tr("Nur in Textfelder")
        case .fallbackNote: tr("Ohne Textfeld als Notiz")
        case .note: tr("Immer als Notiz")
        }
    }
}

struct Shortcut: Codable, Identifiable {
    var id: Int
    var code: UInt16
    var modifiers: UInt
    var key: String
    var customStyle: GestureStyle?
    var destination: Destination = .ask
    var enabled = true
    var unified: Bool?

    var name: String {
        if unified == true { return tr("Diktieren") }
        return switch id {
        case 0: tr("Originalgetreu")
        case 1: tr("Intelligent korrigiert")
        case 2: tr("KI-Prompt")
        default: tr("Schnelle Notiz")
        }
    }
    func detail(correcting: Bool) -> String {
        if unified == true {
            return correcting
                ? tr("Dein Wortlaut, passend zur App gegliedert.")
                : tr("Absätze und Listen entstehen auf deinem Mac.")
        }
        if !correcting && (id == 1 || id == 2) { return tr("Lokale Gliederung ohne KI-Umformulierung.") }
        return switch id {
        case 0: tr("Dein Wortlaut ohne zweite KI-Anfrage.")
        case 1: tr("Entfernt Füllwörter, setzt Absätze und Listen.")
        case 2: tr("Formuliert den Auftrag und ordnet die Anforderungen.")
        default: tr("Direkt im persönlichen Eingang sichern.")
        }
    }
    var icon: String {
        if unified == true { return "waveform" }
        return switch id {
        case 0: "waveform"
        case 1: "wand.and.stars"
        case 2: "text.bubble"
        default: "square.and.pencil"
        }
    }
    var mode: String {
        if unified == true { return "standard" }
        return switch id {
        case 0: "raw"
        case 2: "prompt"
        default: "corrected"
        }
    }
    var flags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: modifiers) }
    var keys: [String] {
        let labels: [(NSEvent.ModifierFlags, String)] = [
            (.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘"),
        ]
        let displayKey = ["Leertaste", "Tab", "⌥ links", "⌥ rechts"].contains(key) ? AppLanguage.localized(key) : key
        return labels.compactMap { flags.contains($0.0) ? $0.1 : nil } + [displayKey]
    }
    var spokenKeys: String {
        let names = [
            "⌃": "Control", "⌥": tr("Wahltaste"), "⇧": tr("Umschalttaste"), "⌘": tr("Befehlstaste"),
            tr("⌥ links"): tr("Linke Wahltaste"), tr("⌥ rechts"): tr("Rechte Wahltaste"), "↩": tr("Eingabetaste"),
            "⌫": tr("Rücktaste"),
        ]
        return keys.map { names[$0] ?? $0 }.joined(separator: tr(" und "))
    }
    var binding: MacHotkeys.Binding { .init(id: id, keyCode: code, modifiers: flags) }
    static var defaults: [Shortcut] {
        let flags: NSEvent.ModifierFlags = [.control, .option]
        return [
            Shortcut(id: 0, code: 18, modifiers: flags.rawValue, key: "1"),
            Shortcut(id: 1, code: 19, modifiers: flags.rawValue, key: "2"),
            Shortcut(id: 2, code: 20, modifiers: flags.rawValue, key: "3"),
            Shortcut(id: 3, code: 21, modifiers: flags.rawValue, key: "4", destination: .note, enabled: false),
        ]
    }
}

enum SpeechCatalog {
    static func name(_ provider: String) -> String {
        switch provider {
        case "openai": "OpenAI"
        case "local": tr("Lokal")
        case "groq": "Groq"
        case "mistral": "Mistral"
        case "anthropic": "Anthropic"
        case "deepgram": "Deepgram"
        case "elevenlabs": "ElevenLabs"
        case "xai": "xAI"
        default: tr("Unbekannter Anbieter")
        }
    }

    static func provider(_ id: String) -> String {
        guard let split = id.firstIndex(of: "/") else { return "openai" }
        return String(id[..<split])
    }

    static func verifiesModel(_ provider: String) -> Bool {
        textProviders.contains(provider)
    }

    static func title(_ id: String) -> String {
        guard let split = id.firstIndex(of: "/") else { return id }
        return String(id[id.index(after: split)...])
    }

    // Model discovery never uses a key. Rust owns the closed list of network destinations.
    static let liveModel = "gpt-live-transcribe"
    static let models: [String] = (try? Core.call("batchModels") as? [String]) ?? ["gpt-transcribe"]
    static let localLanguages = Set((try? Core.call("localLanguages") as? [String]) ?? [])
    static let chatModels = (try? Core.call("chatModels") as? [String]) ?? []
    static let textModels: [String] = (try? Core.call("textModels") as? [String]) ?? ["gpt-6-luna"]

    static func validate(_ id: String, text: Bool) throws {
        guard (1...160).contains(id.utf8.count), !id.utf8.contains(0) else {
            throw AppError(tr("Bitte prüfe die Modell-ID."))
        }
        try Core.call("checkModelChoice", ["model": id, "text": text])
    }

    static let textProviders = ["openai", "groq", "mistral", "anthropic"]
    static let credentials = (models + chatModels).reduce(into: [String: String]()) { result, model in
        if result[provider(model)] == nil { result[provider(model)] = model }
    }
    static let providers: [String] = models.map(provider).reduce(into: []) {
        if !$0.contains($1) { $0.append($1) }
    }
}

enum LiveTempo: String, CaseIterable {
    case low, medium, high
    var name: String {
        switch self {
        case .low: tr("Früh")
        case .medium: tr("Ausgewogen")
        case .high: tr("Gründlich")
        }
    }
    var detail: String {
        switch self {
        case .low: tr("Früherer Text in der Vorschau. Einzelne Wörter können ungenauer sein.")
        case .medium: tr("Ein Mittelweg zwischen früher Vorschau und genauer Erkennung.")
        case .high: tr("Mehr gesprochene Wörter abwarten, um den Zusammenhang zu erkennen.")
        }
    }
}

enum SpeechUse: String, CaseIterable, Identifiable {
    case dictation, note, meeting
    var id: Self { self }
    var title: String {
        switch self {
        case .dictation: tr("Diktate")
        case .note: tr("Notizen")
        case .meeting: tr("Meetings")
        }
    }
    var icon: String {
        switch self {
        case .dictation: "waveform"
        case .note: "note.text"
        case .meeting: "person.2"
        }
    }
}

struct ProcessingOptions: Codable, Equatable {
    var speech: String?
    var languages: [String]?
    var live: Bool?
    var tempo: String?
    var text: String?
}

struct Preferences: Codable {
    var complete = false
    static let lastSetupStep = 4
    var step = 0
    // Keep the five original step IDs readable by both the app and earlier profiles.
    var choosingRoute: Bool?
    var style: GestureStyle = .hold
    var activeStyle: GestureStyle {
        get { advancedModes ? style : (standardKey.customStyle ?? style) }
        set {
            if advancedModes { style = newValue } else { standardKey.customStyle = newValue }
        }
    }
    var shortcuts = Shortcut.defaults
    // Optional storage keeps every Alpha 5 shortcut decodable and available under Advanced.
    private var multipleModes: Bool?
    private var insertionPanel: Bool?
    private var personalKey: Shortcut?
    var advancedModes: Bool {
        get { multipleModes ?? false }
        set { multipleModes = newValue }
    }
    var showInsertionPanel: Bool {
        get { insertionPanel ?? false }
        set { insertionPanel = newValue }
    }
    var standardKey: Shortcut {
        get {
            let defaults = Shortcut.defaults
            let active = shortcuts.prefix(3).filter(\.enabled)
            let custom = active.first { $0.binding != defaults[$0.id].binding }
            var key = personalKey ?? custom ?? (shortcuts[1].enabled ? shortcuts[1] : active.first ?? shortcuts[1])
            key.id = 0
            key.unified = true
            return key
        }
        set { personalKey = newValue }
    }
    var editableShortcuts: [Shortcut] {
        advancedModes ? shortcuts : [standardKey, shortcuts[3]]
    }
    var visibleShortcuts: [Shortcut] {
        if advancedModes { return shortcuts }
        return shortcuts[3].enabled ? [standardKey, shortcuts[3]] : [standardKey]
    }
    var exerciseKey: Shortcut {
        if !advancedModes { return standardKey }
        return shortcuts[1].enabled ? shortcuts[1] : shortcuts.first(where: \.enabled) ?? shortcuts[1]
    }
    func key(for mode: String) -> Shortcut? {
        if mode == "standard" { return standardKey }
        return shortcuts.first(where: { $0.mode == mode })
    }

    // Classify locally. No app ID, title or chat name becomes a model instruction.
    func writingProfile(in bundle: String?, privateMode: Bool) -> String {
        guard let id = bundle?.lowercased() else { return "standard" }
        if TerminalTarget.supports(id) { return "terminal" }
        guard !privateMode, !excludes(bundle) else { return "standard" }
        if TargetPolicy.chatApp(id) { return "structured" }
        switch id {
        case "net.whatsapp.whatsapp", "net.whatsapp.whatsappdesktop", "ru.keepcoder.telegram",
            "org.telegram.desktop", "com.apple.ichat", "com.apple.messages", "com.tinyspeck.slackmacgap",
            "com.hnc.discord", "org.whispersystems.signal-desktop":
            return "message"
        default: return "standard"
        }
    }
    var microphone = ""
    var languages = ["de", "en"]
    var live = false
    private var temporaryLiveRetry: Bool?
    var keepLiveForRetry: Bool {
        get { temporaryLiveRetry ?? true }
        set { temporaryLiveRetry = newValue }
    }
    // An absent value preserves the correction behavior of existing installations.
    private var correctDictation: Bool?
    var correctWithOpenAI: Bool {
        get { supportsLive ? (correctDictation ?? true) : allowOpenAIText }
        set {
            if supportsLive { correctDictation = newValue } else if !isLocal { allowOpenAIText = newValue }
        }
    }
    private var liveDelay: String?
    var liveTempo: LiveTempo {
        get { liveDelay.flatMap(LiveTempo.init(rawValue:)) ?? .medium }
        set { liveDelay = newValue.rawValue }
    }
    var batchModel = "gpt-transcribe"
    private var extraTextProcessing: Bool?
    private var lastAPIModel: String?
    private var selectedModels: [String: String]?
    private var lastLocalModel: String?
    var isLocal: Bool { provider == "local" }
    mutating func setLocal(_ enabled: Bool) {
        guard enabled != isLocal else { return }
        selectModel(enabled ? (lastLocalModel ?? "local/small") : (lastAPIModel ?? "gpt-transcribe"))
    }
    var provider: String { SpeechCatalog.provider(batchModel) }
    var providerName: String { SpeechCatalog.name(provider) }
    var supportsLive: Bool { provider == "openai" }
    var liveEnabled: Bool { supportsLive && live }
    // Retain the user's selection for other providers. Whisper accepts one supported language.
    var recognitionLanguages: [String] {
        guard isLocal else { return languages }
        guard languages.count == 1, let code = languages.first?.lowercased(),
            SpeechCatalog.localLanguages.contains(code)
        else { return [] }
        return [code]
    }
    var multipleLanguages: Bool {
        liveEnabled || batchModel.hasPrefix("gpt-transcribe") || batchModel == "elevenlabs/scribe_v3"
            || provider == "deepgram"
    }
    var usesAutomaticLanguage: Bool {
        if isLocal { return recognitionLanguages.isEmpty }
        guard let language = languages.first else { return true }
        if multipleLanguages { return false }
        guard languages.count == 1 else { return true }
        if ["groq", "mistral", "xai"].contains(provider) && language.count == 3 {
            return !(provider == "xai" && ["yue", "fil"].contains(language))
        }
        return false
    }
    var allowOpenAIText: Bool {
        get { !isLocal && (supportsLive || extraTextProcessing == true) }
        set { extraTextProcessing = newValue }
    }
    mutating func selectProvider(_ next: String) {
        guard provider != next, let first = SpeechCatalog.models.first(where: { SpeechCatalog.provider($0) == next })
        else { return }
        if let saved = selectedModels?[next], SpeechCatalog.provider(saved) == next,
            SpeechCatalog.models.contains(saved)
                || (next == "openai" && (try? SpeechCatalog.validate(saved, text: false)) != nil)
        {
            selectModel(saved)
        } else {
            selectModel(first)
        }
    }

    mutating func selectModel(_ id: String) {
        // Never overwrite the file model that meetings and retries will use.
        if id == SpeechCatalog.liveModel {
            if supportsLive { live = true }
            return
        }
        live = false
        let previous = provider
        if isLocal {
            lastLocalModel = batchModel
        } else {
            lastAPIModel = batchModel
            if selectedModels == nil { selectedModels = [:] }
            selectedModels?[previous] = batchModel
        }
        batchModel = id
        if previous != provider {
            useContext = false
            extraTextProcessing = false
            self[.dictation].text = nil
            if self[.meeting].speech == nil { automaticMeetingAnalysis = false }
        }
    }
    // Absent per-task settings preserve the previous shared speech configuration. A snapshot
    // is resolved once at the start of a recording, never when browsing model catalogs.
    private var taskOptions: [String: ProcessingOptions]?
    private var automaticAnalysis: Bool?
    var automaticMeetingAnalysis: Bool {
        get { automaticAnalysis ?? false }
        set { automaticAnalysis = newValue }
    }
    subscript(use: SpeechUse) -> ProcessingOptions {
        get { taskOptions?[use.rawValue] ?? ProcessingOptions() }
        set {
            if taskOptions == nil { taskOptions = [:] }
            taskOptions?[use.rawValue] = newValue
        }
    }

    func forUse(_ use: SpeechUse) -> Preferences {
        guard use != .dictation else { return self }
        let options = self[use]
        var result = self
        if let speech = options.speech {
            result.selectModel(speech)
            result.correctWithOpenAI = false
        }
        result.live = use != .meeting && (options.live ?? result.live)
        if let tempo = options.tempo { result.liveDelay = tempo }
        if let chosen = options.languages { result.languages = chosen }
        return result
    }

    func assignedUses(_ id: String) -> [SpeechUse] {
        SpeechUse.allCases.filter { forUse($0).batchModel == id }
    }

    mutating func assignSpeech(_ id: String?, to use: SpeechUse) {
        if use == .dictation {
            if let id, id != batchModel { selectModel(id) }
            return
        }
        guard self[use].speech != id else { return }
        // Never carry an automatic transfer over to a newly selected service.
        self[use] = ProcessingOptions(speech: id, languages: self[use].languages)
        if use == .meeting { automaticMeetingAnalysis = false }
    }

    func textChoice(for use: SpeechUse) -> String {
        if let selected = self[use].text { return selected }
        switch use {
        case .dictation: return correctWithOpenAI ? textModel : ""
        case .note: return forUse(.note).allowOpenAIText ? textModel : ""
        case .meeting: return ""
        }
    }

    mutating func assignText(_ id: String, to use: SpeechUse) {
        if use == .dictation {
            let previous = textChoice(for: .dictation)
            if previous.isEmpty || id.isEmpty || SpeechCatalog.provider(previous) != SpeechCatalog.provider(id) {
                useContext = false
            }
            let openAI = !id.isEmpty && SpeechCatalog.provider(id) == "openai"
            if openAI { textModel = id }
            correctWithOpenAI = openAI
            self[use].text = !id.isEmpty && !openAI ? id : nil
        } else {
            if use == .meeting && textChoice(for: use) != id { automaticMeetingAnalysis = false }
            self[use].text = id
        }
    }

    func preferredModel(_ service: String) -> String {
        if service == provider { return batchModel }
        var selection = self
        selection.selectProvider(service)
        return selection.batchModel
    }

    mutating func rememberModel(_ id: String) {
        if selectedModels == nil { selectedModels = [:] }
        selectedModels?[SpeechCatalog.provider(id)] = id
    }

    var textModel = "gpt-6-luna"
    // Optional backing value keeps existing preferences decodable on update.
    private var menuPasteEnabled: Bool?
    var chatMenuPaste: Bool {
        get { menuPasteEnabled ?? true }
        set { menuPasteEnabled = newValue }
    }
    private var initialFieldEnabled: Bool?
    var keepInitialField: Bool {
        get { initialFieldEnabled ?? true }
        set { initialFieldEnabled = newValue }
    }
    private var automaticClipboard: Bool?
    var copyDictations: Bool {
        get { automaticClipboard ?? false }
        set { automaticClipboard = newValue }
    }
    var useContext = false {
        didSet { if !useContext { chatTerms = nil } }
    }
    private var chatTerms: Bool?
    var useChatTerms: Bool {
        get { useContext && chatTerms == true }
        set { chatTerms = useContext && newValue }
    }
    // Preserve the serialized key for older builds. New dictations never consult it.
    var useDictionary = false
    private var personalCorrectionsEnabled: Bool?
    var learnPersonalCorrections: Bool {
        get { personalCorrectionsEnabled ?? false }
        set { personalCorrectionsEnabled = newValue }
    }
    private var meetingReminders: Bool?
    private var browserPlatform: Bool?
    var recognizesMeetingSites: Bool {
        get { detectsMeetings && browserPlatform == true }
        set { browserPlatform = detectsMeetings && newValue }
    }
    private var customMeetingApps: [String: String]?
    var detectsMeetings: Bool {
        get { meetingReminders ?? false }
        set {
            meetingReminders = newValue
            if !newValue { browserPlatform = nil }
        }
    }
    var meetingApps: [String: String] {
        get { customMeetingApps ?? [:] }
        set { customMeetingApps = newValue }
    }
    var excluded: [String] = []
    var disableLearning: [String] = []
    var timeout = 90
    var showLevels = true
    var appearance = "system"
    // Old profiles have no language field and keep the language they were already using.
    private var interfaceCode: String? = AppLanguage.initial.rawValue
    var interfaceLanguage: AppLanguage {
        get {
            guard let interfaceCode else { return .german }
            return AppLanguage(rawValue: interfaceCode) ?? .system
        }
        set { interfaceCode = newValue.rawValue }
    }
    private var reviewCorrectionsEnabled: Bool?
    var reviewCorrections: Bool {
        get { reviewCorrectionsEnabled ?? false }
        set { reviewCorrectionsEnabled = newValue }
    }
    var model: String { liveEnabled ? SpeechCatalog.liveModel : batchModel }
    func excludes(_ bundle: String?) -> Bool {
        guard let bundle else { return false }
        return excluded.contains { $0.caseInsensitiveCompare(bundle) == .orderedSame }
    }
    func allowsLearning(in bundle: String?) -> Bool {
        guard let bundle else { return true }
        return !excludes(bundle) && !disableLearning.contains { $0.caseInsensitiveCompare(bundle) == .orderedSame }
    }

    private static let key = "preferences.v1"
    static func read() -> Self {
        guard let data = UserDefaults.standard.data(forKey: key) else {
            var fresh = Self()
            fresh.languages = []
            fresh.setLocal(true)
            return fresh
        }
        guard let p = try? JSONDecoder().decode(Self.self, from: data),
            p.shortcuts.map(\.id) == [0, 1, 2, 3], (0...lastSetupStep).contains(p.step),
            (15...600).contains(p.timeout)
        else { return Self() }
        return p
    }

    func store() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) }
    }
}
