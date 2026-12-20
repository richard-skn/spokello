import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// A visible draft, never an invitation. A time mentioned in the meeting
/// may belong to someone else. Do not choose between several dates.
struct MeetingAppointment: Identifiable {
    let id = UUID()
    var title: String
    var summary: String
    var owner: String
    var start = Date.distantPast
    var zone = TimeZone.current
    var minutes = 30
    var suggestion: String?

    init(title: String, summary: String, owner: String = "", detectTime: Bool = true, now: Date = .now) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.title = title.isEmpty ? tr("Folgetermin") : title
        self.summary = summary
        self.owner = owner
        let calendar = Calendar.current
        // Only prefill a single future match which actually contains a time
        // and a calendar date. Never resolve a relative "tomorrow" from an old note.
        guard detectTime, summary.utf8.count <= 32_768,
            let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue)
        else { return }
        let matches = detector.matches(in: summary, range: NSRange(location: 0, length: summary.utf16.count))
        guard matches.count == 1, let item = matches.first, item.duration == 0, item.timeZone == nil,
            let date = item.date, date > now,
            let range = Range(item.range, in: summary)
        else { return }
        let found = String(summary[range])
        // NSDataDetector may leave a zone or a city name outside the match.
        let suffix = summary[range.upperBound...].prefix(64)
        guard suffix.range(
            of: #"^\h*[(,]?\h*(?:[a-zA-Z_]+/|[+\-−]\d|[A-Z]{2,5}\b|(?i:(?:\p{L}+\h+){1,2}time\b))"#,
            options: .regularExpression) == nil,
            Self.isLocalTime(date, matched: found, calendar: calendar)
        else { return }
        start = date
        suggestion = found
    }

    // A detector can turn 29 February into 1 March, or choose one of two
    // occurrences of 02:30. Only accept a unique, literal local date and time.
    static func isLocalTime(_ date: Date, matched text: String, calendar: Calendar) -> Bool {
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        guard let year = parts.year, (2000...2099).contains(year), let month = parts.month, let day = parts.day,
            let clock = text.range(
                of: #"\b\d{1,2}(?::\d{2}(?:\h*(?:uhr|[ap]\.?m))?|\h*(?:uhr|[ap]\.?m))\b"#,
                options: [.regularExpression, .caseInsensitive])
        else { return false }
        let literal = text[clock]
        let time = literal.split { !$0.isNumber }.compactMap { Int($0) }
        guard var hour = time.first else { return false }
        let period = literal.filter(\.isLetter).lowercased()
        if period == "am" || period == "pm" {
            guard (1...12).contains(hour) else { return false }
            hour = hour % 12 + (period == "pm" ? 12 : 0)
        }
        let dateText = text.replacingCharacters(in: clock, with: " ")
        let numbers = dateText.split { !$0.isNumber }.compactMap { Int($0) }
        // "07/11/2031" and "07-11-2031" can mean two different days.
        let dayFirst = numbers == [day, month, year] && (dateText.contains(".") || day > 12 || day == month)
        let monthFirst = numbers == [month, day, year] && day > 12
        guard parts.hour == hour, parts.minute == (time.count == 2 ? time[1] : 0), parts.second == 0,
            numbers == [year, month, day] || dayFirst || monthFirst || numbers == [day, year] || numbers == [year, day]
        else { return false }
        return uniqueLocalTime(date, in: calendar.timeZone)
    }

    static func uniqueLocalTime(_ date: Date, in zone: TimeZone) -> Bool {
        // A repeated local minute can be 30 minutes apart (Lord Howe).
        // Try the adjacent days' offsets, which also covers the second occurrence.
        let offset = zone.secondsFromGMT(for: date)
        for seconds in [-86_400.0, 86_400.0] {
            let other = zone.secondsFromGMT(for: date.addingTimeInterval(seconds))
            if other == offset { continue }
            let alternative = date.addingTimeInterval(TimeInterval(offset - other))
            if zone.secondsFromGMT(for: alternative) == other { return false }
        }
        return true
    }

    // Saved headings retain the language used at the time of the meeting.
    // Some languages share a heading but use different transcript labels.
    private static let headings: (notes: Set<String>, transcript: Set<String>) = {
        let keys = ["Stichpunkte", "Entscheidungen", "Aufgaben"]
        var notes = Set(keys)
        var transcript: Set<String> = ["Transkript"]
        for language in AppLanguage.allCases where language != .system && language != .german {
            let strings = language.catalog()
            notes.formUnion(keys.compactMap { strings[$0] })
            if let label = strings["Transkript"] { transcript.insert(label) }
        }
        return (notes, transcript)
    }()

    static func savedSummary(_ body: String) -> String {
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        guard let first = lines.first, lines.count > 1 else { return MeetingReport.local(text).text }
        if headings.transcript.contains(String(first)) {
            return MeetingReport.local(lines.dropFirst().joined(separator: "\n")).text
        }
        // An edited notes heading must not bring the raw transcript back.
        let notes = lines.prefix { !headings.transcript.contains(String($0)) }
        if notes.count < lines.count || headings.notes.contains(String(first)) {
            return notes.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return MeetingReport.local(text).text
    }

    static func savedTranscript(_ body: String) -> String {
        let lines = body.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        let first: Int
        if let index = lines.firstIndex(where: { headings.transcript.contains(String($0)) }) {
            first = index + 1
        } else if body.range(of: #"^\[\d{2,5}:[0-5]\d\]"#, options: .regularExpression) != nil {
            // A timestamped recording can also be stored without a heading.
            first = 0
        } else {
            // A saved notes-only meeting has no transcript to cite.
            return ""
        }
        // A later, accepted analysis may have been appended in the notes editor.
        return lines.dropFirst(first).joined(separator: "\n")
            .components(separatedBy: "\n\n")
            .filter { block in
                let lines = block.split(separator: "\n")
                guard lines.count > 1, let name = lines.first, headings.notes.contains(String(name))
                else { return true }
                return !lines.dropFirst().allSatisfy { $0.hasPrefix("• ") }
            }.joined(separator: "\n\n")
    }

    func event(json: Bool = false, timeZone: TimeZone? = nil) throws -> Data {
        guard Self.uniqueLocalTime(start, in: timeZone ?? zone) else {
            throw AppError(
                tr("Diese Uhrzeit fällt bei der Zeitumstellung aus oder kommt zweimal vor. Wähle eine andere Uhrzeit."),
                reportable: false)
        }
        let time = Int(start.timeIntervalSince1970 / 60) * 60
        guard time > Int(Date.now.timeIntervalSince1970) else {
            throw AppError(tr("Wähle einen zukünftigen Termin."), reportable: false)
        }
        let name = owner.trimmingCharacters(in: .whitespacesAndNewlines)
        let description = name.isEmpty ? summary : tr("Verantwortlich · {0}", name) + "\n" + summary
        let fields: Fields = [
            "title": title, "description": description, "start": time, "minutes": minutes,
            "format": json ? "json" : "ics",
        ]
        guard let text = try Core.call("calendarDraft", fields) as? String else {
            throw AppError(tr("Der Termin konnte nicht erstellt werden."))
        }
        return Data(text.utf8)
    }
}

struct AppointmentButton: View {
    @EnvironmentObject private var model: AppModel
    let title: String
    let summary: String?
    var transcript = ""
    var stored = false
    @UIState private var source: MeetingSource?

    var body: some View {
        Button {
            guard !model.isLocked, !model.closing, !model.privateMode else { return }
            source = MeetingSource(
                title: title, summary: summary ?? MeetingAppointment.savedSummary(transcript),
                transcript: stored ? MeetingAppointment.savedTranscript(transcript) : transcript)
        } label: {
            Label(tr("Termin …"), systemImage: "calendar.badge.plus")
        }
        .help(tr("Kalendereintrag mit Zusammenfassung vorbereiten"))
        .disabled(model.isLocked || model.privateMode || model.busy)
        .sheet(item: $source) { value in
            AgreementReview(source: value)
        }
    }
}

/// Keep the chosen wall date and clock separate until the user chooses a
/// zone. Switching zones must not silently shift either of the visible fields.
struct MeetingTime {
    var day: Date?
    var clock = ""
    var zone = ""

    init(_ draft: MeetingAppointment) {
        guard draft.suggestion != nil else { return }
        day = draft.start
        let time = Calendar.current.dateComponents([.hour, .minute], from: draft.start)
        clock = String(format: "%02d:%02d", time.hour ?? 0, time.minute ?? 0)
    }

    static func clockParts(_ text: String) -> (Int, Int)? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, (1...2).contains(parts[0].count), parts[1].count == 2,
            parts.joined().utf8.allSatisfy({ (48...57).contains($0) }),
            let hour = Int(parts[0]), hour < 24, let minute = Int(parts[1]), minute < 60
        else { return nil }
        return (hour, minute)
    }

    static func timeZone(_ value: String) -> TimeZone? {
        let id = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if id.isEmpty { return .current }
        if id.uppercased() == "UTC" { return TimeZone(secondsFromGMT: 0) }
        if id.uppercased().hasPrefix("UTC") {
            let offset = id.dropFirst(3)
            guard let sign = offset.first, sign == "+" || sign == "-",
                let (h, m) = clockParts(String(offset.dropFirst())), h * 60 + m <= 14 * 60
            else { return nil }
            return TimeZone(secondsFromGMT: (sign == "+" ? 1 : -1) * (h * 3600 + m * 60))
        }
        guard id.contains("/"), TimeZone.knownTimeZoneIdentifiers.contains(id) else { return nil }
        return TimeZone(identifier: id)
    }

    func apply(to draft: inout MeetingAppointment) throws {
        guard let day, let (hour, minute) = Self.clockParts(clock.trimmingCharacters(in: .whitespaces)) else {
            throw AppError(tr("Wähle ein Datum und gib die Uhrzeit als HH:MM ein."), reportable: false)
        }
        guard let zone = Self.timeZone(zone) else {
            throw AppError(tr("Prüfe die Zeitzone. Beispiele sind UTC+02:00 und Europe/Berlin."), reportable: false)
        }
        var calendar = Calendar(identifier: .gregorian)
        var parts = calendar.dateComponents([.year, .month, .day], from: day)
        parts.hour = hour
        parts.minute = minute
        calendar.timeZone = zone
        guard let date = calendar.date(from: parts),
            calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date) == parts,
            MeetingAppointment.uniqueLocalTime(date, in: zone)
        else {
            throw AppError(
                tr("Diese Uhrzeit fällt bei der Zeitumstellung aus oder kommt zweimal vor. Wähle eine andere Uhrzeit."),
                reportable: false)
        }
        draft.start = date
        draft.zone = zone
    }
}

struct AppointmentEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @UIState var draft: MeetingAppointment
    @UIState private var time: MeetingTime
    @UIState private var picking = false
    @UIState private var selection = Date.now
    @UIState private var issue = ""
    private var blocked: Bool { model.isLocked || model.privateMode || model.closing }

    init(draft: MeetingAppointment) {
        _draft = UIState(initialValue: draft)
        _time = UIState(initialValue: MeetingTime(draft))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Label(tr("Kalendereintrag"), systemImage: "calendar.badge.plus")
                .font(NoteStyle.title).accessibilityAddTraits(.isHeader)
            TextField(tr("Titel"), text: $draft.title, axis: .vertical).font(.headline)
                .lineLimit(1...2).textFieldStyle(.roundedBorder).accessibilityLabel(tr("Titel"))
            HStack {
                Text(tr("Verantwortlich"))
                TextField("", text: $draft.owner).accessibilityLabel(tr("Verantwortlich"))
                    .textFieldStyle(.roundedBorder)
            }
            HStack {
                Button {
                    selection = time.day ?? .now
                    picking = true
                } label: {
                    Label(
                        time.day?.formatted(.dateTime.day().month(.twoDigits).year().locale(AppLanguage.locale))
                            ?? tr("Datum wählen"), systemImage: "calendar")
                }
                .popover(isPresented: $picking) {
                    VStack(alignment: .trailing) {
                        DatePicker(tr("Datum wählen"), selection: $selection, displayedComponents: .date)
                            .datePickerStyle(.graphical)
                        Button(tr("Übernehmen")) {
                            time.day = selection
                            picking = false
                        }
                    }.padding(12)
                }
                TextField("HH:MM", text: $time.clock).accessibilityLabel(tr("Uhrzeit"))
                    .textFieldStyle(.roundedBorder).frame(width: 68)
                Spacer()
                Picker(tr("Dauer"), selection: $draft.minutes) {
                    ForEach([15, 30, 45, 60, 90, 120], id: \.self) { minutes in
                        Text(durationText(minutes * 60)).tag(minutes)
                    }
                }.fixedSize()
            }
            HStack {
                let zoneHint = tr("Ortszeit") + " · " + tr("z. B. UTC+02:00 oder Europe/Berlin")
                Text(tr("Zeitzone")).fixedSize()
                TextField(zoneHint, text: $time.zone)
                    .textFieldStyle(.roundedBorder).accessibilityLabel(tr("Zeitzone"))
                    .accessibilityHint(zoneHint).help(zoneHint)
            }
            if let source = draft.suggestion {
                HelpLine(tr("Zeitangabe gefunden · {0}", source))
            }
            Text(tr("Zusammenfassung")).font(.headline)
            TextEditor(text: $draft.summary).font(NoteStyle.body).scrollContentBackground(.hidden)
                .accessibilityLabel(tr("Zusammenfassung")).padding(9).frame(height: 108).panelSurface(radius: 12)
            HelpLine(
                tr(
                    "Die Kalenderdatei enthält nur die angezeigten Angaben. Import in Apple Kalender, Outlook oder Google Kalender. Es wird niemand eingeladen."
                ))
            if !issue.isEmpty { Text(issue).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Button(tr("Abbrechen")) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Group {
                    Button(tr("Für MCP sichern …")) { save(json: true) }.buttonStyle(SecondaryButton())
                    Button(tr("Als .ics sichern …")) { save(json: false) }.buttonStyle(PrimaryButton())
                }
                .disabled(
                    blocked || model.busy || draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(22).frame(width: 540).protectedWhileLocked(model.isLocked)
        .onChange(of: blocked) { _, stop in if stop { dismiss() } }
    }

    private func save(json: Bool) {
        guard !blocked, !model.busy else { return }
        issue = ""
        do { try time.apply(to: &draft) } catch {
            issue = error.localizedDescription
            return
        }
        model.saveExport(meeting: draft, json: json) { error in
            if let error { issue = error } else { dismiss() }
        }
    }
}

extension AppModel {
    // The destination is always chosen by the user. Never configure an agent,
    // open an account or send the saved document from the application.
    func saveExport(meeting: MeetingAppointment?, json: Bool, completion: ((String?) -> Void)? = nil) {
        guard !isLocked, !privateMode, !closing, !busy, exportPanel == nil,
            let window = meeting == nil ? NSApp.mainWindow : NSApp.keyWindow
        else { return }
        func failed(_ error: Error) {
            let code = meeting == nil ? "WL-STORE-01" : "WL-CAL-01"
            if let completion {
                completion(failureText(error, fallback: code))
            } else {
                showError(error, issue: recordFailure(error, fallback: code) != nil)
            }
        }
        let data: Data
        do {
            if let meeting {
                data = try meeting.event(json: json)
            } else if json, let usage = try Core.call("usageReport") as? String {
                data = Data(usage.utf8)
            } else {
                return
            }
        } catch {
            failed(error)
            return
        }
        let picker = NSSavePanel()
        let suffix = json ? "json" : "ics"
        if let type = UTType(filenameExtension: suffix) { picker.allowedContentTypes = [type] }
        picker.nameFieldStringValue = (meeting == nil ? "Spokello-Stats." : "Spokello.") + suffix
        if json {
            picker.message =
                meeting == nil
                ? tr(
                    "Nur Zahlen je KI-App und dein Tipptempo. Ein MCP-Client kann die Datei lesen, wenn du sie einrichtest."
                )
                : tr("Ein eingerichteter MCP-Client kann Titel, Zeit, Zusammenfassung und die angegebene Person lesen.")
        }
        picker.isExtensionHidden = false
        exportPanel = picker
        picker.beginSheetModal(for: window) { [weak self] reply in
            guard let self else { return }
            self.exportPanel = nil
            guard !self.isLocked, !self.privateMode, !self.closing, reply == .OK else { return }
            guard let url = picker.url, url.isFileURL, url.pathExtension.lowercased() == suffix else {
                failed(AppError(tr("Die Datei konnte nicht gesichert werden.")))
                return
            }
            do {
                try PrivateExport.write(data, to: url)
                completion?(nil)
                self.report(json ? tr("JSON-Datei gesichert.") : tr("Kalenderdatei gesichert."))
            } catch { failed(AppError(tr("Die Datei konnte nicht gesichert werden."))) }
        }
    }
}
