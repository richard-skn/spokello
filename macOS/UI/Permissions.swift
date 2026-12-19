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
                "Text einfügen",
                model.granted
                    ? "Testtext einfügen, ganz ohne Ton."
                    : "Damit erlaubst du Whisperless, andere Apps zu steuern.", icon: "text.cursor"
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
                        .accessibilityLabel("Freigabe zum Einfügen öffnen")
                        .help("Zeigt die Freigabe unter „\(InsertionGuide.current.rawValue)“.")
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
            HStack {
                PageTitle("Berechtigungen", "Du entscheidest, worauf Whisperless zugreifen darf.")
                Button("Erneut prüfen") { model.updateSystem() }
                    .fixedSize()
                    .help("Prüft den Mikrofonzugriff und die Freigabe zum Einfügen auf diesem Mac.")
            }
            VStack(alignment: .leading, spacing: 12) {
                PermissionControls()
                if !model.granted {
                    HelpLine(
                        InsertionGuide.current == .selectedApps
                            ? "Wähle unter „\(InsertionGuide.current.rawValue)“ nur die Apps, in die du diktierst."
                            : "Aktiviere Whisperless unter „\(InsertionGuide.current.rawValue)“.",
                        icon: "hand.point.up.left")
                }
                if model.micPermission == .denied {
                    HelpLine(
                        "Erlaube Whisperless den Mikrofonzugriff in „Datenschutz & Sicherheit“.", icon: "mic.slash")
                }
                if !model.granted {
                    HelpLine(InsertionGuide.current.recovery, icon: "arrow.clockwise")
                } else if !model.hasMic {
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
                        Button(InsertionGuide.current.rawValue) {
                            if model.granted { model.openPrivacy("Accessibility") } else { model.askAccessibility() }
                        }
                    }.frame(width: 135)
                }
            }
            HelpLine("Der Chatkontext bleibt separat unter „Datenschutz“ einstellbar.", icon: "hand.raised")
        }
        .onAppear { model.updateSystem() }
        .onDisappear { model.accessHelper.close() }
    }
}
