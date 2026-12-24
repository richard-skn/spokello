import Foundation
import os

/// Interface language only. Speech recognition and text generation have their own preferences.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system
    case german = "de"
    case english = "en"
    case spanish = "es"
    case french = "fr"
    case italian = "it"
    case portuguese = "pt"
    case chinese = "zh-Hans"
    case japanese = "ja"

    var id: Self { self }

    var name: String {
        switch self {
        case .system: tr("Systemsprache")
        case .german: "Deutsch"
        case .english: "English"
        case .spanish: "Español"
        case .french: "Français"
        case .italian: "Italiano"
        case .portuguese: "Português (Brasil)"
        case .chinese: "简体中文"
        case .japanese: "日本語"
        }
    }

    static var initial: Self {
        return .system
    }

    func resolved(preferred: [String] = Locale.preferredLanguages) -> Self {
        guard self == .system else { return self }
        for identifier in preferred {
            let language = Locale.Language(identifier: identifier)
            guard let code = language.languageCode?.identifier else { continue }
            if code == "zh", language.script?.identifier == "Hans" { return .chinese }
            if let choice = Self(rawValue: code), choice != .system { return choice }
        }
        return .english
    }

    private var formattingLocale: Locale {
        let identifier: String =
            switch self {
            case .system: Locale.current.identifier
            case .german: "de_DE"
            case .english: "en_US"
            case .spanish: "es_ES"
            case .french: "fr_FR"
            case .italian: "it_IT"
            case .portuguese: "pt_BR"
            case .chinese: "zh_Hans_CN"
            case .japanese: "ja_JP"
            }
        return Locale(identifier: identifier)
    }

    func catalog(errors: Bool = false) -> [String: String] {
        let folder = errors ? "Localization/Errors" : "Localization"
        let url = Bundle.main.url(forResource: rawValue, withExtension: "json", subdirectory: folder)
        guard let source = url else { return [:] }
        guard let data = try? Data(contentsOf: source) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }

    // Audio, update and recognition callbacks also build user-facing errors off the main thread.
    private struct Catalog {
        let language: AppLanguage
        let locale: Locale
        let translations: [String: String]
        let errors: [String: String]
    }
    private static let active = OSAllocatedUnfairLock(
        initialState: Catalog(
            language: .german, locale: AppLanguage.german.formattingLocale, translations: [:], errors: [:]))
    static var current: Self { active.withLock { $0.language } }
    static var locale: Locale { active.withLock { $0.locale } }

    func activate() {
        let choice = resolved()
        var translations = [String: String]()
        var errors = [String: String]()
        if choice != .german {
            for language in choice == .english ? [.english] : [Self.english, choice] {
                let messages = language.catalog(errors: true)
                errors.merge(messages) { _, local in local }
                translations.merge(messages) { _, local in local }
                translations.merge(language.catalog()) { _, local in local }
            }
        }
        let locale =
            self == .system && Locale.current.language.languageCode == choice.formattingLocale.language.languageCode
            ? Locale.current : choice.formattingLocale
        let catalog = Catalog(language: choice, locale: locale, translations: translations, errors: errors)
        Self.active.withLock { $0 = catalog }
    }

    static func localized(_ key: String) -> String {
        active.withLock { $0.translations[key] ?? key }
    }

    /// Only call for errors and warnings returned by the core, never for text, names or data fields.
    static func coreMessage(_ message: String) -> String {
        guard !message.isEmpty else { return message }
        let catalog = active.withLock { $0 }
        guard !catalog.errors.isEmpty else { return message }
        // The core can wrap a provider error. Match that context first, then one error.
        // Provider names and other substitutions stay literal.
        let contexts = [
            "{0} Du kannst die Aufnahme im Verlauf erneut verarbeiten.",
            "{0} Die Aufnahme konnte nicht gesichert werden.",
            "Nur die Transkription liegt vor. {0}",
            "Das Diktat konnte nicht lokal gespeichert werden. {0}",
        ]
        func argument(_ text: String, for key: String) -> String? {
            guard let slot = key.range(of: "{0}") else { return nil }
            let prefix = key[..<slot.lowerBound]
            let suffix = key[slot.upperBound...]
            guard text.hasPrefix(prefix), text.hasSuffix(suffix), text.count > prefix.count + suffix.count
            else { return nil }
            return String(text.dropFirst(prefix.count).dropLast(suffix.count))
        }
        func reason(_ text: String) -> String {
            if let exact = catalog.errors[text] { return catalog.translations[text] ?? exact }
            for (key, translation) in catalog.errors {
                guard let value = argument(text, for: key), !contexts.contains(key) else { continue }
                return (catalog.translations[key] ?? translation).replacingOccurrences(of: "{0}", with: value)
            }
            return text
        }
        for key in contexts {
            if let template = catalog.errors[key], let detail = argument(message, for: key) {
                return template.replacingOccurrences(of: "{0}", with: reason(detail))
            }
        }
        return reason(message)
    }
}

extension Error {
    /// App errors supply an explanation. A system error can otherwise expose a domain, number or file path.
    var spokelloMessage: String {
        if self is CancellationError || (self as? CocoaError)?.code == .userCancelled
            || (self as? URLError)?.code == .cancelled
        {
            return tr("Vorgang abgebrochen.")
        }
        if let message = (self as? LocalizedError)?.errorDescription, !message.isEmpty {
            return message
        }
        if let error = self as? CocoaError, error.isFileError {
            return tr("Dateizugriff fehlgeschlagen. Prüfe den Speicherort.")
        }
        if self is URLError { return tr("Keine Verbindung zum Anbieter. Prüfe dein Netz.") }
        return tr("Das hat nicht geklappt. Versuche es erneut.")
    }
}

/// Only literal UI keys are translated. Inserted names and content never become format strings or lookup keys.
func tr(_ key: String, _ arguments: Any...) -> String {
    let message = AppLanguage.localized(key)
    guard !arguments.isEmpty else { return message }
    var result = ""
    var tail = message[...]
    while let start = tail.firstIndex(of: "{"), let end = tail[start...].firstIndex(of: "}"),
        let index = Int(tail[tail.index(after: start)..<end]), arguments.indices.contains(index)
    {
        result += tail[..<start]
        result += String(describing: arguments[index])
        tail = tail[tail.index(after: end)...]
    }
    return result + tail
}
