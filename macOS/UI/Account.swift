import SwiftUI

struct AccessPanel: View {
    @EnvironmentObject private var model: AppModel
    var editingCredential: Binding<Bool>? = nil
    @UIState private var key = ""
    @UIState private var replacing = false
    @UIState private var confirmRemoval = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            PanelGroup {
                HStack(spacing: 12) {
                    MiniIcon(name: model.keyPresent ? "lock.fill" : "key")
                    VStack(alignment: .leading, spacing: 3) {
                        Text(
                            model.keyPresent
                                ? "Schlüssel im Schlüsselbund" : "API-Schlüssel für \(model.prefs.providerName)"
                        ).font(
                            .system(size: 14, weight: .semibold))
                        Text(
                            model.setup
                                ? "Ablage im macOS-Schlüsselbund nach erfolgreicher Prüfung."
                                : "Nur auf diesem Mac. Kein Whisperless-Konto nötig."
                        )
                        .foregroundStyle(.secondary).font(.system(size: 12)).fixedSize(
                            horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                    if model.keyPresent && !replacing {
                        Button("Ersetzen") {
                            replacing = true
                            focused = true
                        }.disabled(model.keyBusy)
                        Button("Entfernen", role: .destructive) { confirmRemoval = true }.disabled(model.keyBusy)
                    } else if model.setup && model.prefs.supportsLive {
                        ProviderHelp()
                    }
                }.padding(16)
                FineLine()
                if !model.keyPresent || replacing {
                    HStack(spacing: 10) {
                        SecureField("API-Schlüssel einfügen", text: $key)
                            .textFieldStyle(.plain).focused($focused).onSubmit(submit)
                            .padding(.horizontal, 10).frame(height: 35).background(
                                Color.quiet, in: RoundedRectangle(cornerRadius: 8)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8).stroke(
                                    focused ? Color.whisper : .clear, lineWidth: 1.5))
                        if replacing || !key.isEmpty {
                            Button("Abbrechen") {
                                key = ""
                                replacing = false
                            }
                        }
                        Button(model.prefs.provider == "elevenlabs" ? "Sichern" : "Prüfen & sichern", action: submit)
                            .buttonStyle(PrimaryButton()).disabled(
                                key.isEmpty || model.keyBusy)
                    }.padding(15).disabled(model.keyBusy)
                } else {
                    HStack {
                        Text(
                            SpeechCatalog.verifiesModel(model.prefs.provider)
                                ? "Modellzugriff prüfen" : "Zugang prüfen"
                        ).foregroundStyle(.secondary)
                        Spacer()
                        Button(model.prefs.supportsLive ? "Sprache" : model.prefs.providerName) { model.checkKey() }
                        if model.canEditText { Button("Text · OpenAI") { model.checkKey(textModel: true) } }
                    }.padding(15).disabled(model.keyBusy)
                }
                if model.keyBusy || !model.keyResult.isEmpty {
                    FineLine()
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        if model.keyBusy {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: model.keyProblem ? "exclamationmark.circle" : "checkmark.circle.fill")
                                .foregroundStyle(model.keyProblem ? .orange : .green)
                                .accessibilityHidden(true)
                        }
                        Text(model.keyBusy ? "Zugang wird geprüft …" : model.keyResult)
                            .fixedSize(horizontal: false, vertical: true).font(.system(size: 12.5))
                        Spacer()
                    }.padding(14)
                }
            }
            if !model.setup {
                HelpLine(
                    SpeechCatalog.verifiesModel(model.prefs.provider)
                        ? "Die Prüfung fragt das Modell ohne Audio ab. Für ein echtes Diktat nutze den Test unter „Audio & Sprache“."
                        : "Teste das gewählte Sprachmodell unter „Audio & Sprache“. Dabei können Kosten entstehen.",
                    icon: "lock.shield")
            }
        }
        .disabled(model.busy || model.transformBusy)
        .onChange(of: model.keyBusy) { _, busy in if !busy && !model.keyProblem { replacing = false } }
        .onChange(of: replacing || !key.isEmpty) { _, editing in
            // Only a boolean can leave the secure form, never the field contents.
            editingCredential?.wrappedValue = editing
        }
        .onDisappear {
            key = ""
            editingCredential?.wrappedValue = false
        }
        .alert("Schlüssel von diesem Mac entfernen?", isPresented: $confirmRemoval) {
            Button("Abbrechen", role: .cancel) {}
            Button("Entfernen", role: .destructive) { model.removeKey() }
        } message: {
            Text(
                "Der Schlüssel bleibt bei \(model.prefs.providerName) gültig. Die Schlüssel anderer Anbieter bleiben auf diesem Mac."
            )
        }
    }

    private func submit() {
        guard !model.keyBusy, !key.isEmpty else { return }
        model.checkKey(key)
        key = ""
        focused = false
    }
}

struct ProviderSelection: View {
    @EnvironmentObject private var model: AppModel
    var editing = false

    var body: some View {
        PreferenceRow("Spracherkennung", "Ein eigener Schlüssel je Anbieter", icon: "waveform") {
            Picker(
                "Spracherkennung",
                selection: Binding(
                    get: { model.prefs.provider },
                    set: { provider in
                        guard !editing, !model.busy, !model.keyBusy, !model.transformBusy else { return }
                        model.prefs.selectProvider(provider)
                    })
            ) {
                ForEach(SpeechCatalog.providers, id: \.self) { provider in
                    Text(SpeechCatalog.name(provider)).tag(provider)
                }
            }.labelsHidden().frame(width: 236, alignment: .trailing)
                .disabled(editing || model.busy || model.keyBusy || model.transformBusy)
        }
    }
}

struct ProviderNotice: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        switch model.prefs.provider {
        case "deepgram":
            HelpLine(
                "Whisperless schließt Modelltraining bei Deepgram per Anfrage aus. Das kann je nach Tarif mehr kosten.",
                icon: "info.circle")
        case "elevenlabs":
            HelpLine(
                "Die Prüfung ruft nur die Modellliste ab. Erst ein kostenpflichtiges Diktat zeigt, ob dein Schlüssel für Scribe funktioniert. ElevenLabs kann Audio und Text speichern.",
                icon: "info.circle")
        default: EmptyView()
        }
    }
}

struct ModelSelection: View {
    @EnvironmentObject private var model: AppModel
    @UIState private var showCustom = false
    @UIState private var candidate = ""
    @UIState private var validation = ""
    @UIState private var textMode = true
    var showProvider = true
    var editing = false
    var speech: [String] {
        SpeechCatalog.models.filter { SpeechCatalog.provider($0) == model.prefs.provider }
    }

    private func change(_ id: String, text: Bool) {
        if text { model.prefs.textModel = id } else { model.prefs.selectModel(id) }
        model.keyResult = ""
    }

    func menu(_ models: [String], active: String, text: Bool) -> some View {
        Menu {
            if !text && model.prefs.supportsLive {
                Button {
                    change(SpeechCatalog.liveModel, text: false)
                } label: {
                    if model.prefs.liveEnabled {
                        Label("Live · \(SpeechCatalog.liveModel)", systemImage: "checkmark")
                    } else {
                        Text("Live · \(SpeechCatalog.liveModel)")
                    }
                }
                Divider()
                Text("Nach dem Diktat")
            }
            ForEach(models, id: \.self) { identifier in
                Button {
                    change(identifier, text: text)
                } label: {
                    if identifier == active {
                        Label(SpeechCatalog.title(identifier), systemImage: "checkmark")
                    } else {
                        Text(SpeechCatalog.title(identifier))
                    }
                }
            }
            if text || model.prefs.supportsLive {
                Divider()
                Button("Eigene OpenAI-Modell-ID …") {
                    candidate = ""
                    validation = ""
                    textMode = text
                    showCustom = true
                }
            }
        } label: {
            Text(SpeechCatalog.title(active)).lineLimit(1).truncationMode(.middle)
        }.frame(width: 236, alignment: .trailing)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PanelGroup {
                if showProvider {
                    ProviderSelection(editing: editing)
                    FineLine()
                }
                if model.prefs.supportsLive {
                    ProcessingChoice(showTempo: false)
                    FineLine()
                }
                PreferenceRow(
                    "Sprachmodell",
                    model.prefs.liveEnabled
                        ? "Meetings und Verlauf nutzen \(SpeechCatalog.title(model.prefs.batchModel))."
                        : "Für Diktate und Meeting-Aufnahmen",
                    icon: "mic"
                ) {
                    menu(speech, active: model.prefs.model, text: false)
                }
                FineLine()
                if model.prefs.supportsLive {
                    PreferenceRow(
                        "Textkorrektur",
                        model.prefs.correctWithOpenAI
                            ? "Eine zweite Anfrage kann das Einfügen verzögern."
                            : "Absätze und Listen entstehen lokal. Die zweite Anfrage entfällt.",
                        icon: "text.badge.checkmark"
                    ) {
                        ChoiceStrip(
                            title: "Textkorrektur", selection: $model.prefs.correctWithOpenAI,
                            choices: [(false, "Schnell"), (true, "Mit OpenAI")], compact: true
                        ).frame(width: 248)
                    }
                }
                if !model.prefs.supportsLive {
                    PreferenceRow(
                        "Text mit OpenAI korrigieren",
                        model.prefs.allowOpenAIText
                            ? (model.extraKeyPresent
                                ? "OpenAI erhält Text und aktivierte Hinweise, kein Audio."
                                : "Schlüsselbund wird geprüft. Ohne OpenAI-Schlüssel bleibt die Gliederung lokal.")
                            : "Absätze und Listen entstehen lokal. An OpenAI geht kein Text.",
                        icon: "text.badge.checkmark"
                    ) {
                        Toggle("Text mit OpenAI korrigieren", isOn: $model.prefs.allowOpenAIText)
                            .labelsHidden().toggleStyle(.switch).controlSize(.small)
                    }
                }
                if model.prefs.allowOpenAIText {
                    FineLine()
                    PreferenceRow(
                        "Textmodell",
                        model.prefs.correctWithOpenAI
                            ? "Für Korrekturen und Notizen" : "Nur für manuelle Notizaktionen", icon: "text.alignleft"
                    ) {
                        menu(SpeechCatalog.textModels, active: model.prefs.textModel, text: true)
                    }
                }
            }
            if showProvider { ProviderNotice() }
            if model.prefs.supportsLive && !model.prefs.liveEnabled
                && speech.dropFirst().contains(model.prefs.batchModel)
            {
                HelpLine(
                    "Dieses Modell ist abgekündigt. OpenAI plant die Abschaltung zum 26. Februar 2027.",
                    icon: "exclamationmark.triangle")
            }
        }.disabled(model.busy || model.keyBusy || model.transformBusy)
            .sheet(isPresented: $showCustom) {
                VStack(alignment: .leading, spacing: 15) {
                    Text(textMode ? "Eigenes Textmodell" : "Eigenes Sprachmodell").font(.title2.bold())
                    Text(
                        "Gib ausschließlich die Modell-ID ein. Sie muss bei OpenAI für diesen Vorgang verfügbar sein."
                    )
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    TextField("Modell-ID", text: $candidate).textFieldStyle(.roundedBorder)
                    if !validation.isEmpty { Text(validation).foregroundStyle(.red) }
                    HStack {
                        Spacer()
                        Button("Abbrechen", role: .cancel) { showCustom = false }.keyboardShortcut(.cancelAction)
                        Button("Übernehmen") {
                            let id = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
                            do {
                                try SpeechCatalog.validate(id, text: textMode)
                            } catch {
                                validation = error.localizedDescription
                                return
                            }
                            change(id, text: textMode)
                            candidate = ""
                            showCustom = false
                        }.keyboardShortcut(.defaultAction)
                    }
                }.padding(24).frame(width: 430)
                    .protectedWhileLocked(model.isLocked)
                    .interactiveDismissDisabled(model.isLocked)
                    .onDisappear {
                        candidate = ""
                        validation = ""
                    }
                    .onChange(of: model.isLocked) { _, locked in
                        if locked {
                            candidate = ""
                            validation = ""
                            showCustom = false
                        }
                    }
            }
    }
}

struct AccountPage: View {
    @EnvironmentObject private var model: AppModel
    @UIState private var editing = false
    var body: some View {
        PageColumn {
            HStack {
                PageTitle(
                    "Anbieter",
                    model.prefs.isLocal
                        ? "Diktiere auf diesem Mac ohne API-Schlüssel."
                        : "Wähle einen Dienst für dein Diktat. Die Kosten laufen über dein eigenes Konto.")
                ProviderHelp()
            }
            SpeechSourcePicker(editing: editing)
            if model.prefs.isLocal {
                LocalModelsPanel()
            } else {
                ModelSelection(editing: editing)
                AccessPanel(editingCredential: $editing).id(model.keyFieldID)
            }
        }
    }
}

private struct ProviderHelp: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        HelpButton(title: "Spracherkennung") {
            if model.prefs.isLocal {
                Text(
                    "Lade ein Modell einmal herunter. Whisperless prüft die Datei vor der ersten Verwendung. Für den Einstieg eignet sich Whisper Small."
                )
                Link(
                    "Modelle auf Hugging Face",
                    destination: URL(string: "https://huggingface.co/ggerganov/whisper.cpp")!)
                Link(
                    "Lizenz von Whisper",
                    destination: URL(string: "https://github.com/openai/whisper/blob/main/LICENSE")!)
            } else {
                Text(
                    "Unter „Audio & Sprache“ kannst du das gewählte Modell mit einem Beispielsatz testen und die Wartezeit nach dem Loslassen sehen."
                )
                if model.prefs.supportsLive {
                    Text(
                        "Live überträgt Ton sofort. Ein Abbruch stoppt nur weitere Übertragungen. Live und Datei können unterschiedlich viel kosten."
                    )
                    Text(
                        "„Schnell“ spart bei allen Diktierkürzeln den zweiten Modellaufruf. Die lokale Gliederung bleibt verfügbar. Gesprächskontext wird nicht gelesen."
                    )
                    Link(
                        "API-Schlüssel bei OpenAI", destination: URL(string: "https://platform.openai.com/api-keys")!)
                    Link("Nutzung bei OpenAI", destination: URL(string: "https://platform.openai.com/usage")!)
                } else {
                    Text(
                        "Die Erkennung startet nach dem Loslassen. Wenn du die zusätzliche Korrektur aktivierst, erhält OpenAI das Transkript."
                    )
                }
            }
        }
    }
}
