import AppKit
import SwiftUI

struct ProviderLogo: View {
    let id: String
    var size: CGFloat = 25
    private static let images: [String: NSImage] = {
        var result: [String: NSImage] = [:]
        for id in SpeechCatalog.providers + ["huggingface"] {
            var file = Bundle.main.url(forResource: id, withExtension: "svg", subdirectory: "Providers")
            if let file, let image = NSImage(contentsOf: file) {
                image.isTemplate = true
                result[id] = image
            }
        }
        return result
    }()
    var body: some View {
        Group {
            if let image = Self.images[id] {
                Image(nsImage: image).resizable().renderingMode(.template).scaledToFit()
            } else {
                Image(systemName: "waveform").resizable().scaledToFit()
            }
        }.frame(width: size, height: size).accessibilityHidden(true)
    }
}

struct AccessPanel: View {
    @EnvironmentObject private var model: AppModel
    let id: String
    @Binding var editing: Bool
    @UIState private var key = ""
    @UIState private var replacing = false
    @UIState private var confirmRemoval = false
    @FocusState private var focused: Bool
    private var provider: String { SpeechCatalog.provider(id) }
    private var name: String { SpeechCatalog.name(provider) }
    private var connected: Bool { model.connected(provider) }

    var body: some View {
        #if SPOKELLO_DEV
            PreferenceRow(tr("API-Schlüssel"), tr("Die Vorschau verwendet einen Beispielschlüssel."), icon: "key") {
                Button(connected ? tr("Entfernen") : tr("Verbinden")) {
                    if connected {
                        model.storedProviders.remove(provider)
                    } else {
                        model.storedProviders.insert(provider)
                    }
                }
            }
        #else
            credentialForm
        #endif
    }

    private var credentialForm: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 10) {
                Text(tr("API-Schlüssel")).font(.system(size: 13, weight: .medium))
                Spacer()
                if connected && !replacing {
                    Button(tr("Prüfen")) { model.checkKey(for: id) }
                    Button(tr("Ersetzen")) {
                        replacing = true
                        focused = true
                    }
                    Button(tr("Entfernen"), role: .destructive) { confirmRemoval = true }
                } else if provider == "openai" {
                    Link(tr("Schlüssel erstellen"), destination: URL(string: "https://platform.openai.com/api-keys")!)
                        .font(.callout)
                }
            }
            if !connected || replacing {
                HStack(spacing: 10) {
                    SecureField(tr("Schlüssel für {0}", name), text: $key)
                        .textFieldStyle(.plain).focused($focused).onSubmit(submit)
                        .disabled(model.isolated)
                        .padding(.horizontal, 10).frame(height: 34)
                        .background(Color.quiet, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .accessibilityLabel(tr("API-Schlüssel für {0}", name))
                    if replacing || !key.isEmpty {
                        Button(tr("Abbrechen")) {
                            key = ""
                            replacing = false
                        }
                    }
                    Button(tr("Verbinden"), action: submit).buttonStyle(PrimaryButton())
                        .disabled(key.isEmpty || model.keyBusy)
                }
            }
            if model.keyProvider == provider && (model.keyBusy || !model.keyResult.isEmpty) {
                HStack(spacing: 8) {
                    if model.keyBusy {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: model.keyProblem ? "exclamationmark.circle" : "checkmark.circle.fill")
                            .foregroundStyle(model.keyProblem ? .orange : .green).accessibilityHidden(true)
                    }
                    Text(model.keyBusy ? tr("Zugang wird geprüft …") : model.keyResult)
                        .fixedSize(horizontal: false, vertical: true).font(.callout)
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 13)
        .disabled(model.busy || model.transformBusy || model.keyBusy)
        .onChange(of: model.keyBusy) { _, busy in if !busy && !model.keyProblem { replacing = false } }
        .onChange(of: replacing || !key.isEmpty) { _, value in editing = value }
        .onDisappear {
            key = ""
            editing = false
        }
        .onChange(of: model.isLocked) { _, locked in
            if locked {
                key = ""
                replacing = false
            }
        }
        .alert(tr("Schlüssel für {0} entfernen?", name), isPresented: $confirmRemoval) {
            Button(tr("Abbrechen"), role: .cancel) {}
            Button(tr("Entfernen"), role: .destructive) { model.removeKey(for: id) }
        } message: {
            Text(
                tr(
                    "Der Schlüssel bleibt beim Anbieter gültig. Alle Aufgaben mit {0} brauchen danach einen neuen Schlüssel.",
                    name)
            )
        }
    }

    private func submit() {
        guard !model.keyBusy, !key.isEmpty else { return }
        model.checkKey(key, for: id)
        key = ""
        focused = false
    }
}

struct AssignModelMenu: View {
    @EnvironmentObject private var model: AppModel
    let id: String
    var body: some View {
        Menu {
            ForEach(SpeechUse.allCases) { use in
                Button {
                    model.prefs.assignSpeech(id, to: use)
                } label: {
                    Label(use.title, systemImage: model.prefs.forUse(use).batchModel == id ? "checkmark" : use.icon)
                }
            }
        } label: {
            Text(model.prefs.assignedUses(id).isEmpty ? tr("Verwenden für") : tr("Zuweisung"))
        }.fixedSize().accessibilityLabel(tr("Modell zuweisen")).help(
            tr("Unter „Audio & Sprache“ lassen sich alle Aufgaben getrennt einstellen."))
    }
}

private struct ProviderConfiguration: View {
    @EnvironmentObject private var model: AppModel
    let provider: String
    @Binding var editing: Bool
    @UIState private var preview: String?
    @UIState private var customText = false
    @UIState private var custom = false
    @UIState private var candidate = ""
    @UIState private var validation = ""

    private var id: String { preview ?? model.prefs.preferredModel(provider) }
    private var active: Bool { model.prefs.provider == provider }
    private var connected: Bool { model.connected(provider) }
    private var disabled: Bool { model.busy || model.keyBusy || model.transformBusy || editing }
    private var label: String { SpeechCatalog.name(provider) }

    private func select(_ choice: String, text: Bool) {
        if text {
            model.prefs.assignText(choice, to: .dictation)
        } else {
            preview = choice
            if active { model.prefs.assignSpeech(choice, to: .dictation) } else { model.prefs.rememberModel(choice) }
        }
        model.keyResult = ""
    }

    private func menu(text: Bool) -> some View {
        let catalog =
            text ? SpeechCatalog.textModels : SpeechCatalog.models.filter { SpeechCatalog.provider($0) == provider }
        let selected = text ? model.prefs.textModel : id
        return SettingMenu(text ? tr("Textmodell") : tr("Sprachmodell"), SpeechCatalog.title(selected), width: 248) {
            ForEach(catalog.contains(selected) ? catalog : [selected] + catalog, id: \.self) { item in
                Button {
                    select(item, text: text)
                } label: {
                    if item == selected {
                        Label(SpeechCatalog.title(item), systemImage: "checkmark")
                    } else {
                        Text(SpeechCatalog.title(item))
                    }
                }
            }
            if provider == "openai" {
                Divider()
                Button(tr("Eigene Modell-ID …")) {
                    customText = text
                    candidate = ""
                    validation = ""
                    custom = true
                }
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PanelGroup {
                HStack(spacing: 10) {
                    ProviderLogo(id: provider, size: 21)
                    Text(label).font(.headline)
                    Spacer(minLength: 4)
                    if connected {
                        if model.setup {
                            if !active {
                                Button(tr("Für Diktate verwenden")) { model.prefs.assignSpeech(id, to: .dictation) }
                            } else {
                                Label(tr("Aktiv"), systemImage: "checkmark").foregroundStyle(Color.whisper)
                            }
                        } else {
                            AssignModelMenu(id: id)
                        }
                    }
                }.padding(.horizontal, 16).padding(.vertical, 13).disabled(disabled)
                FineLine()
                AccessPanel(id: id, editing: $editing).id(model.keyFieldID)
                FineLine()
                PreferenceRow(tr("Sprachmodell"), icon: "mic") { menu(text: false) }.disabled(disabled)
                if active && provider == "openai" {
                    FineLine()
                    ProcessingChoice().disabled(disabled)
                    if !model.prefs.textChoice(for: .dictation).contains("/") {
                        FineLine()
                        PreferenceRow(tr("Textkorrektur"), icon: "text.badge.checkmark") {
                            ChoiceStrip(
                                title: tr("Textkorrektur"),
                                selection: Binding(
                                    get: { model.prefs.correctWithOpenAI },
                                    set: { model.prefs.assignText($0 ? model.prefs.textModel : "", to: .dictation) }),
                                choices: [(false, tr("Schnell")), (true, tr("Mit OpenAI"))], compact: true
                            )
                            .frame(width: 248)
                        }.disabled(disabled)
                        if model.prefs.correctWithOpenAI {
                            FineLine()
                            PreferenceRow(tr("Textmodell"), icon: "text.alignleft") {
                                menu(text: true)
                            }.disabled(disabled)
                        }
                    } else {
                        FineLine()
                        TextModelChoice(use: .dictation).disabled(disabled)
                    }
                } else if active && !model.setup {
                    FineLine()
                    TextModelChoice(use: .dictation).disabled(disabled)
                }
            }
            if provider == "deepgram" {
                HelpLine(
                    tr("Der Ausschluss von Modelltraining bei Deepgram kann je nach Tarif mehr kosten."),
                    icon: "info.circle")
            } else if provider == "elevenlabs" {
                HelpLine(
                    tr(
                        "Die Prüfung ruft die Modellliste ab. Der Scribe-Zugriff zeigt sich erst beim Diktieren. ElevenLabs kann Audio und Text speichern."
                    ),
                    icon: "info.circle")
            } else if provider == "openai" && SpeechCatalog.models.dropFirst().contains(id) {
                HelpLine(
                    tr("Dieses Modell ist abgekündigt. OpenAI plant die Abschaltung zum 26. Februar 2027."),
                    icon: "exclamationmark.triangle")
            }
        }
        .sheet(isPresented: $custom) {
            VStack(alignment: .leading, spacing: 15) {
                Text(customText ? tr("Eigenes Textmodell") : tr("Eigenes Sprachmodell")).font(.title2.bold())
                TextField(tr("OpenAI-Modell-ID"), text: $candidate).textFieldStyle(.roundedBorder)
                if !validation.isEmpty { Text(validation).foregroundStyle(.red) }
                HStack {
                    Spacer()
                    Button(tr("Abbrechen"), role: .cancel) { custom = false }.keyboardShortcut(.cancelAction)
                    Button(tr("Übernehmen")) {
                        let value = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
                        do {
                            try SpeechCatalog.validate(value, text: customText)
                            select(value, text: customText)
                            custom = false
                        } catch { validation = error.spokelloMessage }
                    }.keyboardShortcut(.defaultAction).disabled(disabled || model.isLocked)
                }
            }.padding(24).frame(width: 430)
                .protectedWhileLocked(model.isLocked)
                .onDisappear {
                    candidate = ""
                    validation = ""
                }
                .onChange(of: model.isLocked) { _, locked in if locked { custom = false } }
        }
    }
}

struct ProviderCatalog: View {
    @EnvironmentObject private var model: AppModel
    @Binding var editing: Bool
    @UIState private var browseLocal: Bool?
    @UIState private var selection: String?
    private var local: Bool { browseLocal ?? model.prefs.isLocal }
    private var current: String { selection ?? (model.prefs.isLocal ? "openai" : model.prefs.provider) }
    @UIState private var editingTextKey = false
    private var locked: Bool { editing || editingTextKey || model.keyBusy || model.busy || model.transformBusy }

    var body: some View {
        ChoiceStrip(
            title: tr("Spracherkennung"), selection: Binding(get: { local }, set: { browseLocal = $0 }),
            choices: [(false, "API"), (true, tr("Lokal · Open Source"))], icon: { $0 ? "internaldrive" : "cloud" }
        )
        .disabled(locked || (model.setup && model.local.downloading != nil))
        if local {
            LocalModelsPanel(setup: model.setup)
        } else {
            if model.setup {
                SettingMenu(tr("Anbieter"), SpeechCatalog.name(current), width: 248) {
                    ForEach(SpeechCatalog.providers, id: \.self) { service in
                        Button(SpeechCatalog.name(service)) { selection = service }
                    }
                }.disabled(locked)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                    ForEach(SpeechCatalog.providers, id: \.self) { service in
                        serviceButton(service)
                    }
                }.disabled(locked)
            }
            ProviderConfiguration(provider: current, editing: $editing).id(current)
                .disabled(editingTextKey)
            if !model.setup, let id = SpeechCatalog.credentials["anthropic"] {
                PanelGroup {
                    PreferenceRow("Anthropic", tr("Nur Text · Korrektur, Notizen und Meetings"), icon: "text.bubble")
                    {
                        Text(SpeechCatalog.title(id)).font(.callout).foregroundStyle(Color.supportingText)
                    }
                    FineLine()
                    AccessPanel(id: id, editing: $editingTextKey).id(model.keyFieldID)
                }.disabled(editing)
            }
        }
    }

    private func serviceButton(_ service: String) -> some View {
        let linked = model.connected(service)
        let chosen = current == service
        let state = linked ? tr("Verbunden") : tr("Nicht verbunden")
        let name = SpeechCatalog.name(service)
        return Button {
            selection = service
            model.keyResult = ""
        } label: {
            HStack(spacing: 11) {
                ProviderLogo(id: service).foregroundStyle(chosen ? Color.whisper : .primary)
                VStack(alignment: .leading, spacing: 4) {
                    Text(name).font(.system(size: 13, weight: .semibold))
                    HStack(spacing: 5) {
                        Circle().fill(linked ? .green : Color.secondary.opacity(0.55)).frame(width: 6, height: 6)
                        Text(state).foregroundStyle(Color.supportingText).font(.system(size: 11.5))
                    }
                }.lineLimit(1)
                Spacer(minLength: 0)
            }.padding(.horizontal, 13).frame(maxWidth: .infinity, minHeight: 68)
                .background(
                    chosen ? Color.selectedRow : .clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
                .panelSurface().contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityLabel(name).accessibilityValue(state).accessibilityAddTraits(chosen ? .isSelected : [])
            .help(
                linked
                    ? tr("Schlüssel hinterlegt. Die Verbindung lässt sich mit „Prüfen“ testen.")
                    : tr("API-Schlüssel für {0} einrichten", name))
    }
}

struct AccountPage: View {
    @EnvironmentObject private var model: AppModel
    @UIState private var editing = false
    var body: some View {
        PageColumn { ProviderCatalog(editing: $editing) }
            .onAppear { model.refreshKeyStatus(catalog: true) }
    }
}
