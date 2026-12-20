import SwiftUI
import UniformTypeIdentifiers

enum DictionaryTransfer: String, Identifiable {
    case load, share, setup

    var id: String { rawValue }
    var title: String {
        switch self {
        case .load: tr("Wortliste importieren")
        case .share: tr("Für MCP exportieren")
        case .setup: tr("MCP einrichten")
        }
    }
}

/// Only reviewed word pairs leave this sheet. A client can suggest a list, but
/// it can never write to a project or read from the live library.
struct WordTransfer: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let action: DictionaryTransfer
    let project: String
    let name: String
    let saved: () -> Void

    @UIState private var source = ""
    @UIState private var rows: [Fields] = []
    @UIState private var selected: Set<Int> = []
    @UIState private var config = ""
    @UIState private var file: URL?
    @UIState private var error: String?

    private var locked: Bool { model.isLocked || model.closing || model.privateMode }
    private var disabled: Bool { locked || model.busy }
    private var scope: Any { project.isEmpty ? NSNull() as Any : project }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(action.title).font(NoteStyle.title).accessibilityAddTraits(.isHeader)
                Spacer()
                if action != .setup {
                    Text(verbatim: name).foregroundStyle(Color.supportingText).lineLimit(1).help(name)
                }
            }
            switch action {
            case .setup: setup
            case .load where rows.isEmpty: input
            case .load, .share: preview
            }
            if let error {
                Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button(tr("Abbrechen")) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                actions
            }
        }
        .padding(22).frame(width: 560, height: 444)
        .protectedWhileLocked(locked)
        .onChange(of: locked) { _, value in if value { dismiss() } }
        .onAppear {
            if action == .setup { configure(nil) }
            if action == .share {
                rows = model.knowledge.filter {
                    ($0.projectID ?? "") == project && $0.value.flag("enabled")
                        && !$0.value.flag("blocked") && $0.value.string("origin") == "manual"
                }.map(\.value)
            }
        }
    }

    @ViewBuilder private var actions: some View {
        switch action {
        case .setup:
            Button(tr("Konfiguration kopieren")) { model.copy(config) }
                .disabled(config.isEmpty || disabled).buttonStyle(PrimaryButton())
        case .load where rows.isEmpty:
            Button(tr("Datei wählen …"), action: chooseFile).disabled(disabled || model.isolated)
            Button(tr("Vorschau")) { review(["source": source]) }
                .buttonStyle(PrimaryButton()).disabled(source.isEmpty || disabled)
        case .load:
            Button(tr("Zurück")) {
                rows = []
                selected = []
                error = nil
            }
            Button(tr("Übernehmen ({0})", String(selected.count)), action: apply)
                .buttonStyle(PrimaryButton()).disabled(disabled || selected.isEmpty)
        case .share:
            Button(tr("Exportieren ({0}) …", String(selected.count)), action: export)
                .buttonStyle(PrimaryButton()).disabled(disabled || selected.isEmpty || model.isolated)
        }
    }

    @ViewBuilder private var input: some View {
        HelpLine(
            tr("Eine Schreibweise je Zeile oder „Spokelo, Spo kello => Spokello“. Du kannst auch JSON von MCP einfügen.")
        )
        TextEditor(text: $source)
            .font(.system(size: 13, design: .monospaced)).scrollContentBackground(.hidden)
            .padding(10).panelSurface().accessibilityLabel(tr("Wortliste"))
        HelpLine(
            tr(
                "TXT, TSV oder JSON · bis 500 Zeilen und 256 KiB. Pro Projekt sind mit den allgemeinen Begriffen bis zu 256 Ersetzungen möglich."
            ))
    }

    @ViewBuilder private var preview: some View {
        HelpLine(
            action == .share
                ? tr("Wähle aktive Begriffe aus. Die Datei enthält nur die Schreibweisen und ihre erkannten Formen.")
                : tr("Nur markierte Zeilen werden aktiv. Prüfe abweichende Projektbegriffe einzeln."))
        if rows.isEmpty {
            Text(tr("Keine aktiven Begriffe in dieser Ansicht.")).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(rows.indices, id: \.self) { index in
                        if index != 0 { Divider() }
                        item(index).padding(.vertical, 9)
                    }
                }.padding(.horizontal, 13)
            }.panelSurface()
        }
    }

    private func item(_ index: Int) -> some View {
        let row = rows[index]
        let state = row.string("status")
        let canSelect = action == .share || state == "new" || state == "override"
        let chosen = Binding(
            get: { selected.contains(index) },
            set: { if $0 { selected.insert(index) } else { selected.remove(index) } })
        return Toggle(isOn: chosen) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: state == "invalid" ? tr("Zeile {0}", String(index + 1)) : description(row))
                    .font(.body.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                if state == "override" {
                    Text(tr("Allgemein gilt „{0}“.", description(row.fields("general"))))
                        .foregroundStyle(Color.supportingText)
                }
            }
            Spacer(minLength: 10)
            if action == .load {
                Text(label(state)).font(.callout).foregroundStyle(Color.supportingText)
            }
        }
        .toggleStyle(.checkbox).disabled(!canSelect || (selected.count >= 500 && !chosen.wrappedValue))
    }

    private func description(_ row: Fields) -> String {
        let alias = row.string("alias")
        return alias.isEmpty ? row.string("term") : alias + " → " + row.string("term")
    }

    private func label(_ state: String) -> String {
        switch state {
        case "new": tr("Neu")
        case "override": tr("Nur im Projekt")
        case "existing": tr("Schon vorhanden")
        case "duplicate": tr("Doppelt")
        case "conflict": tr("Konflikt")
        case "blocked": tr("Gesperrt")
        default: tr("Ungültig")
        }
    }

    @ViewBuilder private var setup: some View {
        HelpLine(tr("MCP kann Wortlisten vorschlagen. Einträge prüfst und bestätigst du hier beim Import."))
        HStack {
            if let file {
                Text(verbatim: file.lastPathComponent).lineLimit(1).truncationMode(.middle)
                Button(tr("Entfernen")) { configure(nil) }
            } else {
                if config.isEmpty && error != nil {
                    Button(tr("Nur Vorschläge")) { configure(nil) }
                } else {
                    Text(tr("Nur Vorschläge")).foregroundStyle(Color.supportingText)
                }
            }
            Spacer()
            Button(tr("Exportierte Liste wählen …"), action: chooseFile).disabled(disabled || model.isolated)
        }
        HelpLine(
            tr(
                "Mit einer Liste kann der Client die Datei durchsuchen und Treffer an seinen Anbieter senden. Kein Zugriff auf Verlauf oder Notizen."
            ))
        Text(verbatim: "Codex · config.toml").font(.subheadline.weight(.semibold))
        ScrollView {
            Text(verbatim: config).font(.system(size: 12, design: .monospaced))
                .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(12)
        }.panelSurface()
    }

    private func chooseFile() {
        guard !disabled, !model.isolated, model.exportPanel == nil, let window = NSApp.keyWindow else { return }
        let picker = NSOpenPanel()
        picker.allowedContentTypes = action == .setup ? [.json] : [.json, .plainText, .tabSeparatedText]
        picker.resolvesAliases = false
        picker.allowsMultipleSelection = false
        picker.canChooseDirectories = false
        model.exportPanel = picker
        picker.beginSheetModal(for: window) { reply in
            model.exportPanel = nil
            guard !disabled, reply == .OK, let url = picker.url, url.isFileURL else { return }
            if action == .setup {
                configure(url)
            } else {
                review(["path": url.path])
            }
        }
    }

    private func review(_ input: Fields) {
        guard !disabled else { return }
        do {
            var request = input
            request["projectId"] = scope
            let op = input["source"] == nil ? "dictionaryFile" : "dictionaryPreview"
            let values = try Core.list(op, request).map(\.value)
            rows = values
            selected = Set(values.indices.filter { values[$0].string("status") == "new" })
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func apply() {
        guard !disabled, !selected.isEmpty else { return }
        do {
            let chosen = selected.sorted().map { rows[$0] }
            try Core.call("dictionaryApply", ["rows": chosen, "projectId": scope])
            saved()
            dismiss()
        } catch { self.error = error.localizedDescription }
    }

    private func configure(_ url: URL?) {
        guard !locked else { return }
        do {
            config = try Core.call("dictionaryConfig", url.map { ["path": $0.path] } ?? [:]) as? String ?? ""
            file = url
            error = nil
        } catch {
            config = ""
            file = nil
            self.error = error.localizedDescription
        }
    }

    private func export() {
        guard !disabled, !model.isolated, !selected.isEmpty, model.exportPanel == nil, let window = NSApp.keyWindow
        else { return }
        let chosen = selected.sorted().map { rows[$0] }
        let picker = NSSavePanel()
        picker.nameFieldStringValue = "Spokello.json"
        picker.allowedContentTypes = [.json]
        model.exportPanel = picker
        picker.beginSheetModal(for: window) { reply in
            model.exportPanel = nil
            guard !disabled, reply == .OK, let url = picker.url else { return }
            do {
                let payload = try Core.object(
                    "dictionaryExport", ["ids": chosen.map { $0.string("id") }, "projectId": scope])
                let entries = payload.rows("entries")
                let pair = { (word: Fields) in [word.string("term"), word.string("alias")] }
                guard entries.count == chosen.count, Set(entries.map(pair)) == Set(chosen.map(pair)) else {
                    self.error = tr("Die Liste hat sich geändert. Wähle die Begriffe erneut.")
                    return
                }
                let data = try JSONSerialization.data(
                    withJSONObject: payload, options: [.sortedKeys, .withoutEscapingSlashes])
                try PrivateExport.write(data, to: url)
                dismiss()
            } catch { self.error = tr("Die Wortliste konnte nicht exportiert werden.") }
        }
    }
}
