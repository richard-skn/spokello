import SwiftUI

/// A read-only header. The system menu supplies the material and all actions.
struct MenuSummary: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let state = status
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Wordmark(size: 14.5)
                    Spacer(minLength: 0)
                    HStack(spacing: 5) {
                        Image(systemName: state.symbol).foregroundStyle(state.color)
                        Text(state.title)
                    }.font(.system(size: 12, weight: .medium))
                }
                Text(state.detail).font(.system(size: 12)).foregroundStyle(.secondary)
                    .padding(.leading, 35)
            }
            .frame(maxHeight: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Whisperless, \(state.title). \(state.detail)")
            if !model.isLocked && model.startupError.isEmpty {
                Divider()
                footer.frame(height: 48)
            }
        }
        .lineLimit(1).minimumScaleFactor(0.82)
        .padding(.horizontal, 16).frame(width: 322, height: 104)
        .allowsHitTesting(false)
    }

    private var status: (title: String, symbol: String, color: Color, detail: String) {
        if model.isLocked { return ("Gesperrt", "lock.fill", .secondary, "Zum Fortfahren den Mac entsperren.") }
        if !model.startupError.isEmpty {
            return (
                "Nicht verfügbar", "exclamationmark.triangle.fill", .orange, "Whisperless öffnen und Speicher prüfen."
            )
        }
        if model.meeting.active {
            return ("Meeting", "record.circle.fill", model.meeting.recording ? .red : .whisper, model.meeting.status)
        }
        if model.phase == .listening { return ("Aufnahme", "record.circle.fill", .red, activity) }
        if model.phase == .processing { return ("Verarbeitet", "ellipsis.circle.fill", .whisper, activity) }
        if model.metering { return ("Pegeltest", "mic.fill", .whisper, "Nur auf diesem Mac, ohne Übertragung.") }
        if model.keyBusy { return ("Prüfung", "key.fill", .whisper, "Zugriff wird geprüft.") }
        if model.transformBusy { return ("Verarbeitet", "ellipsis.circle.fill", .whisper, "Text wird bearbeitet.") }
        let now = Date()
        if let review = model.reviewDraft, review.expires > now {
            return ("Diktat prüfen", "text.bubble.fill", .whisper, "Prüfung in der App fortsetzen.")
        }
        let count = model.pending.lazy.filter { $0.expires > now }.count
        if count > 0 {
            return (
                count == 1 ? "1 Entwurf" : "\(count) Entwürfe", "text.bubble.fill", .whisper,
                model.pending.contains { $0.expires > now && $0.unconfirmed }
                    ? "Einfügen nicht bestätigt." : "Diktat in der Menüleiste verfügbar."
            )
        }
        if model.setupPending {
            return ("Einrichtung", "slider.horizontal.3", .whisper, "Einrichtung in der App fortsetzen.")
        }
        if model.prefs.isLocal && !model.speechReady {
            return ("Modell prüfen", "internaldrive", .orange, "Ein lokales Modell auswählen.")
        }
        if !model.speechReady {
            return ("Schlüssel fehlt", "key.fill", .orange, "Schlüssel für \(model.prefs.providerName) hinterlegen.")
        }
        if !model.hasMic { return ("Zugriff fehlt", "mic.slash.fill", .orange, "Mikrofonzugriff in macOS erlauben.") }
        if !model.microphoneAvailable {
            return ("Kein Mikrofon", "mic.slash.fill", .orange, "Mikrofon verbinden oder wechseln.")
        }
        if !model.granted {
            return ("Einfügen fehlt", "lock.fill", .orange, "Unter „Berechtigungen“ freigeben.")
        }
        if !model.shortcutsReady {
            let detail =
                model.shortcutError.isEmpty
                ? "Ein Diktierkürzel aktivieren." : "Tastenkürzel in der App neu zuweisen."
            return ("Kürzel prüfen", "keyboard", .orange, detail)
        }
        if model.prefs.isLocal { return ("Bereit", "internaldrive", .whisper, "Lokale Erkennung · " + languages) }
        if model.privateMode {
            return ("Bereit", "lock.fill", .whisper, "Spracherkennung über \(model.prefs.providerName).")
        }
        return ("Bereit", "checkmark.circle.fill", .green, languages)
    }

    private var activity: String {
        guard let take = model.active else { return "Diktat" }
        if take.probe { return "Probediktat · " + take.shortcut.name }
        if take.retry { return "Erneuter Versuch · " + take.shortcut.name }
        if take.shortcut.id == 3 { return take.shortcut.name }
        if take.destination == .note || take.noteCaret != nil { return "Notiz · " + take.shortcut.name }
        return take.shortcut.name
    }

    private var languages: String {
        let codes = model.prefs.languages
        if codes.isEmpty { return "Automatische Sprachwahl" }
        let locale = Locale(identifier: "de")
        let names = codes.prefix(2).compactMap { locale.localizedString(forLanguageCode: $0) }
        if codes.count > names.count { return "\(codes.count) Sprachen ausgewählt" }
        return names.joined(separator: " · ")
    }

    @ViewBuilder private var footer: some View {
        if model.privateMode || !model.settings.flag("stats") {
            Label(
                model.privateMode ? "Privatmodus · Kein Verlauf, keine Statistik" : "Statistik ausgeschaltet",
                systemImage: model.privateMode ? "hand.raised.fill" : "chart.bar"
            ).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            let today = model.stats.fields("today")
            let words = today.int("words")
            let dictations = today.int("dictations")
            let seconds = today.int("savedSeconds")
            HStack(spacing: 8) {
                metric(words == 1 ? "Wort heute" : "Wörter heute", compact(words))
                Divider().frame(height: 26)
                metric(dictations == 1 ? "Diktat" : "Diktate", compact(dictations))
                Divider().frame(height: 26)
                metric("Zeit gespart", "≈ " + timeSaved(seconds))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                "Heute, \(words) \(words == 1 ? "Wort" : "Wörter"), \(dictations) \(dictations == 1 ? "Diktat" : "Diktate"), etwa \(durationText(seconds)) gespart."
            )
        }
    }

    private func timeSaved(_ seconds: Int) -> String {
        if seconds < 3600 { return durationText(seconds) }
        if seconds >= 360_000 { return compact(seconds / 3600) + " h" }
        return "\(seconds / 3600) h \((seconds / 60) % 60) min"
    }

    private func compact(_ count: Int) -> String {
        if count < 1_000_000 { return countText(count) }
        if count >= 1_000_000_000 { return "> 999 Mio." }
        return count.formatted(
            .number.locale(Locale(identifier: "de_DE")).notation(.compactName).precision(.fractionLength(0...1)))
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.system(size: 15, weight: .semibold, design: .rounded)).monospacedDigit()
                .minimumScaleFactor(0.72)
            Text(label).font(.system(size: 11)).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity)
    }
}
