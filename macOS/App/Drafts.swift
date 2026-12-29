import AppKit

struct Draft: Identifiable {
    let id = UUID()
    var text: String
    let raw: String
    var message: String
    let allowsNote: Bool
    let recordID: String?
    let project: String?
    let expires: Date
    var sample = false
    var unconfirmed = false
    var menuOnly = false
    var destinationHint: String?
    var needsTerminalReview = false
    var allowClipboard = false
    var joinWords = false

    var retryHint: String? {
        unconfirmed ? tr("Einfügen nicht bestätigt. Prüfe, ob der Text schon im Feld steht.") : nil
    }

    // Moving the same draft back to an editor must not change its text or add a warning there.
    var terminalProposal: Draft {
        guard needsTerminalReview, message.isEmpty else { return self }
        var proposal = self
        proposal.message = tr("Prüfe den bearbeiteten Text vor dem Einfügen ins Terminal.")
        return proposal
    }

    var canOfferTerminal: Bool {
        guard allowClipboard, !sample, !unconfirmed, message.isEmpty else { return false }
        return TerminalTarget.allows(text) || (needsTerminalReview && TerminalTarget.allows(raw))
    }

    var terminalText: String? {
        !needsTerminalReview && canOfferTerminal ? text : nil
    }

    func candidate(expectedPID: pid_t? = nil, allowMenuPaste: Bool = false) -> MacTextTarget? {
        MacTextTarget.capture(
            expectedPID: expectedPID, emptyOnly: sample, avoidingDuplicate: unconfirmed ? text : nil,
            allowMenuPaste: allowClipboard && allowMenuPaste, allowIncomplete: !sample && !unconfirmed)
    }
}

enum DraftAction { case discard, copy, insert, saveNote, collapse, review }

extension AppModel {
    func allowsMenuPaste(in bundle: String?) -> Bool {
        guard let bundle else { return false }
        return prefs.chatMenuPaste && !privateMode && !prefs.excludes(bundle) && TargetPolicy.allowedApp(bundle)
    }

    var canStartInsertionTest: Bool {
        granted && !busy && !isLocked && !closing && !keyBusy && !transformBusy && startupError.isEmpty
            && pending.isEmpty && reviewDraft == nil
    }

    func startInsertionTest() {
        refreshPermissions()
        guard canStartInsertionTest else { return }
        stopMeter()
        queueDraft(tr("Spokello-Test"), allowsNote: false, sample: true)
    }

    func queueDraft(
        _ text: String, raw: String = "", message: String = "", allowsNote: Bool = true,
        sourceID: String? = nil, project: String? = nil, destinationHint: String? = nil,
        sample: Bool = false, unconfirmed: Bool = false, menuOnly: Bool = false, standard: Bool = false,
        allowClipboard: Bool? = nil, joinWords: Bool = false
    ) {
        guard !text.isEmpty, !isLocked else { return }
        let draft = Draft(
            text: text, raw: raw, message: message, allowsNote: allowsNote, recordID: sourceID,
            project: project, expires: Date().addingTimeInterval(TimeInterval(prefs.timeout)),
            sample: sample, unconfirmed: unconfirmed,
            menuOnly: menuOnly, destinationHint: destinationHint,
            needsTerminalReview: standard && !raw.utf8.elementsEqual(text.utf8),
            allowClipboard: sample || (allowClipboard ?? safeForTemporaryPaste(text)), joinWords: joinWords)
        pending.insert(draft, at: 0)
        // Silent recoveries must never displace a draft the user explicitly opened.
        if menuOnly, pending.lazy.filter(\.menuOnly).count > 5, let oldest = pending.lastIndex(where: \.menuOnly) {
            pending.remove(at: oldest)
        }
        let id = draft.id
        // The timer retains only the ID, never the text.
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, draft.expires.timeIntervalSinceNow)) { [weak self] in
            self?.forgetDraft(id)
        }
        refreshMenu()
        if !menuOnly { presentDraft() }
    }

    func forgetDraft(_ id: UUID) {
        if pending.first?.id == id {
            stopCandidate()
            overlay.dismissDraftPrompt()
        }
        if reviewDraft?.id == id { reviewDraft = nil }
        pending.removeAll { $0.id == id }
        refreshMenu()
    }

    func stopCandidate() {
        pendingTargetRead?.cancel()
        pendingTargetRead = nil
        if let candidateMonitor {
            NSEvent.removeMonitor(candidateMonitor)
            self.candidateMonitor = nil
        }
        collapse?.cancel()
        collapse = nil
        currentCandidate = nil
        terminalCandidate = nil
    }

    private func selectCandidate(_ draft: Draft) {
        currentCandidate = nil
        terminalCandidate = nil
        guard !isolated, !isLocked, !closing, draft.message.isEmpty,
            let app = NSWorkspace.shared.frontmostApplication, let bundle = app.bundleIdentifier
        else { return }
        let pid = app.processIdentifier
        if !prefs.excludes(bundle) { MacTextTarget.prepareEditor(in: app) }
        currentCandidate = draft.candidate(expectedPID: pid, allowMenuPaste: allowsMenuPaste(in: bundle))
        guard currentCandidate == nil, prefs.chatMenuPaste, !privateMode,
            !prefs.excludes(bundle), draft.canOfferTerminal
        else { return }
        terminalCandidate = TerminalTarget.capture(expectedPID: pid)
    }

    func presentDraft(_ id: UUID? = nil) {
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
        if draft.menuOnly { pending[0].menuOnly = false }
        if draft.destinationHint != nil { pending[0].destinationHint = nil }
        stopCandidate()
        if !isolated {
            selectCandidate(draft)
            candidateMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
                self?.refreshOpenDestination()
            }
        }
        offerDestination(draft, hint: draft.destinationHint)
        scheduleCollapse(draftID)
    }

    // Coalesce a click and the activation it caused. Cmd-Tab can change the
    // destination without a mouse event. A draft always needs a fresh confirmation.
    func refreshOpenDestination() {
        guard !isolated, !busy, !isLocked, !closing, collapse != nil, reviewDraft == nil,
            let draft = pending.first, draft.message.isEmpty
        else { return }
        pendingTargetRead?.cancel()
        let id = draft.id
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.collapse != nil, !self.busy, !self.isLocked, !self.closing,
                let current = self.pending.first, current.id == id, current.expires > Date()
            else { return }
            self.pendingTargetRead = nil
            self.selectCandidate(current)
            self.offerDestination(current)
        }
        pendingTargetRead = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: work)
    }

    private func offerDestination(_ draft: Draft, hint: String? = nil) {
        if let terminalCandidate {
            let proposal = draft.terminalProposal
            overlay.prompt(
                proposal, app: terminalCandidate.appName,
                hint:
                    proposal.message.isEmpty
                    ? tr(
                        "Eine Zeile über die Zwischenablage einsetzen. Prüfe den Text vor dem Ausführen. Spokello drückt keine Eingabetaste."
                    )
                    : proposal.message
            )
            return
        }
        let needsAccess = !isolated && currentCandidate == nil && draft.message.isEmpty && !MacTextTarget.trusted
        let missing =
            draft.sample
            ? tr("Wähle „Diktat einrichten“ unter „Allgemein“ und starte den Test erneut.")
            : tr("Kopiere den Text oder wähle „Diktat einrichten“ unter „Allgemein“.")
        let menuHint =
            currentCandidate?.needsMenuConfirmation == true
            ? tr("Verwendet bei Bedarf kurz die Zwischenablage. Andere Apps können den Text mitlesen.") : nil
        overlay.prompt(
            draft, app: currentCandidate?.appName,
            hint: hint ?? (needsAccess ? missing : menuHint ?? missingFieldHint(draft)))
    }

    private func missingFieldHint(_ draft: Draft) -> String? {
        guard !isolated, currentCandidate == nil, !draft.unconfirmed, draft.message.isEmpty,
            let app = NSWorkspace.shared.frontmostApplication, let bundle = app.bundleIdentifier
        else { return nil }
        if TargetPolicy.chatApp(bundle) {
            let name = app.localizedName ?? tr("Die Chat-App")
            return draft.sample
                ? tr("{0} ist aktiv. Klicke in ein leeres Nachrichtenfeld und bestätige den Test hier.", name)
                : tr("{0} ist aktiv. Klicke ins Nachrichtenfeld und bestätige hier.", name)
        }
        guard TerminalTarget.supports(bundle) else { return nil }
        if draft.sample { return tr("Wähle für den Test ein leeres Textfeld außerhalb des Terminals.") }
        if !TerminalTarget.allows(draft.text) {
            return
                tr(
                    "Ins Terminal lässt sich nur eine kurze Zeile ohne Steuerzeichen einsetzen. Wähle ein anderes Textfeld."
                )
        }
        return tr("Die Terminaleingabe ist nicht verfügbar. Wähle ein anderes Textfeld oder kopiere den Text.")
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

    private func safeForTemporaryPaste(_ text: String) -> Bool {
        (try? Core.call("containsSensitiveText", ["text": text]) as? Bool) == false
    }

    func replaceDraft(_ id: UUID, with text: String, chooseTarget: Bool = true) {
        guard !isLocked, !closing, reviewDraft?.id == id, let i = pending.firstIndex(where: { $0.id == id })
        else { return }
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if !pending[i].text.utf8.elementsEqual(text.utf8) {
                pending[i].allowClipboard = pending[i].allowClipboard && safeForTemporaryPaste(text)
                pending[i].text = text
            }
        } else if chooseTarget {
            return
        }
        reviewDraft = nil
        // Going back keeps edits, without acknowledging a warning or extending the deadline.
        guard chooseTarget else { return }
        pending[i].message = ""
        pending[i].needsTerminalReview = false
        presentDraft(id)
    }

    func saveDictatedNote(_ text: String, sourceID: String?, project: String?) throws {
        var data: Fields = ["text": text, "origin": "dictation"]
        if let sourceID { data["sourceId"] = sourceID }
        if let project, projects.contains(where: { $0.id == project }) { data["projectId"] = project }
        try Core.call("saveNote", data)
    }

    func writeOnce(
        _ text: String, to target: MacTextTarget, confirmed: Bool, allowClipboard: Bool = false,
        joinWords: Bool = false,
        completion: @escaping (String?) -> Void
    ) {
        guard !busy, !isLocked, !closing else { return }
        let paste = allowClipboard && allowsMenuPaste(in: target.bundleID)
        func write(restore: (() -> Void)? = nil) {
            func finish(_ error: String?) {
                restore?()
                completion(error)
            }
            do {
                try target.insert(
                    text, confirmed: confirmed, allowMenuPaste: paste, joinWords: joinWords,
                    requireForeground: restore != nil
                ) { read in
                    self.checkInsertion(read) { error in
                        if error == nil { target.didVerify() }
                        finish(error)
                    }
                }
                if insertionCheck == nil { finish(nil) }
            } catch { finish(error.spokelloMessage) }
        }
        guard !confirmed, paste, target.needsWindowPaste else {
            write()
            return
        }
        let input = EditorInput()
        insertionCheck = Task { @MainActor in
            let restore = await target.prepareWindowPaste(input: input)
            guard !Task.isCancelled, !isLocked, !closing else { return }
            insertionCheck = nil
            guard let restore, allowsMenuPaste(in: target.bundleID) else {
                restore?()
                overlay.finishProcessing()
                completion(tr("Wähle das gewünschte Eingabefeld und bestätige das Einfügen."))
                refreshMenu()
                return
            }
            write(restore: restore)
            if let check = insertionCheck {
                await check.value
            } else {
                overlay.finishProcessing()
                refreshMenu()
            }
        }
    }

    func checkInsertion(_ read: @escaping () -> Bool, completion: @escaping (String?) -> Void) {
        let start = ContinuousClock.now
        let limit = start + .milliseconds(950)
        let (responses, sender) = AsyncStream<Void>.makeStream()
        insertionCheck = Task { @MainActor [weak self] in
            guard !Task.isCancelled, self?.isLocked == false, self?.closing == false else { return }
            // A slow AX response must not stall the menu, Escape or the wave.
            // Use a single reader. Never enqueue more reads behind a blocked one.
            let worker = Task.detached(priority: .userInitiated) {
                defer { sender.finish() }
                // Some editors publish the new value after half a second. Only read again.
                for delay in [0, 20, 50, 90, 140, 230, 360, 510, 640, 810] {
                    let instant = start + .milliseconds(delay)
                    if delay != 0 {
                        if ContinuousClock.now >= instant { continue }
                        do { try await Task.sleep(until: instant, clock: .continuous) } catch { return }
                    }
                    // The target checks input itself, scoped to the original application.
                    guard !Task.isCancelled, ContinuousClock.now < limit else { return }
                    if read() {
                        if !Task.isCancelled, ContinuousClock.now < limit { sender.yield(()) }
                        return
                    }
                }
            }
            let timeout = Task {
                do { try await Task.sleep(until: limit, clock: .continuous) } catch { return }
                sender.finish()
            }
            var confirmed = false
            for await _ in responses { confirmed = true; break }
            timeout.cancel()
            worker.cancel()
            guard let self, !Task.isCancelled, !self.isLocked, !self.closing else { return }
            self.insertionCheck = nil
            self.overlay.finishProcessing()
            completion(confirmed ? nil : tr("Einfügen nicht bestätigt. Prüfe das Feld, bevor du den Text erneut einfügst."))
            self.refreshMenu()
        }
    }

    func draftAction(_ action: DraftAction) {
        guard !isLocked, !closing, !busy, reviewDraft == nil, let pendingDraft = pending.first else { return }
        let draft = terminalCandidate == nil ? pendingDraft : pendingDraft.terminalProposal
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
            if isolated {
                copy(draft.text)
                return
            }
            let board = NSPasteboard.general
            board.clearContents()
            if board.setString(draft.text, forType: .string) {
                forgetDraft(draft.id)
                report(tr("Text kopiert."))
            } else {
                overlay.prompt(draft, app: nil, hint: tr("Kopieren war nicht möglich."))
            }
        case .saveNote:
            guard draft.allowsNote else { return }
            do {
                try saveDictatedNote(draft.text, sourceID: draft.recordID, project: draft.project)
                recordDelivery(draft.recordID, "manualNote")
                forgetDraft(draft.id)
                refresh()
                report(tr("Notiz gesichert."))
            } catch {
                overlay.prompt(draft, app: nil, hint: error.spokelloMessage)
            }
        case .insert:
            guard !draft.sample || granted else {
                forgetDraft(draft.id)
                return
            }
            if let terminal = terminalCandidate {
                terminalCandidate = nil
                guard !isolated, let text = draft.terminalText, !privateMode, prefs.chatMenuPaste,
                    let bundle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
                    !prefs.excludes(bundle), terminal.isCurrent()
                else {
                    offerDestination(draft, hint: tr("Das Ziel hat sich geändert."))
                    return
                }
                do {
                    try terminal.insert(text)
                    // The menu accepted the action, but the terminal cannot confirm its contents.
                    recordDelivery(draft.recordID, "manualUncertain")
                    forgetDraft(draft.id)
                } catch {
                    if terminal.attempted {
                        pending[0].unconfirmed = true
                        recordDelivery(draft.recordID, "manualUncertain")
                    }
                    offerDestination(pending[0], hint: error.spokelloMessage)
                    scheduleCollapse(draft.id)
                }
                return
            }
            guard let target = currentCandidate, target.isCurrent() else {
                selectCandidate(draft)
                offerDestination(draft, hint: draft.sample ? nil : tr("Das Ziel hat sich geändert."))
                return
            }
            writeOnce(
                draft.text, to: target, confirmed: true, allowClipboard: draft.allowClipboard, joinWords: draft.joinWords
            ) { [weak self] error in
                guard let self else { return }
                if error == nil {
                    self.recordDelivery(draft.recordID, "manual")
                } else if target.attempted {
                    self.recordDelivery(draft.recordID, "manualUncertain")
                }
                guard self.pending.first?.id == draft.id else { return }
                if let error {
                    self.currentCandidate = nil
                    if target.attempted { self.pending[0].unconfirmed = true }
                    self.offerDestination(self.pending[0], hint: error)
                    self.scheduleCollapse(draft.id)
                } else {
                    // An explicitly reselected field may belong to a different project.
                    self.forgetDraft(draft.id)
                    if draft.sample {
                        self.report(tr("Testtext in {0} eingefügt. Du kannst ihn jetzt entfernen.", target.appName))
                    }
                }
            }
        }
    }
}
