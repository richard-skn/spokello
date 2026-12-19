import AppKit

struct Draft: Identifiable {
    let id = UUID()
    var text: String
    let raw: String
    var message: String
    let allowsNote: Bool
    let recordID: String?
    let project: String?
    var expires: Date
    // A fresh (possibly private) dictation also has a record ID, even without history.
    var historyDate: Date?
    var sample = false
    var unconfirmed = false

    var retryHint: String? {
        unconfirmed ? "Einfügen nicht bestätigt. Prüfe, ob der Text schon im Feld steht." : nil
    }

    func candidate(expectedPID: pid_t? = nil) -> MacTextTarget? {
        MacTextTarget.capture(
            expectedPID: expectedPID, emptyOnly: sample, avoidingDuplicate: unconfirmed ? text : nil)
    }

    func expiry(keepingDays days: Int) -> Date {
        guard let historyDate, days >= 0 else { return expires }
        if days == 0 { return .distantPast }
        return min(expires, historyDate.addingTimeInterval(TimeInterval(days) * 86_400))
    }
}

enum DraftAction { case discard, copy, insert, saveNote, collapse, review }

extension AppModel {
    var canStartInsertionTest: Bool {
        granted && !busy && !isLocked && !closing && !keyBusy && !transformBusy && startupError.isEmpty
            && pending.isEmpty && reviewDraft == nil
    }

    func startInsertionTest() {
        refreshPermissions()
        guard canStartInsertionTest else { return }
        stopMeter()
        queueDraft("Whisperless-Test", allowsNote: false, sample: true)
    }

    func queueHistoryDraft(_ item: LocalItem) {
        queueDraft(item.text, sourceID: item.id, project: item.projectID, historyDate: item.time)
    }

    func queueDraft(
        _ text: String, raw: String = "", message: String = "", allowsNote: Bool = true,
        sourceID: String? = nil, project: String? = nil, historyDate: Date? = nil, destinationHint: String? = nil,
        sample: Bool = false, unconfirmed: Bool = false
    ) {
        guard !text.isEmpty, !isLocked else { return }
        var draft = Draft(
            text: text, raw: raw, message: message, allowsNote: allowsNote, recordID: sourceID,
            project: project, expires: Date().addingTimeInterval(TimeInterval(prefs.timeout)),
            historyDate: historyDate, sample: sample, unconfirmed: unconfirmed)
        draft.expires = draft.expiry(keepingDays: settings.int("historyDays"))
        guard draft.expires > Date() else { return }
        pending.insert(draft, at: 0)
        scheduleExpiry(draft.id, at: draft.expires)
        refreshMenu()
        presentDraft(destinationHint: destinationHint)
    }

    private func scheduleExpiry(_ id: UUID, at date: Date) {
        // Only the ID survives in the timer. A shorter deadline never extends the original one.
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, date.timeIntervalSinceNow)) { [weak self] in
            self?.forgetDraft(id)
        }
    }

    func limitHistoryDrafts(keepingDays days: Int) {
        guard days >= 0 else { return }
        for i in pending.indices.reversed() {
            let draft = pending[i]
            let expiry = draft.expiry(keepingDays: days)
            guard expiry < draft.expires else { continue }
            if expiry <= Date() {
                forgetDraft(draft.id)
                continue
            }
            pending[i].expires = expiry
            if reviewDraft?.id == draft.id { reviewDraft?.expires = expiry }
            if i == 0 && collapse != nil { offerDestination(pending[i]) }
            scheduleExpiry(draft.id, at: expiry)
        }
    }

    func forgetDraft(_ id: UUID) {
        if pending.first?.id == id {
            stopCandidate()
            if phase == .idle { overlay.hide() }
        }
        if reviewDraft?.id == id { reviewDraft = nil }
        pending.removeAll { $0.id == id }
        refreshMenu()
    }

    func stopCandidate() {
        if let candidateMonitor {
            NSEvent.removeMonitor(candidateMonitor)
            self.candidateMonitor = nil
        }
        collapse?.cancel()
        collapse = nil
        currentCandidate = nil
    }

    func presentDraft(_ id: UUID? = nil, destinationHint: String? = nil) {
        // A sheet owns its edits until the user returns, confirms, or the draft expires.
        guard !busy, !isLocked, !closing, reviewDraft == nil else { return }
        if let id {
            guard let i = pending.firstIndex(where: { $0.id == id }) else { return }
            let chosen = pending.remove(at: i)
            pending.insert(chosen, at: 0)
        }
        guard let draft = pending.first else { return }
        if draft.expires <= Date() {
            forgetDraft(draft.id)
            return
        }
        let draftID = draft.id
        stopCandidate()
        if !isolated {
            currentCandidate = draft.candidate()
            // Only while the small picker is open. Do not read application context.
            candidateMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    guard let self, self.candidateMonitor != nil, !self.busy,
                        let current = self.pending.first, current.id == draftID
                    else { return }
                    self.currentCandidate = current.candidate()
                    self.offerDestination(current)
                }
            }
        }
        offerDestination(draft, hint: destinationHint)
        scheduleCollapse(draftID)
    }

    private func offerDestination(_ draft: Draft, hint: String? = nil) {
        let needsAccess = !isolated && currentCandidate == nil && draft.message.isEmpty && !MacTextTarget.trusted
        let missing =
            draft.sample
            ? "Erlaube „Text einfügen“ unter „Berechtigungen“ und starte den Test erneut."
            : "Kopiere den Text oder erlaube „Text einfügen“ unter „Berechtigungen“."
        overlay.prompt(
            draft, app: currentCandidate?.appName,
            hint: needsAccess ? missing : hint)
    }

    // A late write failure may arrive after the previous timer fired while busy.
    private func scheduleCollapse(_ id: UUID) {
        collapse?.cancel()
        let timer = DispatchWorkItem { [weak self] in
            guard let self, self.pending.first?.id == id, !self.busy else { return }
            self.stopCandidate()
            self.overlay.hide()
        }
        collapse = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + 14, execute: timer)
    }

    func replaceDraft(_ id: UUID, with text: String, chooseTarget: Bool = true) {
        guard !isLocked, !closing, reviewDraft?.id == id, let i = pending.firstIndex(where: { $0.id == id })
        else { return }
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            pending[i].text = text
        } else if chooseTarget {
            return
        }
        reviewDraft = nil
        // Going back keeps edits, without acknowledging a warning or extending the deadline.
        guard chooseTarget else { return }
        pending[i].message = ""
        presentDraft(id)
    }

    func saveDictatedNote(_ text: String, sourceID: String?, project: String?) throws {
        var data: Fields = ["text": text, "origin": "dictation"]
        if let sourceID { data["sourceId"] = sourceID }
        if let project, projects.contains(where: { $0.id == project }) { data["projectId"] = project }
        try Core.call("saveNote", data)
    }

    func writeOnce(
        _ text: String, to target: MacTextTarget, confirmed: Bool, completion: @escaping (String?) -> Void
    ) {
        guard !busy, !isLocked, !closing else { return }
        do {
            try target.insert(text, confirmed: confirmed) { read in
                self.checkChatWrite(read, completion: completion)
            }
            if insertionCheck == nil { completion(nil) }
        } catch { completion(error.localizedDescription) }
    }

    func checkChatWrite(_ read: @escaping () -> Bool, completion: @escaping (String?) -> Void) {
        let start = ContinuousClock.now
        insertionCheck = Task { @MainActor [weak self] in
            // Most editors update within a frame. Keep the two later checks for
            // slower accessibility trees, measured from the original write.
            for delay in [16, 55, 165] {
                do { try await Task.sleep(until: start + .milliseconds(delay), clock: .continuous) } catch { return }
                guard let self, !Task.isCancelled, !self.isLocked, !self.closing else { return }
                if read() {
                    self.insertionCheck = nil
                    completion(nil)
                    return
                }
            }
            self?.insertionCheck = nil
            completion("ChatGPT hat das Einfügen nicht bestätigt. Sieh kurz nach, bevor du den Text erneut einfügst.")
        }
    }

    func draftAction(_ action: DraftAction) {
        guard !isLocked, !closing, !busy, reviewDraft == nil, let draft = pending.first else { return }
        if draft.expires <= Date() {
            forgetDraft(draft.id)
            return
        }
        if draft.sample && ![.collapse, .discard, .insert].contains(action) { return }
        if !draft.message.isEmpty && [.copy, .insert, .saveNote].contains(action) {
            draftAction(.review)
            return
        }
        switch action {
        case .collapse:
            stopCandidate()
            overlay.hide()
        case .review:
            stopCandidate()
            overlay.hide()
            reviewDraft = draft
            showApp()
        case .discard: forgetDraft(draft.id)
        case .copy:
            let board = NSPasteboard.general
            board.clearContents()
            if board.setString(draft.text, forType: .string) {
                forgetDraft(draft.id)
                report("Text kopiert.")
            } else {
                overlay.prompt(draft, app: nil, hint: "Kopieren war nicht möglich.")
            }
        case .saveNote:
            guard draft.allowsNote else { return }
            do {
                try saveDictatedNote(draft.text, sourceID: draft.recordID, project: draft.project)
                forgetDraft(draft.id)
                refresh()
                report("Notiz gesichert.")
            } catch {
                overlay.prompt(draft, app: nil, hint: error.localizedDescription)
            }
        case .insert:
            guard !draft.sample || granted else {
                forgetDraft(draft.id)
                return
            }
            guard let target = currentCandidate, target.isCurrent() else {
                currentCandidate = isolated ? nil : draft.candidate()
                offerDestination(draft, hint: draft.sample ? nil : "Das Ziel hat sich geändert.")
                return
            }
            writeOnce(draft.text, to: target, confirmed: true) { [weak self] error in
                guard let self, self.pending.first?.id == draft.id else { return }
                if let error {
                    self.currentCandidate = nil
                    if target.attempted { self.pending[0].unconfirmed = true }
                    self.offerDestination(self.pending[0], hint: error)
                    self.scheduleCollapse(draft.id)
                } else {
                    // An explicitly reselected field may belong to a different project.
                    self.forgetDraft(draft.id)
                    if draft.sample {
                        self.report("Testtext in \(target.appName) eingefügt. Du kannst ihn jetzt entfernen.")
                    }
                }
            }
        }
    }
}
