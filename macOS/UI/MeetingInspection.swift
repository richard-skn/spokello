import SwiftUI

/// A passive view of the existing detector. Expanding it must never request access or sample audio.
struct MeetingInspection: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var detection: MeetingDetection
    @ObservedObject var session: MeetingSession
    @Binding var showApps: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if session.armedFor != nil {
                HelpLine(
                    tr("Eine automatische Aufnahme ist freigegeben. Deaktiviere sie vor einem Test."),
                    icon: "exclamationmark.triangle")
            } else if !MeetingDetection.supported {
                Text(tr("Die Anruferkennung benötigt macOS 14.2 oder neuer und Zugriff auf den Audiostatus."))
            } else if !model.prefs.detectsMeetings {
                Text(tr("Die Erkennung ist aus. Aktiviere oben „Anrufe erkennen“."))
            } else if !model.meetingHintsAllowed || model.isolated || model.settings.isEmpty {
                Text(tr("Die Anruferkennung ist momentan nicht verfügbar."))
            } else {
                Text(detection.signal.explanation(detection.notice))
                if detection.signal == .excluded {
                    Button(tr("Datenschutz")) { model.navigate(.privacy) }
                } else if detection.signal == .unknownApp {
                    Button(tr("Apps auswählen")) { showApps = true }
                        .disabled(!session.available(model))
                }
                let missingAccess = model.prefs.recognizesMeetingSites && !model.granted
                if missingAccess {
                    HelpLine(
                        tr(
                            "Für den Plattformnamen im Browser fehlen die Bedienungshilfen. Browserhinweise bleiben möglich."
                        ))
                }
                if !model.hasMic {
                    HelpLine(
                        tr(
                            "Zum Aufnehmen fehlt Spokello die Mikrofonfreigabe. Die Erkennung arbeitet unabhängig davon."
                        ))
                }
                if missingAccess || !model.hasMic {
                    Button(tr("Berechtigungen")) { model.navigate(.general) }
                } else if !model.microphoneAvailable {
                    HelpLine(tr("Das gewählte Mikrofon ist nicht verfügbar."))
                    Button(tr("Audio & Sprache")) { model.navigate(.audio) }
                }
                HelpLine(tr("Die Prüfung selbst startet keine Aufnahme."))
            }
        }
        .font(.system(size: 13)).buttonStyle(TextAction())
        .fixedSize(horizontal: false, vertical: true)
    }
}

extension MeetingSignal {
    fileprivate func explanation(_ notice: MeetingDetection.Notice) -> String {
        switch self {
        case .checking:
            return tr("Der Audiostatus wird geprüft.")
        case .unavailable:
            return tr("macOS liefert keinen verlässlichen Audiostatus. Bereite die Aufnahme bei Bedarf manuell vor.")
        case .quiet:
            return tr("Kein Mikrofonsignal einer anderen App. Prüfe das Mikrofon in der Anruf-App.")
        case .unknownApp:
            return tr("Das Mikrofon ist aktiv. Die App konnte nicht zugeordnet werden. Du kannst sie hinzufügen.")
        case .excluded:
            return tr("Eine App-Ausnahme verhindert die Zuordnung. Prüfe deine Ausnahmen unter „Datenschutz“.")
        case .baseline:
            return tr(
                "Das Mikrofon war beim Einschalten der Erkennung schon aktiv. Bereite die Aufnahme manuell vor.")
        case .recent:
            return tr("Die App war gerade schon aktiv. Erst nach zwei Minuten Pause ist ein neuer Hinweis möglich.")
        case .pending:
            return tr("Mikrofon aktiv. Spokello wartet auf drei Sekunden durchgehende Nutzung.")
        case .detected(let browser):
            let source = browser ? tr("Ein Browser nutzt das Mikrofon.") : tr("Eine Anruf-App nutzt das Mikrofon.")
            let reason: String
            switch notice {
            case .waiting: return source
            case .pageOpen: reason = tr("„Meetings“ war schon geöffnet. Deshalb erschien kein zusätzlicher Hinweis.")
            case .busy: reason = tr("Spokello war beschäftigt oder das Hinweisfenster war belegt.")
            case .offered: reason = tr("Der Hinweis wurde bereits angezeigt.")
            case .site: reason = tr("Die Plattform wurde im Hinweis genannt.")
            case .genericBrowser: reason = tr("Die Plattform war unklar. Der Hinweis nannte nur den Browser.")
            }
            return tr("{0} {1}", source, reason)
        }
    }
}
