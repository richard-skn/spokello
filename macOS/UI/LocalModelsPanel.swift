import SwiftUI

struct SpeechSourcePicker: View {
    @EnvironmentObject private var model: AppModel
    let editing: Bool

    var body: some View {
        Picker(
            "Spracherkennung",
            selection: Binding(
                get: { model.prefs.isLocal },
                set: { value in
                    guard !locked else { return }
                    model.prefs.setLocal(value)
                })
        ) {
            Label("API", systemImage: "cloud").tag(false)
            Label("Lokal · Open Source", systemImage: "internaldrive").tag(true)
        }
        .labelsHidden().pickerStyle(.segmented).fixedSize(horizontal: true, vertical: false)
        .disabled(locked)
    }

    private var locked: Bool {
        editing || model.busy || model.keyBusy || model.transformBusy || model.local.operation != nil
    }
}

struct LocalModelsPanel: View {
    @EnvironmentObject private var model: AppModel
    @UIState private var removing: LocalModel?
    var setup = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if setup {
                if let selected = model.local.rows.first(where: { $0.id == model.prefs.batchModel }) {
                    PanelGroup {
                        PreferenceRow("Modell auswählen", icon: "internaldrive") {
                            Picker(
                                "Modell auswählen",
                                selection: Binding(
                                    get: { model.prefs.batchModel }, set: { model.prefs.selectModel($0) })
                            ) {
                                ForEach(model.local.rows) { item in Text(item.name).tag(item.id) }
                            }.labelsHidden().frame(width: 190).disabled(locked)
                        }
                        FineLine()
                        entry(selected)
                    }
                }
            } else {
                PanelGroup {
                    ForEach(model.local.rows) { item in
                        if item.id != model.local.rows.first?.id { FineLine() }
                        entry(item)
                    }
                }
            }
            if !model.local.error.isEmpty {
                HelpLine(model.local.error, icon: "exclamationmark.triangle")
            } else if !model.local.runtime && !model.local.rows.isEmpty {
                HelpLine(
                    "Der lokale Sprachdienst fehlt. Installiere die vollständige Mac-App.",
                    icon: "exclamationmark.triangle")
            }
            HelpLine(
                "Die Modelle stammen von Hugging Face. Nach dem Download prüft Whisperless die Datei. Diktat und Text bleiben bei lokaler Erkennung auf diesem Mac.",
                icon: "lock")
            if !setup {
                HStack(spacing: 18) {
                    Link("Modellquelle ↗", destination: URL(string: "https://huggingface.co/ggerganov/whisper.cpp")!)
                    Link(
                        "Whisper-Lizenz ↗",
                        destination: URL(string: "https://github.com/openai/whisper/blob/main/LICENSE")!)
                }.font(.callout).tint(Color.whisper)
            }
        }.onAppear { model.loadLocalModels() }
            .alert(
                "Lokales Modell entfernen?",
                isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                presenting: removing
            ) { item in
                Button("Abbrechen", role: .cancel) {}
                Button("Entfernen", role: .destructive) { model.changeLocalModel(item, remove: true) }
            } message: { item in
                Text(
                    "Nur \(item.name) wird entfernt. Deine Notizen bleiben erhalten. Die App wechselt nicht automatisch zu einem API-Anbieter."
                )
            }
    }

    private var locked: Bool { model.busy || model.keyBusy || model.transformBusy || model.local.operation != nil }

    private func entry(_ item: LocalModel) -> some View {
        let active = model.prefs.batchModel == item.id
        let verified = active && model.speechReady
        let downloading = model.local.downloading == item.id
        return HStack(spacing: 13) {
            Image(systemName: verified ? "checkmark.circle.fill" : (item.installed ? "internaldrive" : "waveform"))
                .font(.system(size: 17, weight: .medium)).foregroundStyle(active ? Color.whisper : Color.secondary)
                .frame(width: 22).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(item.name).font(.system(size: 13, weight: .semibold))
                    Text(item.size).font(.caption.monospacedDigit()).foregroundStyle(Color.supportingText)
                }
                if downloading {
                    ProgressView(value: model.local.progress).progressViewStyle(.linear).tint(Color.whisper)
                    Text(model.local.progress, format: .percent.precision(.fractionLength(0))).font(.caption)
                } else if item.installed && item.sizeOK && model.local.awaitingActivation == item.id {
                    Text("Geladen. Zum Wechseln „Verwenden“ wählen.")
                        .font(.system(size: 12)).foregroundStyle(Color.supportingText).fixedSize(
                            horizontal: false, vertical: true)
                } else {
                    Text(item.installed && !item.sizeOK ? "Datei unvollständig. Bitte erneut laden." : item.detail)
                        .font(.system(size: 12)).foregroundStyle(Color.supportingText).fixedSize(
                            horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 2)
            if downloading {
                Button("Abbrechen") { model.stopDownload() }.disabled(model.local.shouldStop)
            } else if item.installed {
                if verified {
                    Text("Aktiv").font(.callout.weight(.medium)).foregroundStyle(Color.whisper)
                } else if model.local.checking == item.id {
                    ProgressView().controlSize(.small).accessibilityLabel("Datei prüfen")
                } else {
                    Button(active ? "Prüfen" : "Verwenden") {
                        if active { model.checkLocalModel(item.id) } else { model.prefs.selectModel(item.id) }
                    }.disabled(locked || !item.sizeOK).accessibilityLabel(item.name + " verwenden")
                }
                if !setup || !verified {
                    Button {
                        removing = item
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless).disabled(locked)
                    .accessibilityLabel(item.name + " entfernen").help("Modell entfernen")
                }
            } else {
                Button("Laden & nutzen") { model.changeLocalModel(item, remove: false) }
                    .disabled(locked || !model.local.runtime)
                    .accessibilityLabel(item.name + " laden und verwenden, " + item.size)
            }
        }.padding(.horizontal, 16).padding(.vertical, 14)
    }
}
