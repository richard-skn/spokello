import AppKit
import SwiftUI

enum CaptureChoice: Int, Identifiable {
    case manual, automatic
    var id: Int { rawValue }
}

struct CapturePreparation: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var session: MeetingSession
    let automatic: Bool
    @UIState private var chosen: MeetingHint?
    @UIState private var consent = false

    private var apps: [MeetingHint] {
        MeetingHint.automaticChoices(excluding: model.prefs.excluded, including: model.prefs.meetingApps)
    }
    private var selected: MeetingHint? {
        if let source = session.sourceID {
            return MeetingHint.match(source, excluding: Set(model.prefs.excluded), including: model.prefs.meetingApps)
                .flatMap { $0.isBrowser ? nil : $0 }
        }
        return chosen
    }

    private var audioSources: String {
        if session.sourceName != nil {
            return "Mikrofon und alle Töne der gewählten App werden aufgenommen, auch aus weiteren Tabs."
        }
        if #available(macOS 15.2, *) {
            return "Nur dein Mikrofon wird aufgenommen. Für die Stimmen der anderen wähle zusätzlich die Anruf-App."
        }
        return "Nur dein Mikrofon wird aufgenommen. App-Ton ist ab macOS 15.2 verfügbar."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(automatic ? "Nächsten Anruf aufnehmen" : "Aufnahme starten").font(.title2.bold())
            if automatic {
                HStack {
                    Text("Anruf-App")
                    Spacer()
                    SettingMenu("Anruf-App", selected?.app ?? "App wählen") {
                        ForEach(apps, id: \.self) { hint in
                            Button(hint.app) {
                                chosen = hint
                                consent = false
                            }
                        }
                    }.disabled(session.sourceName != nil)
                }
                Text(
                    "Gilt einmal für die nächsten 30 Minuten. Der Start folgt auf Mikrofonaktivität dieser App. Endet sie, stoppt auch die Aufnahme."
                )
                .foregroundStyle(Color.supportingText).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            if #available(macOS 15.2, *) {
                HStack {
                    Text("App-Ton").font(.headline)
                    Spacer()
                    if session.phase == .choosing {
                        Button("Auswahl abbrechen") { session.removeSource() }
                    } else if let name = session.sourceName {
                        Text(name).lineLimit(1)
                        Button("Entfernen") {
                            session.removeSource()
                            consent = false
                        }
                    } else {
                        Button("App wählen …") {
                            consent = false
                            session.chooseSource(model)
                        }
                    }
                }
                if automatic && session.sourceID != nil && selected == nil {
                    HelpLine(
                        "Für Browser und unbekannte Apps ist nur der manuelle Start verfügbar.", icon: "info.circle")
                }
            }
            if let issue = session.issue { Text(issue).foregroundStyle(.red) }
            if !model.hasMic || !model.microphoneAvailable {
                Button("Mikrofon unter „Audio & Sprache“ einrichten") {
                    dismiss()
                    model.navigate(.audio)
                }
            } else {
                Text(audioSources)
                    .font(.callout).foregroundStyle(Color.supportingText).fixedSize(horizontal: false, vertical: true)
            }
            Toggle("Alle Beteiligten stimmen der Aufnahme zu.", isOn: $consent).toggleStyle(.checkbox)
            HStack {
                Button("Abbrechen", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(automatic ? "Einmal aktivieren" : "Jetzt aufnehmen") {
                    guard consent, session.available(model), model.hasMic, model.microphoneAvailable else { return }
                    if automatic, let selected {
                        model.prefs.detectsMeetings = true
                        session.consent = true
                        session.arm(selected, model: model)
                        if session.armedFor == nil { return }
                    } else if !automatic {
                        session.consent = true
                        session.start(model)
                    }
                    dismiss()
                }.buttonStyle(PrimaryButton())
                    .disabled(
                        !consent || session.phase != .idle || !session.available(model) || !model.hasMic
                            || !model.microphoneAvailable
                            || (automatic && selected == nil))
            }
        }.padding(24).frame(width: 480)
            .onChange(of: session.sourceID) { _, _ in consent = false }
            .onChange(of: model.prefs.microphone) { _, _ in consent = false }
            .onChange(of: model.isLocked) { _, locked in
                if locked {
                    consent = false
                    dismiss()
                }
            }
            .onDisappear {
                if session.armedFor == nil && (session.phase == .idle || session.phase == .choosing) {
                    session.removeSource()
                }
            }
    }
}

struct MeetingIdentity: View {
    let id: String
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let hint = MeetingHint.match(id, excluding: [], including: model.prefs.meetingApps)
        HStack(spacing: 6) {
            if !id.isEmpty, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 31, height: 31)
            } else {
                let fallback =
                    hint?.isBrowser == true
                    ? "globe"
                    : hint?.app == "Zoom"
                        ? "video.fill"
                        : hint?.app == "Microsoft Teams" ? "person.2.fill" : id.isEmpty ? "mic.fill" : "phone.fill"
                MiniIcon(name: fallback)
            }
        }.accessibilityElement().accessibilityLabel(hint?.app ?? "Meeting").help(hint?.app ?? "Meeting")
    }
}

struct ReportView: View {
    @EnvironmentObject private var model: AppModel
    let source: String
    @ObservedObject var analysis: MeetingAnalysis
    let accept: (MeetingReport) -> Void
    var saveCopy = false
    @UIState private var consentFor: String?
    private var id: String { model.prefs.textChoice(for: .meeting) }
    private var service: String { SpeechCatalog.name(SpeechCatalog.provider(id)) }
    var body: some View {
        PanelGroup {
            PreferenceRow(
                "Analyse", id.isEmpty ? "Lokal" : "\(service) · \(SpeechCatalog.title(id))", icon: "list.bullet"
            ) {
                if analysis.loading {
                    ProgressView().controlSize(.small).accessibilityLabel("Analysieren")
                } else {
                    Button(analysis.report == nil ? "Analysieren" : "Erneut analysieren") {
                        if id.isEmpty { analysis.analyze(source, using: id, model: model) } else { consentFor = id }
                    }.disabled(source.isEmpty || model.transformBusy || model.busy || model.isLocked || model.keyBusy)
                }
            }
            if !analysis.issue.isEmpty { HelpLine(analysis.issue, icon: "exclamationmark.circle").padding(14) }
            if let report = analysis.report {
                FineLine()
                VStack(alignment: .leading, spacing: 13) {
                    Text(verbatim: report.text).textSelection(.enabled).lineSpacing(3).fixedSize(
                        horizontal: false, vertical: true)
                    HStack {
                        Button("Schließen") { analysis.clear() }
                        Spacer()
                        Button("Kopieren") { model.copy(report.text) }
                        Button(saveCopy ? "Als neue Notiz" : "Übernehmen") { accept(report) }
                            .buttonStyle(PrimaryButton())
                    }.disabled(model.isLocked || model.busy || analysis.loading)
                }.padding(16)
            }
        }.alert(
            "Text zur Analyse senden?",
            isPresented: Binding(get: { consentFor != nil }, set: { if !$0 { consentFor = nil } }),
            presenting: consentFor
        ) { selected in
            Button("Abbrechen", role: .cancel) {}
            Button("Senden") { analysis.analyze(source, using: selected, model: model) }
        } message: { selected in
            Text(
                "Der \(saveCopy ? "gespeicherte Meetingtext" : "Transkripttext") geht an \(SpeechCatalog.name(SpeechCatalog.provider(selected))). Dafür können Kosten entstehen. Stimmen alle Beteiligten zu?"
            )
        }
    }
}

struct SavedMeeting: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @StateObject private var analysis = MeetingAnalysis()
    let record: LocalItem
    @UIState private var issue = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                MeetingIdentity(id: record.value.string("sourceId"))
                Text(verbatim: record.title).font(.title2.bold()).lineLimit(2)
                Spacer()
                Button("Schließen") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ReportView(source: record.text, analysis: analysis, accept: save, saveCopy: true)
                    Text(verbatim: record.text).lineSpacing(4).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.padding(5)
            }
            if !issue.isEmpty { Text(issue).foregroundStyle(.red) }
            HStack {
                Button("Kopieren") { model.copy(record.text) }
                Spacer()
                Button("In Notizen öffnen") {
                    model.noteToOpen = record.id
                    dismiss()
                    model.navigate(.notes)
                }.buttonStyle(PrimaryButton())
            }
        }.padding(22).frame(width: 560, height: 470)
            .onDisappear { analysis.clear() }
    }

    private func save(_ report: MeetingReport) {
        guard !model.isLocked, !model.closing, !model.privateMode else { return }
        do {
            let saved = try Core.object(
                "saveNote",
                [
                    "origin": "summary", "sourceId": record.id,
                    "title": "Analyse · " + String(record.title.prefix(110)), "text": report.text,
                ])
            model.refreshAfterWrite(model.reloadNotes)
            model.noteToOpen = saved.string("id")
            dismiss()
            model.navigate(.notes)
        } catch { issue = error.localizedDescription }
    }
}
