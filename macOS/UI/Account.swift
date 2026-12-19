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
                        Text(model.keyPresent ? "Schlüssel im Schlüsselbund" : "OpenAI-API-Schlüssel").font(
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
                    } else {
                        Link("Schlüssel verwalten", destination: URL(string: "https://platform.openai.com/api-keys")!)
                            .font(.system(size: 12, weight: .medium))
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
                        if replacing || (model.setup && !key.isEmpty) {
                            Button("Abbrechen") {
                                key = ""
                                replacing = false
                            }
                        }
                        Button("Prüfen & sichern", action: submit).buttonStyle(PrimaryButton()).disabled(
                            key.isEmpty || model.keyBusy)
                    }.padding(15).disabled(model.keyBusy)
                } else {
                    HStack {
                        Text("Modellzugriff prüfen").foregroundStyle(.secondary)
                        Spacer()
                        Button("Sprache") { model.checkKey() }
                        Button("Text") { model.checkKey(textModel: true) }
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
                        Text(model.keyBusy ? "Modellzugriff wird geprüft …" : model.keyResult)
                            .fixedSize(horizontal: false, vertical: true).font(.system(size: 12.5))
                        Spacer()
                    }.padding(14)
                }
            }
            if !model.setup {
                HelpLine(
                    "Die Prüfung fragt bei OpenAI die Modell-ID ab. Dafür braucht der Schlüssel Leserechte für Modelle. Den Ton und die Erkennung prüfst du separat mit einem Probediktat.",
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
                "Der Schlüssel bleibt bei OpenAI gültig. Bis du wieder einen Schlüssel hinterlegst, ist die Transkription deaktiviert."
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

struct ModelSelection: View {
    @EnvironmentObject private var model: AppModel
    @UIState private var showCustom = false
    @UIState private var candidate = ""
    @UIState private var validation = ""
    @UIState private var textMode = true
    let speech = ["gpt-transcribe", "gpt-4o-mini-transcribe", "gpt-4o-transcribe", "whisper-1"]
    let language = ["gpt-6-luna", "gpt-6.2-sol", "gpt-6.3-astra"]

    private func change(_ id: String, text: Bool) {
        if text { model.prefs.textModel = id } else { model.prefs.batchModel = id }
        model.keyResult = ""
    }

    func menu(_ models: [String], active: String, text: Bool) -> some View {
        Menu {
            ForEach(models, id: \.self) { identifier in
                Button {
                    change(identifier, text: text)
                } label: {
                    if identifier == active { Label(identifier, systemImage: "checkmark") } else { Text(identifier) }
                }
            }
            Divider()
            Button("Eigene OpenAI-Modell-ID …") {
                candidate = ""
                validation = ""
                textMode = text
                showCustom = true
            }
        } label: {
            Text(active).lineLimit(1).truncationMode(.middle)
        }.frame(width: 215)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PanelGroup {
                PreferenceRow(
                    "Transkription", model.prefs.live ? "Live während der Aufnahme" : "Nach der Aufnahme",
                    icon: "waveform"
                ) {
                    if model.prefs.live {
                        Text("gpt-live-transcribe").font(.system(size: 13, weight: .medium))
                    } else {
                        menu(speech, active: model.prefs.batchModel, text: false)
                    }
                }
                FineLine()
                PreferenceRow("Textbearbeitung", "Für Korrekturen, KI-Prompts und Notizen", icon: "text.alignleft") {
                    menu(language, active: model.prefs.textModel, text: true)
                }
            }
            if !model.prefs.live && speech.dropFirst().contains(model.prefs.batchModel) {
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
                            guard (1...160).contains(id.count), !id.hasPrefix("sk-"), !id.hasPrefix("ghp_"),
                                id.range(of: "^[A-Za-z0-9][A-Za-z0-9._:-]*$", options: .regularExpression) != nil
                            else {
                                validation = "Bitte prüfe die Modell-ID und füge hier keinen Schlüssel ein."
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
            }
    }
}

struct AccountPage: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        PageColumn {
            PageTitle("OpenAI", "Dein eigener Zugang für Spracherkennung und Textbearbeitung.")
            AccessPanel().id(model.keyFieldID)
            ModelSelection()
            ProcessingChoice()
            PanelGroup {
                PreferenceRow(
                    "Kosten und Nutzung", "Die Abrechnung erfolgt direkt über dein OpenAI-Projekt.", icon: "chart.bar"
                ) {
                    Link("Nutzung ansehen ↗", destination: URL(string: "https://platform.openai.com/usage")!)
                }
            }
        }
    }
}
