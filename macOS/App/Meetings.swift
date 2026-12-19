import AppKit
import Combine
import Foundation

/// One mono timeline. App packets use their presentation times, not the order in which
/// the two capture queues happen to deliver them. Only the microphone advances the clock.
struct MeetingAudio {
    static let hz = 24_000
    static let secondsPerPart = 180
    static let maxSeconds = 60 * 60
    private static let partSize = secondsPerPart * hz
    private static let limit = maxSeconds * hz
    private static let startupLimit = 6 * hz
    private var anchor: (time: Double, frame: Int)?
    private var appEnd = 0
    private var appSignal = Signal()
    private(set) var frames = 0
    private(set) var parts: [Data] = []

    var seconds: Int { frames / Self.hz }
    var full: Bool { frames == Self.limit }
    var receivedAppAudio: Bool { appSignal.heard }

    mutating func microphone(_ data: Data) {
        guard !data.isEmpty, data.count.isMultiple(of: 2) else { return }
        // Keep the approved app audio that arrived while the microphone was starting.
        // Align the first microphone packet with its end, as for the reverse order below.
        if frames == 0 { frames = max(0, appEnd - data.count / 2) }
        let count = min(Self.limit - frames, data.count / 2)
        mix(data, count: count, at: frames)
        frames += count
    }

    mutating func application(_ data: Data, time: Double) -> Bool {
        guard !data.isEmpty, data.count.isMultiple(of: 2) else { return false }
        let samples = data.count / 2
        let first = anchor ?? (time: time, frame: max(0, frames - samples))
        let position = Double(first.frame) + (time - first.time) * Double(Self.hz)
        let tolerance = frames == 0 ? Self.startupLimit : 2 * Self.hz
        guard position.isFinite, abs(position - Double(frames)) <= Double(tolerance) else { return false }
        let frame = max(0, Int(position.rounded()))
        guard frame >= appEnd - 1 else { return false }
        let offset = min(Self.limit, max(frame, appEnd))
        guard frames > 0 || offset + samples <= Self.startupLimit else { return false }
        anchor = first
        appEnd = min(Self.limit, offset + samples)
        appSignal.add(data, count: appEnd - offset)
        mix(data, count: appEnd - offset, at: offset)
        return true
    }

    private mutating func mix(_ data: Data, count: Int, at start: Int) {
        var done = 0
        while done < count {
            let part = (start + done) / Self.partSize
            let offset = (start + done) % Self.partSize
            let length = min(count - done, Self.partSize - offset)
            while parts.count <= part { parts.append(Data()) }
            if parts[part].count == offset * 2 {
                let i = data.startIndex + done * 2
                parts[part].append(data[i..<(i + length * 2)])
                done += length
                continue
            }
            let end = (offset + length) * 2
            if parts[part].count < end { parts[part].count = end }
            parts[part].withUnsafeMutableBytes { output in
                data.withUnsafeBytes { input in
                    for sample in 0..<length {
                        let i = (offset + sample) * 2
                        let a = output.loadUnaligned(fromByteOffset: i, as: Int16.self)
                        let b = input.loadUnaligned(fromByteOffset: (done + sample) * 2, as: Int16.self)
                        output.storeBytes(of: Int16(clamping: Int(a) + Int(b)), toByteOffset: i, as: Int16.self)
                    }
                }
            }
            done += length
        }
    }

    mutating func finish() {
        guard frames > 0 else {
            self = Self()
            return
        }
        // Preserve an app packet that crossed a part boundary before the last mic drain.
        if appEnd > frames { microphone(Data(count: (appEnd - frames) * 2)) }
        if parts.count > 1, parts[parts.count - 1].count < Self.hz * 4 {
            let tail = parts.removeLast()
            parts[parts.count - 1].append(tail)
        }
    }

    mutating func release(_ index: Int) { parts[index] = Data() }

    // Match the core's minimum duration and three audible 20 ms windows, so an entirely
    // quiet part in the middle never stops the rest or sends silent audio to a service.
    static func audible(_ data: Data) -> Bool {
        guard data.count >= hz / 3, data.count.isMultiple(of: 2) else { return false }
        var signal = Signal()
        signal.add(data, count: data.count / 2, final: true)
        return signal.heard
    }

    // App callbacks can be shorter than one window. Carry partial energy across packets.
    private struct Signal {
        private var windows = 0
        private var samples = 0
        private var energy: Int64 = 0
        var heard: Bool { windows >= 3 }

        mutating func add(_ data: Data, count: Int, final: Bool = false) {
            guard !heard else { return }
            data.withUnsafeBytes { bytes in
                for i in 0..<count {
                    let value = Int64(bytes.loadUnaligned(fromByteOffset: i * 2, as: Int16.self))
                    energy += value * value
                    samples += 1
                    if samples == MeetingAudio.hz / 50 || (final && i == count - 1) {
                        if energy > Int64(samples * 36 * 36) { windows += 1 }
                        energy = 0
                        samples = 0
                        if heard { return }
                    }
                }
            }
        }
    }
}

struct MeetingPlan: Equatable {
    let model: String
    let provider: String
    let languages: [String]
    let automaticText: String
    var local: Bool { model.hasPrefix("local/") }

    init(_ configuration: Preferences) {
        let prefs = configuration.forUse(.meeting)
        model = prefs.batchModel
        provider = prefs.providerName
        languages = prefs.recognitionLanguages
        automaticText = configuration.automaticMeetingAnalysis ? configuration.textChoice(for: .meeting) : ""
    }

    func request(_ id: String) -> Fields {
        [
            "id": id, "job": id, "mode": "raw", "model": model, "languages": languages,
            "meeting": true, "test": true, "privateMode": true, "learn": false, "useDictionary": false, "live": false,
        ]
    }

    func recognize(_ audio: Data, id: String) throws -> String {
        try Task.checkCancellation()
        try Core.call("begin", request(id))
        defer { _ = try? Core.call("cancel", ["id": id]) }
        try Task.checkCancellation()
        guard Core.append(audio, to: id) == 0 else { throw AppError("Der Tonabschnitt ist unvollständig.") }
        try Task.checkCancellation()
        return try Self.recognizedText(Core.object("finish", ["id": id]))
    }

    static func recognizedText(_ reply: Fields) throws -> String {
        // Only an explicit "no speech" result may consume a noisy part without text.
        guard let text = reply["text"] as? String,
            !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || (text.isEmpty && reply.flag("noSpeech"))
        else {
            throw AppError("Der Abschnitt hat keinen Text geliefert.")
        }
        return text
    }
}

/// Keep the sentence verbatim. A cue can suggest a passage, never assign a task or assert a decision.
struct MeetingHighlight: Identifiable, Equatable {
    let sentence: String
    let decision: Bool
    var id: String { sentence }

    static func extract(_ text: String) -> [Self] {
        var results: [Self] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { raw, _, _, stop in
            guard let sentence = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
                (10...320).contains(sentence.count), !sentence.contains("?")
            else { return }
            let normalized = sentence.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
            let decisions = [
                "beschluss", "entscheidung", "wir haben beschlossen", "wir haben entschieden", "wir beschließen",
            ]
            let actions = ["aufgabe", "to-do", "todo", "nächster schritt", "ich übernehme", "ich kümmere mich um"]
            func follows(_ cue: String) -> Bool {
                [" ", ": ", ", "].contains { normalized.hasPrefix(cue + $0) && normalized.count > cue.count + 3 }
            }
            let decision = decisions.contains(where: follows)
            guard decision || actions.contains(where: follows),
                !results.contains(where: { $0.sentence == sentence })
            else { return }
            results.append(Self(sentence: sentence, decision: decision))
            stop = results.count >= 20
        }
        return results
    }
}

@MainActor
final class MeetingSession: ObservableObject {
    enum Phase { case idle, choosing, starting, recording, stopped, transcribing, complete }

    @Published private(set) var phase = Phase.idle {
        didSet { onStateChange?() }
    }
    @Published private(set) var elapsed = 0
    @Published private(set) var sourceName: String?
    @Published private(set) var sourceID: String?
    @Published private(set) var armedFor: MeetingHint?
    @Published private(set) var automaticSource: MeetingHint?
    @Published var suggestion: MeetingHint?
    let analysis = MeetingAnalysis()
    var onTranscribed: ((String, MeetingPlan) -> Void)?
    private var expires: DispatchWorkItem?
    private var armedUntil: TimeInterval = 0
    private var armedMicrophone: String?

    @Published private(set) var transcript = ""
    @Published private(set) var highlights: [MeetingHighlight] = []
    @Published private(set) var part = 0
    @Published private(set) var issue: String?
    @Published var consent = false
    @Published var title = ""
    @Published var notes = ""
    @Published var decisions = ""
    @Published var tasks = ""
    var onStateChange: (() -> Void)?

    let micLevel = InputLevel()
    let appLevel = InputLevel()
    private let microphone = MacMicrophone()
    private var source: MeetingCapture?
    private var audio = MeetingAudio()
    private var timer: Timer?
    private var displayActivity: NSObjectProtocol?
    private var started = 0.0
    private var job: String?
    private var work: Task<Void, Never>?
    private var local = false
    private(set) var draftID = UUID()

    deinit {
        if let displayActivity { ProcessInfo.processInfo.endActivity(displayActivity) }
    }

    var recording: Bool { phase == .recording }
    var active: Bool { recording || phase == .starting || phase == .choosing || phase == .transcribing }
    var count: Int { audio.parts.count }
    var status: String {
        switch phase {
        case .idle: "Meeting"
        case .choosing: "App auswählen"
        case .starting: "Aufnahme startet"
        case .recording: "Meeting wird aufgenommen"
        case .stopped: "Aufnahme beendet"
        case .transcribing: "Transkription · Abschnitt \(part + 1) von \(count)"
        case .complete: "Transkription abgeschlossen"
        }
    }

    var hasNotes: Bool {
        [notes, decisions, tasks].contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    var hasUnsavedContent: Bool {
        recording || phase == .starting || phase == .stopped || phase == .transcribing
            || !transcript.isEmpty || hasNotes || !title.isEmpty
    }

    var missingAppAudio: Bool {
        sourceName != nil && !audio.receivedAppAudio && ((recording && elapsed >= 6) || phase == .stopped)
    }

    static func clock(_ seconds: Int) -> String {
        String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    func available(_ model: AppModel) -> Bool {
        !model.busy && !model.isLocked && !model.closing && !model.privateMode && !model.keyBusy
            && !model.setupPending && !model.transformBusy && model.editingKey == nil && model.startupError.isEmpty
    }

    func canStart(_ model: AppModel) -> Bool {
        phase == .idle && consent && available(model) && model.hasMic && model.microphoneAvailable
    }

    @available(macOS 15.2, *)
    func chooseSource(_ model: AppModel) {
        guard phase == .idle, !model.isolated, available(model) else { return }
        removeSource()
        model.stopMeter()
        model.stopPlayback()
        issue = nil
        let input = MeetingCapture()
        input.receive = { [weak self, weak input, weak model] event in
            guard let self, let input, self.source === input, let model else { return }
            switch event {
            case .selected(let name):
                guard self.phase == .choosing else { return }
                self.sourceName = name
                self.sourceID = input.bundleID
                self.phase = .idle
            case .cancelled: self.removeSource()
            case .started:
                guard self.phase == .starting, !model.isLocked, !model.closing, !model.privateMode,
                    input.valid(excluding: model.prefs.excluded)
                else {
                    self.interrupt("Die Aufnahme konnte nicht sicher starten.")
                    return
                }
                self.startMic(model.prefs.microphone)
            case .audio(let data, let time): self.receiveApplication(data, time: time)
            case .failed(let reason): self.interrupt(reason)
            }
        }
        source = input
        phase = .choosing
        input.choose(excluding: model.prefs.excluded)
    }

    func removeSource() {
        guard phase == .idle || phase == .choosing else { return }
        consent = false
        source?.close()
        source = nil
        sourceName = nil
        sourceID = nil
        disarm()
        if phase == .choosing { phase = .idle }
    }

    func disarm() {
        expires?.cancel()
        expires = nil
        armedFor = nil
        armedMicrophone = nil
        armedUntil = 0
    }

    /// A one-shot authorization never survives sleep, a changed source, or a different call.
    func arm(_ hint: MeetingHint, model: AppModel) {
        guard consent, !hint.isBrowser, !model.prefs.excludes(hint.bundleID),
            model.meetingHintsAllowed, canStart(model),
            MeetingHint.automaticChoices(excluding: model.prefs.excluded, including: model.prefs.meetingApps)
                .contains(where: { $0.group == hint.group }),
            sourceID == nil || sourceID?.lowercased() == hint.bundleID.lowercased()
        else {
            consent = false
            return
        }
        disarm()
        consent = false
        suggestion = nil
        armedFor = hint
        armedMicrophone = model.prefs.microphone.isEmpty ? model.defaultMicrophoneName : model.prefs.microphone
        armedUntil = ProcessInfo.processInfo.systemUptime + 1800
        let expire = DispatchWorkItem { [weak self] in self?.removeSource() }
        expires = expire
        DispatchQueue.main.asyncAfter(deadline: .now() + 1800, execute: expire)
    }

    @discardableResult
    func detected(_ hint: MeetingHint?, model: AppModel) -> Bool {
        if let current = automaticSource, current != hint {
            if recording { stop() } else if phase == .starting { cancelStart() }
            automaticSource = nil
        }
        guard let hint else {
            suggestion = nil
            return false
        }
        guard let authorized = armedFor, authorized.group == hint.group, !hint.isBrowser else { return false }
        let authorizedMic = armedMicrophone
        let valid = ProcessInfo.processInfo.systemUptime < armedUntil
        disarm()
        guard valid, model.meetingHintsAllowed, phase == .idle, available(model), !model.metering,
            model.pending.isEmpty,
            model.reviewDraft == nil, !model.prefs.excludes(hint.bundleID),
            authorizedMic == (model.prefs.microphone.isEmpty ? model.defaultMicrophoneName : model.prefs.microphone),
            sourceID == nil || sourceID?.lowercased() == hint.bundleID.lowercased(),
            model.hasMic, model.microphoneAvailable
        else {
            removeSource()
            return false
        }
        consent = true
        automaticSource = hint
        sourceID = hint.bundleID
        start(model)
        return recording || phase == .starting
    }

    func start(_ model: AppModel) {
        guard canStart(model), !model.isolated else { return }
        disarm()
        if sourceID == nil, let suggestion, !model.prefs.excludes(suggestion.bundleID) {
            sourceID = suggestion.bundleID
        }
        suggestion = nil
        model.stopPlayback()
        model.stopMeter()
        model.stopCandidate()
        model.overlay.hide()
        model.observing?.stopObserving()
        model.observing = nil
        consent = false
        issue = nil
        started = ProcessInfo.processInfo.systemUptime
        phase = .starting
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
        if let source {
            source.start(excluding: model.prefs.excluded)
        } else {
            startMic(model.prefs.microphone)
        }
    }

    private func tick() {
        let duration = ProcessInfo.processInfo.systemUptime - started
        if phase == .starting, duration > 10 {
            interrupt(
                microphone.isRunning
                    ? "Vom Mikrofon kommen keine Audiodaten."
                    : "Die ausgewählte App hat die Tonfreigabe nicht bestätigt.")
        } else if recording {
            if source?.valid(excluding: []) == false {
                interrupt("Die App für den Ton wurde geschlossen.")
            } else if duration >= Double(MeetingAudio.maxSeconds) || audio.full {
                stop()
                if issue == nil { issue = "Nach 60 Minuten wurde die Aufnahme beendet." }
            }
        }
    }

    private func startMic(_ uid: String) {
        microphone.onPCM = { [weak self] in self?.receiveMicrophone($0) }
        microphone.onLevel = { [weak self] in self?.micLevel.value = $0 }
        microphone.onError = { [weak self] in self?.microphoneError($0) }
        do {
            try microphone.start(uid: uid)
            started = ProcessInfo.processInfo.systemUptime
        } catch { microphoneError(error.localizedDescription) }
    }

    private func receiveMicrophone(_ bytes: Data) {
        guard recording || phase == .starting else { return }
        audio.microphone(bytes)
        guard audio.frames > 0 else { return }
        if audio.seconds != elapsed { elapsed = audio.seconds }
        if phase == .starting {
            // An idle display sleep suspends the app and discards its private in-memory draft.
            // Manual locking, sleep and user changes still end the meeting immediately.
            displayActivity = ProcessInfo.processInfo.beginActivity(
                options: .idleDisplaySleepDisabled, reason: "Laufende Meetingaufnahme")
            started = ProcessInfo.processInfo.systemUptime
            phase = .recording
        }
    }

    private func receiveApplication(_ data: Data, time: Double) {
        guard sourceName != nil, recording || phase == .starting else { return }
        let warned = missingAppAudio
        guard audio.application(data, time: time) else {
            interrupt("Mikrofon und App-Ton sind nicht mehr synchron.")
            return
        }
        if warned && !missingAppAudio { objectWillChange.send() }
        appLevel.value = MicPCM.level(data)
    }

    func stop() {
        guard recording else { return }
        do {
            try microphone.stop()
            finishRecording()
        } catch { microphoneError(error.localizedDescription) }
    }

    private func microphoneError(_ reason: String) {
        guard recording || phase == .starting else { return }
        guard MacMicrophone.permission == .authorized else {
            microphoneRevoked()
            return
        }
        finishRecording()
        issue = reason
    }

    func microphoneRevoked() {
        guard recording || phase == .starting else { return }
        audio = MeetingAudio()
        elapsed = 0
        draftID = UUID()
        finishRecording()
        issue = "Der Mikrofonzugriff fehlt. Der Ton wurde verworfen. Eigene Einträge bleiben erhalten."
    }

    func cancelStart() {
        guard phase == .starting else { return }
        finishRecording()
    }

    private func interrupt(_ reason: String) {
        guard phase == .starting || recording || source != nil else { return }
        if recording {
            stop()  // Drain validated microphone samples, including on an app-stream failure.
            if issue != nil { return }
        } else {
            finishRecording()
        }
        issue = reason
    }

    private func closeCapture() {
        if let displayActivity {
            ProcessInfo.processInfo.endActivity(displayActivity)
            self.displayActivity = nil
        }
        timer?.invalidate()
        timer = nil
        microphone.cancel()
        source?.close()
        source = nil
        micLevel.value = 0
        appLevel.value = 0
    }

    private func finishRecording() {
        automaticSource = nil
        closeCapture()
        audio.finish()
        elapsed = audio.seconds
        if audio.frames == 0 {
            sourceID = nil
            sourceName = nil
            phase = .idle
        } else {
            phase = .stopped
        }
    }

    func transcribe(_ plan: MeetingPlan, model: AppModel) {
        guard phase == .stopped, available(model), plan == MeetingPlan(model.prefs),
            model.speechReady(for: .meeting)
        else { return }
        guard !model.isolated else { return }
        model.stopMeter()
        model.stopPlayback()
        issue = nil
        local = plan.local
        phase = .transcribing
        sendNext(plan)
    }

    private func sendNext(_ plan: MeetingPlan) {
        guard phase == .transcribing, part < count else { return }
        let bytes = audio.parts[part]
        let id = UUID().uuidString
        job = id
        let recognize: @Sendable (Data, String) throws -> String
        recognize = { try plan.recognize($0, id: $1) }
        work = Task.detached(priority: .userInitiated) { [weak self] in
            let result = Result {
                try Task.checkCancellation()
                if !MeetingAudio.audible(bytes) { return "" }
                try Task.checkCancellation()
                return try recognize(bytes, id)
            }
            guard !Task.isCancelled else { return }
            await self?.finished(result, plan: plan, id: id)
        }
    }

    private func finished(_ result: Result<String, Error>, plan: MeetingPlan, id: String) {
        guard phase == .transcribing, id == job else { return }
        job = nil
        work = nil
        switch result {
        case .failure(let error):
            issue = "Abschnitt \(part + 1) ist fehlgeschlagen. \(error.localizedDescription)"
            phase = .stopped
        case .success(let text):
            let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty {
                if !transcript.isEmpty { transcript += "\n\n" }
                transcript += "[\(Self.clock(part * MeetingAudio.secondsPerPart))] \(clean)"
                if highlights.count < 20 {
                    for item in MeetingHighlight.extract(clean) where !highlights.contains(item) {
                        highlights.append(item)
                        if highlights.count == 20 { break }
                    }
                }
            }
            audio.release(part)
            part += 1
            if part == count {
                if transcript.isEmpty { issue = "Es wurde keine Sprache erkannt." }
                phase = .complete
                if !plan.automaticText.isEmpty && !transcript.isEmpty { onTranscribed?(transcript, plan) }
            } else {
                sendNext(plan)
            }
        }
    }

    func cancelTranscription() {
        guard phase == .transcribing else { return }
        work?.cancel()
        work = nil
        if let job { _ = try? Core.call("cancel", ["id": job]) }
        job = nil
        phase = .stopped
        issue =
            local
            ? "Transkription abgebrochen." : "Abgebrochen. Bereits übertragener Ton lässt sich nicht zurückholen."
    }

    func accept(_ item: MeetingHighlight) {
        guard let index = highlights.firstIndex(of: item) else { return }
        highlights.remove(at: index)
        let field = item.decision ? \MeetingSession.decisions : \MeetingSession.tasks
        guard !self[keyPath: field].contains(item.sentence) else { return }
        self[keyPath: field] += (self[keyPath: field].isEmpty ? "" : "\n") + item.sentence
    }

    func accept(_ report: MeetingReport) {
        guard !active else { return }
        func add(_ list: [String], to current: String) -> String {
            let extra = MeetingReport.bullets(list.filter { !current.contains($0) })
            return [current, extra].filter { !$0.isEmpty }.joined(separator: "\n")
        }
        notes = add(report.points, to: notes)
        decisions = add(report.decisions, to: decisions)
        tasks = add(report.tasks, to: tasks)
        highlights.removeAll { decisions.contains($0.sentence) || tasks.contains($0.sentence) }
        analysis.clear()
    }

    var noteBody: String {
        [("Stichpunkte", notes), ("Entscheidungen", decisions), ("Aufgaben", tasks), ("Transkript", transcript)]
            .compactMap { heading, text in
                let content = text.trimmingCharacters(in: .whitespacesAndNewlines)
                return content.isEmpty ? nil : "\(heading)\n\(content)"
            }.joined(separator: "\n\n")
    }

    func saveNote(_ model: AppModel) {
        guard available(model), !active else { return }
        let text = noteBody
        guard !text.isEmpty else { return }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = "Meeting · \(Date.now.formatted(date: .abbreviated, time: .shortened))"
        do {
            var fields: Fields = ["title": name.isEmpty ? fallback : name, "text": text, "origin": "meeting"]
            if let sourceID, sourceID.range(of: #"^[A-Za-z0-9_.-]{1,128}$"#, options: .regularExpression) != nil {
                fields["sourceId"] = sourceID
            }
            try Core.call("saveNote", fields)
            discard()
            model.refreshAfterWrite(model.reloadNotes, message: "Meeting als Notiz gesichert.")
        } catch { issue = error.localizedDescription }
    }

    func discard() {
        disarm()
        automaticSource = nil
        suggestion = nil
        sourceID = nil
        analysis.clear()
        closeCapture()
        cancelTranscription()
        sourceName = nil
        consent = false
        audio = MeetingAudio()
        elapsed = 0
        part = 0
        transcript = ""
        highlights = []
        draftID = UUID()
        title = ""
        notes = ""
        tasks = ""
        decisions = ""
        issue = nil
        phase = .idle
    }
}

extension AppModel {
    var meetingHintsAllowed: Bool {
        prefs.detectsMeetings && !privateMode && !isLocked && !closing && !setupPending && startupError.isEmpty
    }

    func updateMeetingDetection() {
        if !meetingHintsAllowed {
            if meeting.armedFor != nil { meeting.removeSource() }
            meeting.suggestion = nil
            if meeting.automaticSource != nil { meeting.detected(nil, model: self) }
        }
        guard !isolated, meetingHintsAllowed, !settings.isEmpty else {
            meetingDetection.stop()
            overlay.dismissMeetingHint()
            return
        }
        meetingDetection.start(excluding: prefs.excluded, including: prefs.meetingApps) { [weak self] hint in
            guard let self else { return }
            if self.meeting.detected(hint, model: self) {
                self.overlay.dismissMeetingHint()
                self.navigate(.meetings)
                return
            }
            guard let hint, self.maySuggestMeeting(hint) else {
                self.overlay.dismissMeetingHint()
                return
            }
            self.overlay.suggestMeeting(hint) { [weak self] in self?.openMeetingSuggestion(hint) }
        }
    }

    func maySuggestMeeting(_ hint: MeetingHint) -> Bool {
        guard isolated || (NSApp.modalWindow == nil && !NSApp.windows.contains(where: { $0.attachedSheet != nil }))
        else { return false }
        return meetingHintsAllowed && meeting.available(self) && meeting.phase == .idle && !meeting.hasUnsavedContent
            && !prefs.excludes(hint.bundleID) && pending.isEmpty && reviewDraft == nil && !metering
            && !(mainVisible && selected == .meetings)
    }

    // A click opens preparation only. Source selection and capture consent are always manual.
    func openMeetingSuggestion(_ hint: MeetingHint) {
        guard maySuggestMeeting(hint) else { return }
        if meeting.armedFor == nil { meeting.removeSource() }
        meeting.suggestion = hint
        navigate(.meetings)
    }
}
