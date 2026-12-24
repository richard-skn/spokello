import SwiftUI

struct LocalModelsPanel: View {
    @EnvironmentObject private var model: AppModel
    @UIState private var removing: LocalModel?
    @UIState private var setupChoice = "local/small"
    @UIState private var query = ""
    @UIState private var expanded = false
    @UIState private var hubExpanded = true
    @UIState private var lookup: UUID?
    @UIState private var hubResults: [LocalItem]?
    @UIState private var failure = ""
    var setup = false

    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var rows: [LocalModel] {
        model.local.rows.filter {
            if !term.isEmpty { return $0.matches(term) || $0.id == model.local.downloading }
            return expanded || $0.featured || $0.installed || $0.id == model.local.downloading
        }
    }
    private var locked: Bool { model.busy || model.keyBusy || model.transformBusy || model.local.operation != nil }
    private var capacity: LocalCapacity { model.local.capacity }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if setup {
                if let item = model.local.rows.first(where: { $0.id == setupChoice }) {
                    SettingMenu(tr("Modell auswählen"), item.name, width: 248) {
                        ForEach(model.local.rows) { row in
                            Button(row.name) { setupChoice = row.id }
                        }
                    }.disabled(locked)
                    card(item)
                }
            } else {
                HStack(spacing: 8) {
                    SearchBox(hint: tr("Modell auf Hugging Face suchen"), text: $query)
                        .onSubmit(search)
                    Button(action: search) {
                        HStack(spacing: 6) {
                            if lookup != nil {
                                ProgressView().controlSize(.small)
                            } else {
                                ProviderLogo(id: "huggingface", size: 17)
                            }
                            Text(tr("Suchen"))
                        }
                    }.buttonStyle(SecondaryButton()).disabled(term.count < 2 || lookup != nil)
                        .help(
                            model.isolated
                                ? tr("Die Vorschau sucht nur im lokalen Katalog und lädt keine Dateien.")
                                : tr("Nur beim Suchen wird der Modellname an Hugging Face übermittelt."))
                }
                HStack(spacing: 6) {
                    Text(tr("{0} GB RAM · {1} Kerne", capacity.memory / 1024, capacity.cores))
                    if let bytes = capacity.disk {
                        Text(
                            tr(
                                "· {0} frei",
                                Int64(bytes).formatted(.byteCount(style: .file).locale(AppLanguage.locale))))
                    }
                    Spacer(minLength: 0)
                    if term.isEmpty {
                        Button(expanded ? tr("Empfehlungen") : tr("Alle {0} Modelle", model.local.rows.count)) {
                            expanded.toggle()
                        }
                        .buttonStyle(.plain).foregroundStyle(Color.whisper)
                    }
                    HelpButton(title: tr("Geräteeignung")) {
                        Text(
                            tr(
                                "Die Einschätzung nutzt Arbeitsspeicher, Kernzahl und freien Platz. Die tatsächliche Geschwindigkeit hängt auch von der Auslastung und der Aufnahme ab."
                            )
                        )
                        Text(
                            tr(
                                "Spokello unterstützt die geprüften mehrsprachigen GGML-Dateien von whisper.cpp. Andere Formate lassen sich auf Hugging Face ansehen."
                            )
                        )
                        Link(
                            tr("Modelldateien und Lizenz"),
                            destination: URL(string: "https://huggingface.co/ggerganov/whisper.cpp")!)
                    }
                }.font(.system(size: 12)).foregroundStyle(Color.supportingText)
                if !failure.isEmpty { HelpLine(failure, icon: "exclamationmark.circle") }
                if rows.isEmpty && model.local.error.isEmpty {
                    Text(tr("Kein passendes Whisper-Modell im Katalog.")).foregroundStyle(Color.supportingText)
                }
                if let hubResults, !hubResults.isEmpty { hubCards(hubResults) }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 242, maximum: 450), spacing: 12)], spacing: 12) {
                    ForEach(rows) { item in card(item) }
                }
            }
            if !model.local.error.isEmpty {
                HelpLine(model.local.error, icon: "exclamationmark.triangle")
            } else if !model.local.runtime && !model.local.rows.isEmpty {
                HelpLine(
                    tr("Die lokale Erkennung fehlt. Installiere die vollständige Mac-App."),
                    icon: "exclamationmark.triangle")
            }
        }
        .onAppear {
            model.loadLocalModels()
            model.local.capacity = .current()
            if model.prefs.isLocal { setupChoice = model.prefs.batchModel }
        }
        .onChange(of: query) { _, _ in
            lookup = nil
            hubResults = nil
            failure = ""
        }
        .onDisappear {
            lookup = nil
            query = ""
            hubResults = nil
        }
        .onChange(of: model.isLocked) { _, locked in
            if locked {
                query = ""
                lookup = nil
                hubResults = nil
            }
        }
        .alert(
            tr("Lokales Modell entfernen?"),
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            presenting: removing
        ) { item in
            Button(tr("Abbrechen"), role: .cancel) {}
            Button(tr("Entfernen"), role: .destructive) { model.changeLocalModel(item, remove: true) }
        } message: { item in
            Text(tr("Nur {0} wird entfernt. Deine Notizen bleiben erhalten.", item.name))
        }
    }

    private func card(_ item: LocalModel) -> some View {
        let downloading = model.local.downloading == item.id
        let uses = model.prefs.assignedUses(item.id)
        let ready = model.local.ready(item.id)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: ready ? "checkmark.circle.fill" : "waveform")
                    .foregroundStyle(downloading ? Color.supportingText : Color.whisper)
                    .accessibilityHidden(true)
                Text(item.displayName).font(.system(size: 14, weight: .semibold))
                Spacer(minLength: 1)
                Text(item.size).font(.caption.monospacedDigit()).foregroundStyle(Color.supportingText)
            }
            if downloading {
                ProgressView(value: model.local.progress).progressViewStyle(.linear).tint(Color.supportingText)
            } else {
                Text(ready && !uses.isEmpty ? uses.map(\.title).joined(separator: " · ") : capacity.advice(item))
                    .font(.system(size: 12)).foregroundStyle(Color.supportingText).lineLimit(2)
            }
            HStack(spacing: 9) {
                if downloading {
                    Text(model.local.downloadStatus).font(.caption.monospacedDigit()).lineLimit(1)
                    Spacer()
                    Button(tr("Abbrechen")) { model.stopDownload() }.disabled(model.local.shouldStop)
                } else if item.installed {
                    if !ready || uses.isEmpty {
                        Button {
                            removing = item
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless).disabled(locked || model.local.checking.contains(item.id))
                        .accessibilityLabel(tr("{0} entfernen", item.name)).help(tr("Modell entfernen"))
                    }
                    Spacer()
                    if model.local.checking.contains(item.id) {
                        ProgressView().controlSize(.small).accessibilityLabel(tr("Datei prüfen"))
                    } else if ready {
                        if setup {
                            Button(uses.contains(.dictation) ? tr("Aktiv") : tr("Verwenden")) {
                                model.prefs.assignSpeech(item.id, to: .dictation)
                            }
                            .disabled(locked || uses.contains(.dictation))
                        } else {
                            AssignModelMenu(id: item.id).disabled(locked)
                        }
                    } else {
                        Button(tr("Prüfen")) { model.checkLocalModel(item.id) }.disabled(locked || !item.sizeOK)
                    }
                } else {
                    Text("Whisper").font(.caption).foregroundStyle(Color.supportingText)
                    Spacer()
                    Button(setup ? tr("Laden & nutzen") : tr("Laden")) {
                        model.changeLocalModel(item, remove: false)
                    }.disabled(locked || !model.local.runtime || !capacity.fits(item))
                        .accessibilityLabel(tr("{0} laden, {1}", item.name, item.size))
                }
            }.frame(height: 25)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16).padding(.vertical, 13)
        .panelSurface()
        .help(tr("{0} · geschätzter RAM-Bedarf bis etwa {1} MB für das Modell", item.file, item.estimatedMemoryMB))
    }

    private func hubCards(_ results: [LocalItem]) -> some View {
        DisclosureGroup(
            model.isolated ? tr("Hugging Face · Vorschau") : tr("Hugging Face · {0} Treffer", results.count),
            isExpanded: $hubExpanded
        ) {
            VStack(spacing: 10) {
                ForEach(results) { row in
                    if let url = URL(string: "https://huggingface.co/" + row.id) {
                        HStack {
                            Link(destination: url) { Label(row.id, systemImage: "arrow.up.right").lineLimit(1) }
                            Spacer()
                            if let item = model.local.rows.first(where: {
                                "openai/whisper-" + $0.family == row.id && $0.featured
                            }) {
                                if model.local.downloading == item.id {
                                    Text(model.local.downloadStatus).monospacedDigit().foregroundStyle(
                                        Color.supportingText)
                                } else if item.installed {
                                    Text(tr("Installiert"))
                                } else {
                                    Button(tr("GGML laden · ") + item.size) {
                                        model.changeLocalModel(item, remove: false)
                                    }
                                    .disabled(locked || !model.local.runtime || !capacity.fits(item))
                                    .help(tr("Die geprüfte Whisper.cpp-Version von {0} laden.", item.name))
                                }
                            } else {
                                Text(tr("Anderes Format")).foregroundStyle(Color.supportingText)
                            }
                        }
                    }
                }
            }.padding(.top, 8).font(.callout)
        }.padding(14).panelSurface()
    }

    private func search() {
        guard term.count >= 2, !model.isLocked, lookup == nil else { return }
        #if SPOKELLO_DEV
            if model.isolated {
                let matches = model.local.rows.filter { $0.featured && $0.matches(term) }
                hubResults = matches.map { LocalItem(["id": "openai/whisper-" + $0.family]) }
                hubExpanded = true
                failure = matches.isEmpty ? tr("Keine weiteren Treffer auf Hugging Face.") : ""
                return
            }
        #endif
        guard !model.isolated else { return }
        let request = UUID()
        lookup = request
        let name = term
        failure = ""
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try Core.list("searchHub", ["query": name]) }
            DispatchQueue.main.async {
                guard lookup == request, !model.isLocked, !model.closing else { return }
                lookup = nil
                switch result {
                case .success(let matches):
                    hubResults = matches
                    hubExpanded = true
                    if matches.isEmpty { failure = tr("Keine weiteren Treffer auf Hugging Face.") }
                case .failure(let error): failure = error.spokelloMessage
                }
            }
        }
    }
}
