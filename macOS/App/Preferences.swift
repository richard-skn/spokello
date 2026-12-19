import AppKit
import Foundation

enum SectionID: String, CaseIterable, Identifiable {
    case home = "Übersicht"
    case history = "Verlauf"
    case notes = "Notizen"
    case knowledge = "Wörterbuch"
    case shortcuts = "Tastenkürzel"
    case audio = "Audio & Sprache"
    case account = "OpenAI"
    case permissions = "Berechtigungen"
    case privacy = "Datenschutz"
    case general = "Allgemein"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .home: "house"
        case .history: "clock.arrow.circlepath"
        case .notes: "note.text"
        case .knowledge: "book.closed"
        case .shortcuts: "keyboard"
        case .audio: "mic"
        case .account: "key.horizontal"
        case .permissions: "shield"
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
        case .hold: "Halten"
        case .toggle: "Umschalten"
        case .hybrid: "Kombiniert"
        }
    }
    var hint: String {
        switch self {
        case .hold: "Gedrückt halten, sprechen und loslassen."
        case .toggle: "Einmal drücken zum Starten, erneut drücken zum Beenden."
        case .hybrid: "Gedrückt halten oder doppeltippen, um freihändig zu sprechen. Erneut drücken zum Beenden."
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
        case .ask: "Einfügen, sonst fragen"
        case .field: "Nur in Textfelder"
        case .fallbackNote: "Ohne Textfeld als Notiz"
        case .note: "Immer als Notiz"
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

    var name: String {
        switch id {
        case 0: "Originalgetreu"
        case 1: "Intelligent korrigiert"
        case 2: "KI-Prompt"
        default: "Schnelle Notiz"
        }
    }
    var detail: String {
        switch id {
        case 0: "Dein Wortlaut ohne zweite KI-Anfrage."
        case 1: "Entfernt Füllwörter, setzt Absätze und Listen."
        case 2: "Formuliert den Auftrag und ordnet die Anforderungen."
        default: "Direkt im persönlichen Eingang sichern."
        }
    }
    var icon: String {
        switch id {
        case 0: "waveform"
        case 1: "wand.and.stars"
        case 2: "text.bubble"
        default: "square.and.pencil"
        }
    }
    var mode: String {
        switch id {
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
        return labels.compactMap { flags.contains($0.0) ? $0.1 : nil } + [key]
    }
    var spokenKeys: String {
        let names = [
            "⌃": "Control", "⌥": "Wahltaste", "⇧": "Umschalttaste", "⌘": "Befehlstaste",
            "⌥ links": "Linke Wahltaste", "⌥ rechts": "Rechte Wahltaste", "↩": "Eingabetaste", "⌫": "Rücktaste",
        ]
        return keys.map { names[$0] ?? $0 }.joined(separator: " und ")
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

enum LiveTempo: String, CaseIterable {
    case low, medium, high
    var name: String {
        switch self {
        case .low: "Schnell"
        case .medium: "Ausgewogen"
        case .high: "Gründlich"
        }
    }
    var detail: String {
        switch self {
        case .low: "Früherer Text in der Vorschau. Einzelne Wörter können ungenauer sein."
        case .medium: "Ein Mittelweg zwischen früher Vorschau und genauer Erkennung."
        case .high: "Mehr gesprochene Wörter abwarten, um den Zusammenhang zu erkennen."
        }
    }
}

struct Preferences: Codable {
    var complete = false
    static let lastSetupStep = 4
    var step = 0
    var style: GestureStyle = .hold
    var shortcuts = Shortcut.defaults
    var microphone = ""
    var languages = ["de", "en"]
    var live = false
    private var liveDelay: String?
    var liveTempo: LiveTempo {
        get { liveDelay.flatMap(LiveTempo.init(rawValue:)) ?? .medium }
        set { liveDelay = newValue.rawValue }
    }
    var batchModel = "gpt-transcribe"
    var textModel = "gpt-6-luna"
    // Optional backing value keeps existing preferences decodable on update.
    private var menuPasteEnabled: Bool?
    var chatMenuPaste: Bool {
        get { menuPasteEnabled ?? true }
        set { menuPasteEnabled = newValue }
    }
    var useContext = false
    var useDictionary = true
    var excluded: [String] = []
    var disableLearning: [String] = []
    var timeout = 90
    var showLevels = true
    var appearance = "system"
    private var reviewCorrectionsEnabled: Bool?
    var reviewCorrections: Bool {
        get { reviewCorrectionsEnabled ?? false }
        set { reviewCorrectionsEnabled = newValue }
    }
    var model: String { live ? "gpt-live-transcribe" : batchModel }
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
        guard let data = UserDefaults.standard.data(forKey: key),
            let p = try? JSONDecoder().decode(Self.self, from: data),
            p.shortcuts.map(\.id) == [0, 1, 2, 3], (0...lastSetupStep).contains(p.step),
            (15...600).contains(p.timeout)
        else { return Self() }
        return p
    }

    func store() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) }
    }
}
