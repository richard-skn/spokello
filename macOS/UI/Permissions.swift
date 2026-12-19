import AVFoundation
import SwiftUI

struct PermissionControls: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        PanelGroup {
            PreferenceRow("Mikrofon", "Für deine Stimme und den lokalen Pegeltest.", icon: "mic") {
                switch model.micPermission {
                case .authorized:
                    InfoBadge(name: "Erlaubt", good: true)
                case .restricted:
                    InfoBadge(name: "Auf diesem Mac eingeschränkt")
                default:
                    Button(model.micPermission == .notDetermined ? "Erlauben" : "Einstellungen öffnen") {
                        model.microphoneAccess(test: false)
                    }
                    .accessibilityLabel(
                        model.micPermission == .notDetermined
                            ? "Mikrofon erlauben" : "Mikrofon in den Systemeinstellungen öffnen")
                }
            }
            FineLine()
            PreferenceRow(
                "Bedienungshilfen",
                model.granted
                    ? "Testtext einfügen, ganz ohne Ton."
                    : "Damit Whisperless das aktive Feld prüfen und Text einfügen kann.", icon: "text.cursor"
            ) {
                if model.granted {
                    HStack(spacing: 10) {
                        InfoBadge(name: "Erlaubt", good: true)
                        Button("Einfügen testen …") { model.startInsertionTest() }
                            .disabled(!model.canStartInsertionTest)
                            .accessibilityHint(
                                "Wähle in einer anderen App ein leeres Feld und bestätige den Testtext."
                            )
                            .help("Der Testtext wird erst nach deiner Bestätigung eingefügt. Kein API-Aufruf.")
                    }
                } else {
                    Button("Öffnen …") { model.askAccessibility() }
                        .accessibilityLabel("Bedienungshilfen öffnen")
                        .help("Öffnet die Systemeinstellungen und eine Hilfe zum Ziehen des App-Symbols.")
                }
            }
        }
        .disabled(model.busy || model.keyBusy || model.isLocked)
    }
}

struct PermissionsPage: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        PageColumn {
            PageTitle("Berechtigungen", "Du entscheidest, worauf Whisperless zugreifen darf.")
            VStack(alignment: .leading, spacing: 12) {
                PermissionControls()
                if !model.granted {
                    HelpLine(
                        "Öffne die Bedienungshilfen und aktiviere Whisperless. Fehlt die App in der Liste, ziehe das App-Symbol hinein oder füge sie mit „+“ hinzu.",
                        icon: "hand.point.up.left")
                }
                if model.micPermission == .denied {
                    HelpLine(
                        "Erlaube Whisperless den Mikrofonzugriff in „Datenschutz & Sicherheit“.", icon: "mic.slash")
                }
                if !model.permissionsReady {
                    HelpLine(
                        "Falls macOS einen Neustart der App verlangt, beende Whisperless mit ⌘ Q und öffne sie erneut.",
                        icon: "arrow.clockwise")
                }
            }
            if model.hasMic {
                VStack(alignment: .leading, spacing: 10) {
                    MicrophoneControl()
                    HelpLine(
                        "Der Pegeltest bleibt auf dem Mac. Nach zwölf Sekunden endet er automatisch.",
                        icon: "waveform")
                }
            }
            PanelGroup("Systemeinstellungen") {
                PreferenceRow("Datenschutz & Sicherheit", "Freigaben ansehen oder zurücknehmen.", icon: "lock") {
                    Menu("Öffnen") {
                        Button("Mikrofon") { model.openPrivacy("Microphone") }
                        Button("Bedienungshilfen") {
                            if model.granted { model.openPrivacy("Accessibility") } else { model.askAccessibility() }
                        }
                    }.frame(width: 135)
                }
            }
            HStack {
                HelpLine("Der Chatkontext bleibt separat unter „Datenschutz“ einstellbar.", icon: "hand.raised")
                Spacer()
                Button("Erneut prüfen") { model.updateSystem() }
            }
        }
        .onAppear { model.updateSystem() }
        .onDisappear { model.accessHelper.close() }
    }
}
