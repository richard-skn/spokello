import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The Rust core supplies fixed metadata. Only open a URL that encodes exactly the two fields shown.
struct IssueReport: Identifiable {
    let id = UUID()
    let code: String
    let title: String
    let body: String
    let url: URL
    let fromHistory: Bool
    var text: String { title + "\n\n" + body }

    init?(_ values: Fields, fromHistory: Bool = false) {
        self.fromHistory = fromHistory
        code = values.string("code")
        title = values.string("title")
        body = values.string("body")
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._"))
        let metadata = allowed.union(CharacterSet(charactersIn: " []+=\n"))
        let stage = values.string("stage")
        let prefix = "[\(code)] "
        let status = title.dropFirst(prefix.count)
        let source = fromHistory ? "history " : ""
        let origin = fromHistory ? "reporting " : ""
        func encode(_ text: String) -> String? {
            text.addingPercentEncoding(withAllowedCharacters: allowed)?.replacingOccurrences(of: "%20", with: "+")
        }
        guard code.utf8.count <= 24, code.range(of: #"^SP-[A-Z0-9]+-[0-9]{2}\z"#, options: .regularExpression) != nil,
            title.utf8.count <= 92, title.hasPrefix(prefix), !title.contains("\n"), !status.isEmpty,
            body.utf8.count <= 430, !stage.isEmpty, body.components(separatedBy: "\n").count == 6,
            body.hasPrefix(
                "Spokello \(source)diagnostic v1\ncode = \(code)\nstage = \(stage)\nstatus = \(status)\n\(origin)app = "
            ),
            body.hasSuffix("\n\(origin)platform = macOS"),
            (title + body).unicodeScalars.allSatisfy({ $0.isASCII && metadata.contains($0) }),
            let subject = encode(title), let description = encode(body),
            let target = URL(
                string: "https://github.com/richard-skn/spokello/issues/new?title=\(subject)&body=\(description)"),
            target.absoluteString.utf8.count <= 1200, target.absoluteString == values.string("url")
        else { return nil }
        url = target
    }

    func writeLog(to file: URL) throws {
        guard file.isFileURL, file.pathExtension.lowercased() == "txt" else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        try PrivateExport.write(Data(text.utf8), to: file)
    }
}

extension AppModel {
    func recordFailure(_ error: Error, fallback: String) -> String? {
        let appError = error as? AppError
        guard !privateMode, !isLocked, !closing, appError?.reportable != false,
            !(error is CancellationError), (error as? CocoaError)?.code != .userCancelled,
            (error as? URLError)?.code != .cancelled
        else { return nil }
        // Only the action's code goes to the core. The localized message stays in its own view.
        refreshIssue(appError?.failureCode ?? fallback)
        return lastIssue?.code
    }

    func failureText(_ error: Error, fallback: String) -> String {
        _ = recordFailure(error, fallback: fallback)
        return error.spokelloMessage
    }

    var canPreviewIssue: Bool {
        !privateMode && !isLocked && !closing && !busy && !keyBusy && !transformBusy
            && !showingDiagnosticLog && issuePreview == nil && reviewDraft == nil && exportPanel == nil
            && retryResult == nil && liveRecoveryRequest == nil
    }

    func refreshIssue(_ fallback: String? = nil, check: String? = nil, clipboard: String? = nil) {
        guard !privateMode, !isLocked, !closing else { return }
        do {
            if let fallback {
                var data: Fields = ["code": fallback]
                if let check { data["check"] = check }
                if let clipboard { data["clipboard"] = clipboard }
                try Core.call("recordIssue", data)
            }
            lastIssue = (try Core.call("issueReport") as? Fields).flatMap { IssueReport($0) }
        } catch {
            // Never attach an unrelated report to the current error.
            clearIssue()
            return
        }
        if issuePreview != nil {
            exportPanel?.cancel(nil)
            issuePreview = nil
        }
    }

    func previewIssue(code: String? = nil) {
        guard canPreviewIssue else { return }
        let issue: IssueReport
        if let code {
            guard let fields = try? Core.object("historyIssue", ["code": code]),
                let preview = IssueReport(fields, fromHistory: true), preview.code == code
            else {
                report(tr("Noch kein Fehlerbericht vorhanden."))
                return
            }
            issue = preview
        } else {
            guard let lastIssue else { return }
            issue = lastIssue
        }
        if !mainVisible && !isolated { showApp() }
        guard canPreviewIssue, issue.fromHistory || lastIssue?.id == issue.id else { return }
        if notice?.issueID == issue.id { notice = nil }
        issuePreview = issue
    }

    func clearIssue() {
        if issuePreview != nil { exportPanel?.cancel(nil) }
        if notice?.issueID != nil { notice = nil }
        issuePreview = nil
        lastIssue = nil
        _ = try? Core.call("clearIssue")
    }

    func clearDiagnostics() {
        showingDiagnosticLog = false
        clearIssue()
        liveRecovery = nil
        liveRecoveryRequest = nil
        _ = try? Core.call("discardLiveRecovery")
    }

    func canShareIssue(_ issue: IssueReport) -> Bool {
        !isolated && !privateMode && !isLocked && !closing && !busy
            && issuePreview?.id == issue.id && (issue.fromHistory || lastIssue?.id == issue.id)
    }

    func saveIssue(_ issue: IssueReport, completion: @escaping (Bool) -> Void) {
        guard canShareIssue(issue), exportPanel == nil, let window = NSApp.keyWindow else { return }
        let picker = NSSavePanel()
        picker.allowedContentTypes = [.plainText]
        picker.nameFieldStringValue = "Spokello-\(issue.code).txt"
        picker.isExtensionHidden = false
        exportPanel = picker
        picker.beginSheetModal(for: window) { [weak self] reply in
            guard let self else { return }
            self.exportPanel = nil
            guard self.canShareIssue(issue), reply == .OK, let file = picker.url else { return }
            do {
                try issue.writeLog(to: file)
                completion(true)
            } catch { completion(false) }
        }
    }
}

/// The local timeline is never part of a public issue or its URL.
struct DiagnosticLogView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @UIState private var log = ""
    @UIState private var error = ""
    @UIState private var confirm = false

    private func load(clear: Bool = false) {
        guard !model.privateMode, !model.isLocked, !model.closing else { return }
        do {
            if clear { try Core.call("clearDiagnosticLog") }
            let entries = try Core.list("diagnosticLog")
            log = entries.map { entry in
                let time = Date(timeIntervalSince1970: Double(entry.value.int("at")))
                return time.formatted(date: .numeric, time: .standard) + "  " + entry.value.string("detail")
            }.joined(separator: "\n\n")
            error = ""
        } catch { self.error = error.spokelloMessage }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(tr("Lokales Protokoll"), systemImage: "stethoscope")
                .font(NoteStyle.title).accessibilityAddTraits(.isHeader)
            Text(tr("Bis zu 50 Einträge für höchstens 7 Tage. Ohne Diktate, Ton oder Schlüssel."))
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                if log.isEmpty {
                    Text(
                        model.settings.int("historyDays") == 0
                            ? tr("Der Verlauf ist ausgeschaltet.") : tr("Noch keine Einträge.")
                    )
                    .foregroundStyle(.secondary).padding()
                } else {
                    Text(verbatim: log).font(.system(size: 12, design: .monospaced))
                        .textSelection(.enabled).lineSpacing(3)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.quiet, in: RoundedRectangle(cornerRadius: 10))
            if !error.isEmpty { Text(error).foregroundStyle(.red) }
            HStack {
                Button(tr("Löschen"), role: .destructive) { confirm = true }
                    .disabled(log.isEmpty || model.busy)
                Button(tr("Aktualisieren")) { load() }.disabled(model.busy)
                Spacer()
                Button(tr("Schließen")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(22).frame(width: 616, height: 440)
        .protectedWhileLocked(model.isLocked || model.privateMode)
        .onAppear { load() }
        .alert(tr("Protokoll löschen?"), isPresented: $confirm) {
            Button(tr("Abbrechen"), role: .cancel) {}
            Button(tr("Löschen"), role: .destructive) { load(clear: true) }
        }
    }
}

struct IssueReportView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let issue: IssueReport
    @UIState private var status = ""
    @UIState private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Label(tr("Diagnosebericht"), systemImage: "stethoscope")
                    .font(NoteStyle.title).accessibilityAddTraits(.isHeader)
                Spacer()
                if !issue.fromHistory {
                    Button(tr("Bericht löschen"), role: .destructive) {
                        guard model.issuePreview?.id == issue.id, model.lastIssue?.id == issue.id else { return }
                        model.clearIssue()
                    }
                    .buttonStyle(TextAction())
                    .help(tr("Nur die aktuelle Vorschau löschen. Verlauf und gesicherte Dateien bleiben erhalten."))
                }
            }
            Text(
                tr(
                    "Nur Fehlercode, Verarbeitungsschritt, Version und Plattform. Keine Diktate, Aufnahmen oder Systemprotokolle."
                )
            )
            .fixedSize(horizontal: false, vertical: true)
            PanelGroup {
                Text(verbatim: issue.title).font(.headline).padding(13)
                FineLine()
                Text(verbatim: issue.body).font(.system(size: 12.5, design: .monospaced))
                    .lineSpacing(3).padding(13)
            }
            HStack {
                Button(tr("Bericht kopieren")) {
                    guard model.canShareIssue(issue) else { return }
                    model.copy(issue.text)
                    status = model.notice?.text ?? ""
                    failed = model.notice?.error == true
                    model.notice = nil
                }
                Button(tr("Als Text sichern …")) {
                    model.saveIssue(issue) { saved in
                        status = saved ? tr("Bericht gesichert.") : tr("Die Datei konnte nicht gesichert werden.")
                        failed = !saved
                    }
                }
            }
            .buttonStyle(SecondaryButton())
            .disabled(!model.canShareIssue(issue))
            if !status.isEmpty {
                Text(status).foregroundStyle(failed ? Color.red : Color.supportingText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HelpLine(
                tr(
                    "Beim Öffnen erhält GitHub die angezeigten Daten über die URL. Sie können im Browserverlauf stehen. Das Issue wird erst öffentlich, wenn du es auf GitHub absendest."
                ), icon: "hand.raised")
            HStack {
                Button(tr("Schließen")) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button {
                    guard model.canShareIssue(issue) else { return }
                    if NSWorkspace.shared.open(issue.url) {
                        dismiss()
                    } else {
                        status = tr("GitHub konnte nicht geöffnet werden.")
                        failed = true
                    }
                } label: {
                    Label(tr("Auf GitHub öffnen …"), systemImage: "arrow.up.right.square")
                }
                .buttonStyle(PrimaryButton())
                .disabled(!model.canShareIssue(issue))
            }
        }
        .padding(22).frame(width: 560).protectedWhileLocked(model.isLocked)
    }
}
