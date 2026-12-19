import ServiceManagement
import SwiftUI

struct LoginRow: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        PreferenceRow(
            "Beim Anmelden starten",
            model.autostart == .requiresApproval
                ? "macOS wartet auf deine Freigabe." : "Whisperless bleibt in der Menüleiste bereit.",
            icon: "power"
        ) {
            HStack {
                if model.autostart == .requiresApproval {
                    Button("Anmeldeobjekte") { SMAppService.openSystemSettingsLoginItems() }
                }
                Toggle(
                    "Beim Anmelden starten",
                    isOn: Binding(
                        get: {
                            model.autostart == .enabled || model.autostart == .requiresApproval
                        }, set: model.setAutostart)
                ).labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
        }
    }
}

struct SetupView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduced
    @UIState private var editingCredential = false
    private var step: Int { model.prefs.step }
    private var last: Bool { step == Preferences.lastSetupStep }
    private var navigationBlocked: Bool {
        model.busy || model.keyBusy || model.editingKey != nil || (step == 2 && editingCredential)
    }
    private var example: Shortcut {
        let shortcuts = model.prefs.shortcuts
        if let id = model.practiceShortcutID, shortcuts.indices.contains(id) { return shortcuts[id] }
        if shortcuts[1].enabled { return shortcuts[1] }
        return shortcuts.first { $0.enabled } ?? shortcuts[1]
    }

    private var storageHint: String {
        if model.privateMode {
            return "Keine automatische Ablage. Diktate werden weiterhin von OpenAI verarbeitet."
        }
        let history: String
        switch model.settings.int("historyDays") {
        case 0: history = "Kein Textverlauf"
        case -1: history = "Textverlauf ohne Frist"
        case 1: history = "1 Tag Textverlauf"
        case let days: history = "\(days) Tage Textverlauf"
        }
        let audio: String
        switch model.settings.string("audioMode") {
        case "all": audio = "Ton wird gespeichert"
        case "failures": audio = "Ton nur bei Fehlern"
        default: audio = "kein gespeicherter Ton"
        }
        return "\(history), \(audio). Der Privatmodus pausiert auch Statistik, Kontext und Lernen."
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if step == 0 {
                    Wordmark(size: 16, animated: true)
                } else {
                    Button {
                        model.goToStep(step - 1)
                    } label: {
                        Label("Zurück", systemImage: "chevron.left")
                    }
                }
                Spacer()
                Button("Überspringen") { model.dismissSetup() }
                    .help("Du kannst die Einrichtung später unter „Allgemein“ erneut öffnen.")
            }
            .disabled(navigationBlocked).buttonStyle(.plain)
            .font(.system(size: 13, weight: .medium)).foregroundStyle(Color.supportingText)
            .frame(height: 36).padding(.top, 36).padding(.horizontal, 32)
            GeometryReader { proxy in
                let compact = proxy.size.height < 570
                ScrollView {
                    VStack(spacing: compact ? 17 : 25) {
                        if step == 0 {
                            practice
                        } else {
                            SetupArtwork(step: step)
                            section
                        }
                        Button {
                            if last { model.dismissSetup() } else { model.goToStep(step + 1) }
                        } label: {
                            Text(last ? "Whisperless öffnen" : "Weiter")
                                .font(.system(size: 14, weight: .semibold))
                                .frame(minWidth: 110, minHeight: 41)
                        }
                        .buttonStyle(PrimaryButton()).disabled(navigationBlocked)
                    }
                    .frame(maxWidth: 530).padding(.horizontal, 32)
                    .padding(.top, compact ? 8 : 18).padding(.bottom, compact ? 20 : 60)
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                }.id(step).transition(.opacity)
            }
        }
        .background(WorkspaceMaterial(role: .setup))
        .animation(reduced ? nil : .easeInOut(duration: 0.16), value: step)
    }

    private func title(_ heading: String, _ detail: String) -> some View {
        VStack(spacing: 9) {
            Text(heading).font(.system(size: 30, weight: .bold)).tracking(-0.7)
                .accessibilityAddTraits(.isHeader)
            Text(detail).font(.system(size: 15)).foregroundStyle(Color.supportingText).lineSpacing(3)
        }.multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }

    private var practice: some View {
        let style = example.customStyle ?? model.prefs.style
        let result = !model.practiceLabel.isEmpty
        return VStack(spacing: 24) {
            PracticeKeyboard(shortcut: example)
            title("Diktieren per Tastendruck", style.hint)
            HStack(spacing: 7) {
                Image(
                    systemName: result ? (model.practiceActive ? "keyboard" : "checkmark.circle.fill") : "mic.slash")
                Text(result ? model.practiceLabel : "Probier’s aus. Das Mikrofon bleibt aus.")
            }.font(.system(size: 13, weight: .medium))
                .foregroundStyle(result ? Color.whisper : Color.secondary)
                .accessibilityElement(children: .combine)
            if !model.shortcutError.isEmpty {
                HelpLine(model.shortcutError, icon: "exclamationmark.triangle")
            } else if !example.enabled {
                HelpLine(
                    "Alle Kürzel sind ausgeschaltet. Du kannst die Tasten hier mit der Maus testen.", icon: "keyboard"
                )
            }
            SetupOptions(name: "Tastenkürzel und Bedienung") {
                ModeChooser()
                KeyboardList(compact: true)
                HelpLine(
                    "Klicke auf ein Kürzel, um es neu zu belegen. Individuelle Bedienarten änderst du unter „Tastenkürzel“.",
                    icon: "keyboard")
            }
        }
    }

    @ViewBuilder private var section: some View {
        switch step {
        case 1:
            title(
                "Berechtigungen",
                "Das Mikrofon ist nur beim Diktat und beim Pegeltest aktiv. Whisperless sendet deinen Text nie ab.")
            PermissionControls()
            SetupOptions(name: "Mikrofon und Sprachen") {
                MicrophoneControl()
                LanguageControl()
            }
        case 2:
            title(
                "Mit OpenAI verbinden",
                model.prefs.live
                    ? "Im Live-Modus erhält OpenAI deine Stimme schon beim Sprechen. Die Kosten hängen vom Modell ab."
                    : "Deine Aufnahme geht nach dem Diktat an OpenAI. Die Kosten hängen vom Modell ab.")
            AccessPanel(editingCredential: $editingCredential).id(model.keyFieldID)
            SetupOptions(name: "Modelle und Verarbeitung") {
                ProcessingChoice()
                ModelSelection()
                HelpLine(
                    "Die Prüfung liest die Modell-ID bei OpenAI. Die Erkennung testest du mit einem Probediktat.",
                    icon: "lock.shield")
            }
        case 3:
            title("Dein erstes Diktat", "Lies den Satz vor oder sag etwas Eigenes. Der Text bleibt hier im Test.")
            ProbeControl()
        default:
            title(
                "In deiner Menüleiste",
                "Über das Wellensymbol erreichst du Mikrofon, Bedienung und Privatmodus, auch wenn du das Fenster schließt."
            )
            PanelGroup {
                PreferenceRow("Privatmodus", storageHint, icon: "hand.raised") {
                    Toggle(
                        "Privatmodus",
                        isOn: Binding(get: { model.privateMode }, set: { model.storage("privateMode", $0) })
                    ).labelsHidden().toggleStyle(.switch).controlSize(.small).disabled(model.busy)
                }
                FineLine()
                LoginRow()
            }
        }
    }
}

private struct SetupOptions<Content: View>: View {
    @EnvironmentObject private var model: AppModel
    let name: String
    @ViewBuilder let content: () -> Content
    @UIState private var expanded = false

    var body: some View {
        VStack(spacing: 15) {
            Button {
                expanded.toggle()
                if !expanded { model.stopMeter() }
            } label: {
                HStack(spacing: 6) {
                    Text(name)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                }
                .padding(.vertical, 4).contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(Color.whisper).font(.system(size: 13, weight: .medium))
            .accessibilityValue(expanded ? "Erweitert" : "Reduziert")
            .disabled(model.busy || model.keyBusy || model.editingKey != nil)
            if expanded { content() }
        }
    }
}
