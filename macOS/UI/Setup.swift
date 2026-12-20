import ServiceManagement
import SwiftUI

struct LoginRow: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        PreferenceRow(
            tr("Beim Anmelden starten"),
            model.autostart == .requiresApproval
                ? tr("macOS wartet auf deine Freigabe.") : "",
            icon: "power"
        ) {
            HStack {
                if model.autostart == .requiresApproval {
                    Button(tr("Anmeldeobjekte")) { SMAppService.openSystemSettingsLoginItems() }
                }
                Toggle(
                    tr("Beim Anmelden starten"),
                    isOn: Binding(
                        get: {
                            model.autostart == .enabled || model.autostart == .requiresApproval
                        }, set: model.setAutostart)
                ).labelsHidden().toggleStyle(WhisperSwitch()).controlSize(.small)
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
        if let id = model.practiceShortcutID, let key = model.prefs.visibleShortcuts.first(where: { $0.id == id }) {
            return key
        }
        return model.prefs.exerciseKey
    }

    private var storageHint: String {
        if model.privateMode {
            return model.prefs.isLocal
                ? tr("Keine automatische Ablage. Deine Diktate bleiben auf diesem Mac.")
                : tr(
                    "Keine automatische Ablage. Diktate werden weiterhin von {0} verarbeitet.",
                    model.prefs.providerName)
        }
        let history: String
        switch model.settings.int("historyDays") {
        case 0: history = tr("Kein Textverlauf")
        case -1: history = tr("Textverlauf ohne Frist")
        case 1: history = tr("1 Tag Textverlauf")
        case let days: history = tr("{0} Tage Textverlauf", days)
        }
        let audio: String
        switch model.settings.string("audioMode") {
        case "all": audio = tr("Ton wird gespeichert")
        case "failures": audio = tr("Ton nur bei Fehlern")
        default: audio = tr("kein gespeicherter Ton")
        }
        return tr("{0}, {1}. Der Privatmodus pausiert auch Statistik, Kontext und Lernen.", history, audio)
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
                        Text(tr("Zurück"))
                    }
                }
                Spacer()
                if step == 0 {
                    Image(systemName: "globe").accessibilityHidden(true)
                    AppLanguageMenu(width: 186).padding(.trailing, 12)
                }
                Button(tr("Überspringen")) { model.dismissSetup() }
                    .help(tr("Du kannst die Einrichtung später unter „Allgemein“ erneut öffnen."))
            }
            .accessibilityElement(children: .contain).accessibilityLabel(tr("Einrichtung"))
            .disabled(navigationBlocked).buttonStyle(.plain)
            .font(.system(size: 13, weight: .medium)).foregroundStyle(Color.supportingText)
            .frame(height: 36).padding(.top, 36).padding(.horizontal, 32)
            GeometryReader { proxy in
                let compact = proxy.size.height < 470
                ScrollView {
                    VStack(spacing: compact ? 12 : (step == 2 ? 16 : 25)) {
                        if step == 0 {
                            practice
                        } else {
                            if !compact || step != 2 { SetupArtwork(step: step) }
                            section
                        }
                    }
                    .frame(maxWidth: 530).padding(.horizontal, 32)
                    .padding(.vertical, compact ? 8 : 14)
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                }.id(step).transition(.opacity)
            }
            Button {
                if last { model.dismissSetup() } else { model.goToStep(step + 1) }
            } label: {
                Text(last ? tr("Spokello öffnen") : tr("Weiter"))
                    .font(.system(size: 14, weight: .semibold))
                    .frame(minWidth: 110, minHeight: 41)
            }
            .buttonStyle(PrimaryButton()).disabled(navigationBlocked)
            .padding(.top, 12).padding(.bottom, 24)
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
            title(tr("Diktieren per Tastendruck"), style.hint)
            HStack(spacing: 7) {
                Image(
                    systemName: result ? (model.practiceActive ? "keyboard" : "checkmark.circle.fill") : "mic.slash")
                Text(result ? model.practiceLabel : tr("Probier’s aus. Das Mikrofon bleibt aus."))
            }.font(.system(size: 13, weight: .medium))
                .foregroundStyle(result ? Color.whisper : Color.secondary)
                .accessibilityElement(children: .combine)
            if !model.shortcutError.isEmpty {
                HelpLine(model.shortcutError, icon: "exclamationmark.triangle")
            } else if !example.enabled {
                HelpLine(
                    tr("Alle Kürzel sind ausgeschaltet. Du kannst die Tasten hier mit der Maus testen."),
                    icon: "keyboard"
                )
            }
            SetupOptions(name: tr("Tastenkürzel und Bedienung")) {
                ModeChooser()
                KeyboardList(compact: true)
                HelpLine(
                    tr(
                        "Klicke auf ein Kürzel, um es neu zu belegen. Individuelle Bedienarten änderst du unter „Tastenkürzel“."
                    ),
                    icon: "keyboard")
            }
        }
    }

    @ViewBuilder private var section: some View {
        switch step {
        case 1:
            title(tr("Berechtigungen"), tr("Erlaube das Mikrofon und das Einfügen in Textfelder."))
            PermissionControls()
            SetupOptions(name: tr("Mikrofon und Sprachen")) {
                PanelGroup {
                    MicrophoneControl()
                    FineLine()
                    LanguageControl()
                }
            }
        case 2:
            title(
                tr("Spracherkennung wählen"),
                tr(
                    "Bei einem API-Anbieter fallen je nach Modell Kosten an. Lokale Modelle verarbeiten Ton auf deinem Mac."
                )
            )
            ProviderCatalog(editing: $editingCredential)
                .onAppear { model.refreshKeyStatus(catalog: true) }
        case 3:
            title(
                tr("Dein erstes Diktat"),
                tr("Lies den Satz vor oder sag etwas Eigenes. Der Text bleibt hier im Test."))
            PanelGroup { ProbeControl() }
        default:
            title(
                tr("In deiner Menüleiste"),
                tr(
                    "Über das Wellensymbol erreichst du Mikrofon, Bedienung und Privatmodus, auch wenn du das Fenster schließt."
                )
            )
            PanelGroup {
                PreferenceRow(tr("Privatmodus"), storageHint, icon: "hand.raised") {
                    Toggle(
                        tr("Privatmodus"),
                        isOn: Binding(get: { model.privateMode }, set: { model.storage("privateMode", $0) })
                    ).labelsHidden().toggleStyle(WhisperSwitch()).controlSize(.small).disabled(model.busy)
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
            } label: {
                Text(expanded ? tr("Weniger anzeigen") : name)
            }
            .buttonStyle(TextAction())
            .accessibilityValue(expanded ? tr("Erweitert") : tr("Reduziert"))
            .disabled(model.busy || model.keyBusy || model.editingKey != nil)
            if expanded { content() }
        }
    }
}
