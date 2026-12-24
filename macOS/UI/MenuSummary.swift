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
            .accessibilityLabel("Spokello, \(state.title). \(state.detail)")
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
        if model.isLocked {
            return (tr("Gesperrt"), "lock.fill", .secondary, tr("Zum Fortfahren den Mac entsperren."))
        }
        if !model.startupError.isEmpty {
            return (
                tr("Nicht verfügbar"), "exclamationmark.triangle.fill", .orange,
                tr("Spokello öffnen und Speicher prüfen.")
            )
        }
        if model.meeting.active {
            return (
                tr("Meeting"), "record.circle.fill", model.meeting.recording ? .red : .whisper, model.meeting.status
            )
        }
        if model.phase == .listening { return (tr("Aufnahme"), "record.circle.fill", .red, activity) }
        if model.processingDictation { return (tr("Verarbeitet"), "ellipsis.circle.fill", .whisper, activity) }
        if model.metering {
            return (tr("Pegeltest"), "mic.fill", .whisper, tr("Nur auf diesem Mac, ohne Übertragung."))
        }
        if model.keyBusy { return (tr("Prüfung"), "key.fill", .whisper, tr("Zugriff wird geprüft.")) }
        if model.transformBusy {
            return (tr("Verarbeitet"), "ellipsis.circle.fill", .whisper, tr("Text wird bearbeitet."))
        }
        let now = Date()
        if let review = model.reviewDraft, review.expires > now {
            return (tr("Diktat prüfen"), "text.bubble.fill", .whisper, tr("Prüfung in der App fortsetzen."))
        }
        let count = model.pending.lazy.filter { $0.expires > now }.count
        if count > 0 {
            return (
                count == 1 ? tr("1 Entwurf") : tr("{0} Entwürfe", count), "text.bubble.fill", .whisper,
                model.pending.contains { $0.expires > now && $0.unconfirmed }
                    ? tr("Einfügen nicht bestätigt.") : tr("Diktat in der Menüleiste verfügbar.")
            )
        }
        if model.setupPending {
            return (tr("Einrichtung"), "slider.horizontal.3", .whisper, tr("Einrichtung in der App fortsetzen."))
        }
        if model.prefs.isLocal && !model.speechReady {
            return (tr("Modell prüfen"), "internaldrive", .orange, tr("Ein lokales Modell auswählen."))
        }
        if !model.speechReady {
            return (
                tr("Schlüssel fehlt"), "key.fill", .orange,
                tr("Schlüssel für {0} hinterlegen.", model.prefs.providerName)
            )
        }
        if !model.hasMic {
            return (tr("Zugriff fehlt"), "mic.slash.fill", .orange, tr("Mikrofonzugriff in macOS erlauben."))
        }
        if !model.microphoneAvailable {
            return (tr("Kein Mikrofon"), "mic.slash.fill", .orange, tr("Mikrofon verbinden oder wechseln."))
        }
        if !model.insertionReady {
            return (tr("Einfügen fehlt"), "lock.fill", .orange, tr("Unter „Allgemein → Berechtigungen“ freigeben."))
        }
        if model.needsInputAccess && !model.inputAccess {
            return (tr("Zugriff fehlt"), "keyboard", .orange, tr("Eingabeüberwachung"))
        }
        if !model.shortcutsReady {
            let detail =
                model.shortcutError.isEmpty
                ? tr("Ein Diktierkürzel aktivieren.") : tr("Tastenkürzel in der App neu zuweisen.")
            return (tr("Kürzel prüfen"), "keyboard", .orange, detail)
        }
        if model.prefs.isLocal {
            return (tr("Bereit"), "internaldrive", .whisper, tr("Lokale Erkennung · ") + languages)
        }
        if model.privateMode {
            return (tr("Bereit"), "lock.fill", .whisper, tr("Spracherkennung über {0}.", model.prefs.providerName))
        }
        return (tr("Bereit"), "checkmark.circle.fill", .green, languages)
    }

    private var activity: String {
        guard let take = model.active else { return tr("Diktat") }
        if take.probe { return tr("Probediktat · ") + take.shortcut.name }
        if take.retry { return tr("Erneuter Versuch · ") + take.shortcut.name }
        if take.shortcut.id == 3 { return take.shortcut.name }
        if take.destination == .note || take.noteCaret != nil { return tr("Notiz · ") + take.shortcut.name }
        return take.shortcut.name
    }

    private var languages: String {
        let codes = model.prefs.languages
        if codes.isEmpty { return tr("Automatische Sprachwahl") }
        let locale = AppLanguage.locale
        let names = codes.prefix(2).compactMap { locale.localizedString(forLanguageCode: $0) }
        if codes.count > names.count { return tr("{0} Sprachen ausgewählt", codes.count) }
        return names.joined(separator: " · ")
    }

    @ViewBuilder private var footer: some View {
        if model.privateMode || !model.settings.flag("stats") {
            Label(
                model.privateMode ? tr("Privatmodus · Kein Verlauf, keine Statistik") : tr("Statistik ausgeschaltet"),
                systemImage: model.privateMode ? "hand.raised.fill" : "chart.bar"
            ).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            let today = model.stats.fields("today")
            let words = today.int("words")
            let dictations = today.int("dictations")
            let seconds = today.int("savedSeconds")
            HStack(spacing: 8) {
                metric(words == 1 ? tr("Wort heute") : tr("Wörter heute"), compact(words))
                Divider().frame(height: 26)
                metric(dictations == 1 ? tr("Diktat") : tr("Diktate"), compact(dictations))
                Divider().frame(height: 26)
                metric(tr("Zeit gespart"), "≈ " + timeSaved(seconds))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                tr(
                    "Heute, {0} {1}, {2} {3}, etwa {4} gespart.", words, words == 1 ? tr("Wort") : tr("Wörter"),
                    dictations, dictations == 1 ? tr("Diktat") : tr("Diktate"), durationText(seconds))
            )
        }
    }

    private func timeSaved(_ seconds: Int) -> String {
        if seconds < 3600 { return durationText(seconds, compact: true) }
        if seconds >= 360_000 { return compact(seconds / 3600) + tr(" h") }
        return tr("{0} h {1} min", seconds / 3600, (seconds / 60) % 60)
    }

    private func compact(_ count: Int) -> String {
        if count < 1_000_000 { return countText(count) }
        if count >= 1_000_000_000 { return tr("> 999 Mio.") }
        return count.formatted(
            .number.locale(AppLanguage.locale).notation(.compactName).precision(.fractionLength(0...1)))
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.system(size: 15, weight: .semibold, design: .rounded)).monospacedDigit()
                .minimumScaleFactor(0.72)
            Text(label).font(.system(size: 11)).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity)
    }
}
