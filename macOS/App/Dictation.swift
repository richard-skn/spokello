import AVFoundation
import AppKit

/// A fresh job for every attempt. Retrying saved audio preserves the original record ID.
final class Taking {
    let job = UUID().uuidString
    let queue = DispatchQueue(label: "app.whisperless.take", qos: .userInitiated)
    let shortcut: Shortcut
    let initialTarget: MacTextTarget?
    private(set) var target: MacTextTarget?
    private var lastField: MacTextTarget?
    let noteCaret: NoteCaret?
    let stillMissing: (() -> Bool)?
    let project: String?
    let probe: Bool
    let live: Bool
    let retry: Bool
    let copyRequested: Bool
    let destination: Destination
    var started = false
    var ending = false
    private(set) var destinationChanged = false
    private(set) var contextInFlight = false
    var indication: OverlayDestination = .undetermined
    var displayedPID: pid_t?
    var pinnedPID: pid_t?
    var focusTimer: Timer?
    var focusRead: Task<Void, Never>?

    var followsFocus: Bool { !probe && !retry && destination != .note && noteCaret == nil }
    var needsConfirmation: Bool {
        guard let target, !target.requiresConfirmation else { return true }
        // A newly focused field may have auto-selected its entire contents.
        return target !== initialTarget && (target.hasSelection || contextInFlight)
    }

    func stopTracking() {
        focusTimer?.invalidate()
        focusTimer = nil
        focusRead?.cancel()
        focusRead = nil
    }

    func changedDestination() {
        guard !destinationChanged else { return }
        destinationChanged = true
        let cleared = try? Core.call("targetChanged", ["id": job]) as? Bool
        contextInFlight = cleared != true && (initialTarget?.context.isEmpty == false || project != nil)
    }

    func follow(_ current: MacTextTarget?) {
        guard followsFocus, target !== current else { return }
        if initialTarget.map({ current?.sameRecipient(as: $0) == true }) != true {
            changedDestination()
        }
        guard let current else {
            target = nil
            return
        }
        // A recycled editor must not silently authorise a new recipient or
        // replace a draft modified since the last deliberate focus change.
        if let prior = [initialTarget, lastField].compactMap({ $0 }).first(where: { $0.sameField(as: current) }) {
            target = prior.sameRecipient(as: current) ? prior : nil
        } else {
            target = current
            lastField = current
        }
    }

    deinit { stopTracking() }

    init(
        key: Shortcut, target: MacTextTarget?, project: String?, probe: Bool,
        live: Bool, retry: Bool, copyRequested: Bool = false, noteCaret: NoteCaret? = nil,
        stillMissing: (() -> Bool)? = nil
    ) {
        shortcut = key
        initialTarget = target
        self.target = target
        self.noteCaret = noteCaret
        self.stillMissing = stillMissing
        self.project = project
        self.probe = probe
        self.live = live
        self.retry = retry
        self.copyRequested = copyRequested
        destination = (probe || retry) ? .ask : key.destination
        if probe { indication = .probe }
        if !probe && !retry && (destination == .note || noteCaret != nil) { indication = .note }
    }
}

extension AppModel {
    private func prepareEditor(_ app: NSRunningApplication) {
        if !isolated && !prefs.excludes(app.bundleIdentifier) { MacTextTarget.prepareEditor(in: app) }
    }

    func applicationActivated() {
        if active == nil {
            refreshOpenDestination()
            return
        }
        guard let take = active, !isLocked, !closing, !take.probe, !take.retry, take.destination != .note else {
            return
        }
        if take.noteCaret != nil {
            take.changedDestination()
            take.indication = .undetermined
            overlay.retarget(take.indication)
        } else {
            readFocus(take)
        }
    }

    func trackDestination(_ take: Taking, originPID: pid_t? = nil, expectedPID: pid_t? = nil) {
        guard take.followsFocus, !isolated || expectedPID != nil, active === take else { return }
        take.pinnedPID = expectedPID
        let foreground = NSWorkspace.shared.frontmostApplication
        // Opening a recording can take long enough for a second app to become active.
        // Invalidate its predecessor's context before the live connection can be queued.
        if !isolated && originPID != foreground?.processIdentifier {
            take.changedDestination()
            take.follow(nil)
        }
        if take.destinationChanged, let foreground { prepareEditor(foreground) }
        showDestination(take, app: foreground)
        let job = take.job
        let timer = Timer(timeInterval: 0.22, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let take = self.active, take.job == job else { return }
                self.readFocus(take)
            }
        }
        timer.tolerance = 0.04
        take.focusTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func showDestination(_ take: Taking, app: NSRunningApplication?) {
        if take.shortcut.mode == "standard", take.displayedPID != app?.processIdentifier {
            let profile = prefs.writingProfile(in: app?.bundleIdentifier, privateMode: privateMode)
            _ = try? Core.call("targetStyle", ["id": take.job, "profile": profile])
        }
        take.displayedPID = app?.processIdentifier
        if take.destinationChanged { lastContext = nil }
        guard prefs.showLevels else { return }
        if let app, app.processIdentifier != getpid(), let icon = app.icon {
            let name = app.localizedName ?? app.bundleIdentifier ?? "App"
            if let target = take.target, !take.needsConfirmation, target.frontmostApp != nil {
                let bounds = NSScreen.screens.count > 1 ? target.windowBounds : nil
                take.indication = .application(icon: icon, name: name, window: bounds)
            } else {
                take.indication = .frontmost(icon: icon, name: name)
            }
        } else {
            take.indication = .undetermined
        }
        if take.started || phase == .processing { overlay.retarget(take.indication) }
    }

    // One background read at a time. Activation is reported immediately, the
    // timer also covers keyboard focus changes inside the same application.
    private func readFocus(_ take: Taking) {
        guard active === take, take.focusTimer != nil, !isLocked, !closing,
            let app = NSWorkspace.shared.frontmostApplication
        else { return }
        let pid = app.processIdentifier
        guard take.pinnedPID == nil || take.pinnedPID == pid else { return }
        if take.displayedPID != pid {
            prepareEditor(app)
            take.focusRead?.cancel()
            take.focusRead = nil
            take.changedDestination()
            take.follow(nil)
            showDestination(take, app: app)
        }
        guard take.focusRead == nil, pid != getpid() else { return }
        let previous = take.target
        let job = take.job
        let menu = allowsChatPaste(in: app.bundleIdentifier)
        take.focusRead = Task.detached(priority: .utility) { [weak self] in
            guard !Task.isCancelled else { return }
            let current = MacTextTarget.following(previous, expectedPID: pid, chatMenuPaste: menu)
            await self?.acceptFocus(current, job: job, pid: pid)
        }
    }

    private func acceptFocus(_ current: MacTextTarget?, job: String, pid: pid_t) {
        guard !Task.isCancelled, let take = active, take.job == job, !isLocked, !closing else { return }
        take.focusRead = nil
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier == pid, take.target !== current
        else { return }
        let previous = take.target
        take.follow(current)
        if take.target !== previous { showDestination(take, app: app) }
    }

    private func finalFocus(_ take: Taking) {
        guard take.followsFocus, !isolated || take.pinnedPID != nil else { return }
        take.focusRead?.cancel()
        take.focusRead = nil
        let previous = take.target
        let app = NSWorkspace.shared.frontmostApplication
        let pid = app?.processIdentifier
        if take.displayedPID != pid {
            take.changedDestination()
            if let app { prepareEditor(app) }
        }
        if let pid, take.pinnedPID == nil || take.pinnedPID == pid {
            take.follow(
                MacTextTarget.following(
                    take.target, expectedPID: pid, chatMenuPaste: allowsChatPaste(in: app?.bundleIdentifier)))
        } else {
            take.follow(nil)
        }
        if take.focusTimer != nil, take.target !== previous || take.displayedPID != pid {
            showDestination(take, app: app)
        }
        if take.destinationChanged { lastContext = nil }
    }

    var activeNoteCaret: NoteCaret? {
        guard mainVisible, !setup, !privateMode, !isLocked, selected == .notes else { return nil }
        return noteSession.caret
    }

    func startTaking(key: Shortcut, test: Bool, retry: LocalItem? = nil) {
        guard !busy, !closing, !isLocked, !isolated else { return }
        if test {
            probeError = ""
            probeResults = []
        }
        guard retry != nil || (test ? showsProbe : (prefs.complete && !setup)) else {
            resetRecordingKeys()
            return
        }
        let needsField = !test && retry == nil && key.destination != .note
        let caret = needsField ? activeNoteCaret : nil
        let use: SpeechUse = !test && retry == nil && (key.destination == .note || caret != nil) ? .note : .dictation
        let route = prefs.forUse(use)
        let correction = correctionModel(for: use)
        if !speechReady(for: use) || keyBusy {
            resetRecordingKeys()
            if !keyBusy {
                if setup {
                    goToStep(2)
                    showApp()
                } else {
                    navigate(.account)
                }
                report(
                    route.isLocal
                        ? "Wähle für \(use.title) ein geladenes Modell unter „Audio & Sprache“."
                        : "Für \(use.title) fehlt der Schlüssel für \(route.providerName).", error: true,
                    probe: test)
            }
            return
        }
        if retry == nil && MacMicrophone.permission != .authorized {
            resetRecordingKeys()
            if setup {
                goToStep(1)
                showApp()
            } else {
                navigate(.audio)
            }
            report("Erlaube zuerst den Mikrofonzugriff und drücke dann dein Kürzel erneut.", error: true, probe: test)
            return
        }
        if pending.lazy.filter({ !$0.menuOnly }).count >= 5 && !test {
            resetRecordingKeys()
            if reviewDraft != nil { showApp() } else { presentDraft() }
            return
        }
        stopPlayback()
        stopMeter()
        stopCandidate()
        observing?.stopObserving()
        observing = nil
        overlay.hide()
        notice = nil
        preview = ""
        let external = needsField && caret == nil
        // App exceptions apply even to the dedicated note key. Only a field target needs AX.
        let origin = !test && retry == nil ? NSWorkspace.shared.frontmostApplication : nil
        let readContext =
            external && correction != nil && key.mode != "raw" && prefs.useContext
            && !prefs.excludes(origin?.bundleIdentifier)
            && !privateMode
        let live = route.liveEnabled && retry == nil

        do {
            if retry == nil {
                // Start collecting immediately. AX target validation may take a few milliseconds.
                try microphone.start(uid: prefs.microphone.isEmpty ? nil : prefs.microphone)
            }
            let target = (external ? origin : nil).flatMap { app in
                prepareEditor(app)
                return MacTextTarget.capture(
                    contextLimit: readContext ? 960 : 0, excludedApps: Set(prefs.excluded),
                    expectedPID: app.processIdentifier, chatMenuPaste: allowsChatPaste(in: app.bundleIdentifier))
            }
            let bundle = target?.bundleID ?? origin?.bundleIdentifier
            let switched =
                !test && retry == nil
                && NSWorkspace.shared.frontmostApplication?.processIdentifier != origin?.processIdentifier
            let excluded = switched || prefs.excludes(bundle) || (!test && retry == nil && bundle == nil)
            let permit = readContext && !excluded
            let identity = permit ? target?.windowIdentity : nil
            let projectID: String?
            if let retry {
                projectID = retry.projectID
            } else if test || excluded {
                projectID = nil
            } else if let caret {
                projectID = caret.project
            } else {
                projectID = nextProject ?? identity.flatMap { projectLinks[$0] }
            }
            var stillMissing: (() -> Bool)?
            if external, key.destination == .fallbackNote, target == nil, !switched, !privateMode,
                let pid = origin?.processIdentifier, let missing = MissingTarget.capture(expectedPID: pid)
            {
                stillMissing = missing.isCurrent
            }
            let take = Taking(
                key: key, target: target, project: projectID, probe: test, live: live, retry: retry != nil,
                copyRequested: prefs.copyDictations && !privateMode, noteCaret: caret, stillMissing: stillMissing)
            // A fallback note needs a second focus check after transcription, on the main thread.
            let note = !test && retry == nil && key.destination == .note
            var data: Fields = [
                "id": retry?.id ?? take.job, "job": take.job, "mode": key.mode,
                "model": live ? SpeechCatalog.liveModel : route.batchModel,
                "textModel": correction ?? "", "textProvider": correction.map(SpeechCatalog.provider) ?? "",
                "languages": route.recognitionLanguages, "live": live,
                "useDictionary": false,
                "learn": false, "test": test, "note": note, "automatic": key.destination == .fallbackNote,
                "retry": retry != nil,
                "originalOnWarning": !prefs.reviewCorrections && (key.mode == "standard" || (!test && retry == nil)),
                "allowOpenAIText": correction.map(SpeechCatalog.provider) == "openai",
                "skipRewrite": correction == nil,
                "profile": prefs.writingProfile(in: external ? bundle : nil, privateMode: privateMode),
            ]
            if live { data["liveDelay"] = route.liveTempo.rawValue }
            if let projectID { data["projectId"] = projectID }
            if let target, !excluded {
                data["sourceApp"] = target.appName
                if permit { data["excerpt"] = target.context }
            }
            try Core.call("begin", data)
            active = take
            if !test && retry == nil {
                nextProject = nil
                lastContext = identity.map { ($0, target?.appName ?? "App") }
            }
            shortcuts.setEscapeEnabled(true, for: key.id)
            phase = .listening
            if switched { take.changedDestination() }
            trackDestination(take, originPID: origin?.processIdentifier)
            refreshMenu()

            if retry != nil {
                finishTaking()
                return
            }

            if live {
                let job = take.job
                take.queue.async { [weak self] in
                    do { try Core.call("connect", ["id": job]) } catch {
                        let message = error.localizedDescription
                        DispatchQueue.main.async {
                            guard let self, self.active?.job == job else { return }
                            // The core retains this failure. Drain usable PCM without retrying the request.
                            self.finishTaking(startFailure: message)
                        }
                    }
                }
                if test { followLivePreview(job) }
            }
            let limit = DispatchWorkItem { [weak self, weak take] in
                if let self, let take, self.active === take { self.finishTaking() }
            }
            timeLimit = limit
            DispatchQueue.main.asyncAfter(deadline: .now() + 480, execute: limit)
        } catch {
            microphone.cancel()
            resetRecordingKeys()
            showError(error, probe: test)
        }
    }

    private func followLivePreview(_ job: String) {
        partialTimer?.invalidate()
        partialTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.active?.job == job, self.phase == .listening else { return }
                if let value = try? Core.call("partial", ["id": job]) as? String, self.preview != value {
                    self.preview = value
                }
            }
        }
    }

    func received(_ level: Float) {
        if metering || active?.probe == true { levels.value = level }
        guard let take = active, phase == .listening, !take.ending, prefs.showLevels else { return }
        if !take.started {
            take.started = true
            overlay.listen(destination: take.indication)
        }
        overlay.level(level)
    }

    func received(_ data: Data) {
        guard let take = active, phase == .listening else { return }
        let result = Core.append(data, to: take.job)
        if result != 0 && !take.ending {
            DispatchQueue.main.async { [weak self, weak take] in
                guard let self, let take, self.active === take else { return }
                self.finishTaking()
            }
        }
    }

    func finishTaking(startFailure: String? = nil) {
        guard let take = active, phase == .listening, !take.ending else { return }
        if take.probe && !showsProbe {
            cancelListeningProbe()
            return
        }
        let released = DispatchTime.now().uptimeNanoseconds
        take.ending = true
        timeLimit?.cancel()
        timeLimit = nil
        partialTimer?.invalidate()
        partialTimer = nil
        if !take.retry {
            do { try microphone.stop() } catch {
                audioError(startFailure ?? error.localizedDescription)
                return
            }
        }
        levels.value = 0
        phase = .processing
        // Recheck a context-bearing request before the first batch upload.
        if take.followsFocus
            && ((!take.destinationChanged && (take.initialTarget?.context.isEmpty == false || take.project != nil))
                || (take.shortcut.mode == "standard"
                    && take.displayedPID != NSWorkspace.shared.frontmostApplication?.processIdentifier))
        {
            finalFocus(take)
        }
        // The last PCM packet is in Rust. Start work before looking up the app icon or redrawing the menu.
        let job = take.job
        take.queue.async { [weak self] in
            let result = Result { try Core.object("finish", ["id": job]) }
            DispatchQueue.main.async {
                guard let self, let current = self.active, current.job == job else { return }
                current.stopTracking()
                self.active = nil
                self.preview = ""
                self.phase = .idle
                self.overlay.hide()
                self.resetRecordingKeys()
                self.refreshMenu()
                switch result {
                case .success(var reply):
                    // Include the last audio packet and the worker queue in the visible wait.
                    if current.probe {
                        reply["latencyMs"] = Int((DispatchTime.now().uptimeNanoseconds - released) / 1_000_000)
                    }
                    self.deliver(reply, take: current)
                case .failure(let error): self.showError(error, probe: current.probe)
                }
                if !current.probe { self.refreshAfterDelivery() }
            }
        }
        if prefs.showLevels { overlay.process(destination: take.indication) }
        refreshMenu()
    }

    // Don't block the first read-back with a synchronous history and statistics reload.
    func refreshAfterDelivery() {
        guard let check = insertionCheck else {
            refresh()
            return
        }
        Task { @MainActor [weak self] in
            await check.value
            guard let self, !check.isCancelled, !self.isLocked, !self.closing else { return }
            self.refresh()
        }
    }

    func cancel(silent: Bool = false) {
        guard let take = active else { return }
        take.stopTracking()
        active = nil
        microphone.cancel()
        timeLimit?.cancel()
        timeLimit = nil
        partialTimer?.invalidate()
        partialTimer = nil
        levels.value = 0
        preview = ""
        phase = .idle
        let cancelled = try? Core.call("cancel", ["id": take.job]) as? Bool
        resetRecordingKeys()
        overlay.hide()
        refreshMenu()
        guard !silent else { return }
        if cancelled == true {
            report("Diktat abgebrochen.")
        } else {
            // A completed write cannot be undone. Never insert a queued result after Escape.
            if !take.probe { refresh() }
            if cancelled == false {
                report("Verarbeitung bereits beendet. Nichts eingefügt. Deine Speicherregeln gelten.")
            } else {
                report("Abbruch nicht bestätigt. Nichts eingefügt. Prüfe den Verlauf.", error: true)
            }
        }
    }

    func retryAudio(_ item: LocalItem) {
        guard let key = prefs.key(for: item.value.string("mode")) else { return }
        startTaking(key: key, test: false, retry: item)
    }

    func shouldCopy(_ reply: Fields, take: Taking) -> Bool {
        take.copyRequested && prefs.copyDictations && !privateMode && !isLocked && !closing && take.followsFocus
            && reply["sensitive"] as? Bool == false && reply["needsReview"] as? Bool == false
            && reply.string("warning").isEmpty && reply.string("rewriteWarning").isEmpty
            && !reply.string("text").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && reply.fields("saved").string("noteId").isEmpty
    }

    func deliver(_ reply: Fields, take: Taking) {
        let text = reply.string("text")
        guard !text.isEmpty, !isLocked, !closing else { return }
        if take.probe {
            probeResults = [reply]
            if !mainVisible { report("Dein Probediktat ist in Whisperless bereit.") }
            return
        }
        if take.retry {
            // A completed record or expired retention slot must never swallow a new result.
            retryResult = RetryText(text: text, warning: reply.string("warning"))
            if selected != .history || !mainVisible { navigate(.history) }
            return
        }
        if reply.flag("usedOriginal") {
            let reason = reply.string("rewriteWarning")
            let source = reply.flag("locallyFormatted") ? "Lokal gegliedert." : "Original verwendet."
            report(reason.isEmpty ? source : "\(source) \(reason)")
        }
        if !reply.fields("saved").string("noteId").isEmpty {
            report("Notiz gesichert.")
            return
        }
        let warning = reply.string("warning")
        // A warning from an older core still needs review.
        let review = reply["needsReview"] as? Bool == false ? "" : warning
        let storageError = !warning.isEmpty && review.isEmpty ? warning : nil
        if let storageError { report(storageError, error: true) }
        if review.isEmpty { finalFocus(take) }
        var hint: String?
        if take.contextInFlight, take.target !== take.initialTarget {
            hint = "Das Diktat hatte Kontext aus einem anderen Feld. Prüfe das Ziel vor dem Einfügen."
        } else if take.target !== take.initialTarget, take.target?.hasSelection == true {
            hint = "Im neuen Feld ist Text markiert. Beim Einfügen wird die Auswahl ersetzt."
        }
        if warning.isEmpty, !take.destinationChanged, take.destination == .fallbackNote, !privateMode,
            take.target == nil, take.noteCaret == nil, take.stillMissing?() == true
        {
            do {
                try saveDictatedNote(text, sourceID: reply.string("id"), project: take.project)
                report("Kein Textfeld aktiv. Notiz gesichert.")
                return
            } catch {
                hint = error.localizedDescription
                report(error.localizedDescription, error: true)
            }
        }
        if !take.retry, !take.destinationChanged, review.isEmpty, let caret = take.noteCaret,
            activeNoteCaret == caret, noteSession.insert(text, at: caret)
        {
            return
        }
        // A fallback note has already returned. Menu insertion borrows the clipboard
        // temporarily and must restore this new value afterwards.
        if shouldCopy(reply, take: take) { copy(text, silently: true) }
        func offer(_ hint: String?) {
            let details = [storageError, hint].compactMap { $0 }.joined(separator: " ")
            let menuOnly = take.followsFocus && !(review.isEmpty ? prefs.showInsertionPanel : prefs.reviewCorrections)
            queueDraft(
                text, raw: reply.string("rawText"), message: review, allowsNote: take.destination != .field,
                sourceID: reply.string("id"), project: take.destinationChanged ? nil : take.project,
                destinationHint: details.isEmpty ? nil : details, unconfirmed: take.target?.attempted == true,
                menuOnly: menuOnly, standard: take.shortcut.mode == "standard")
        }
        // insert() checks window, editor identity, contents and selection immediately
        // before writing. Avoid another round of cross-process reads here.
        guard take.followsFocus, review.isEmpty, let target = take.target, !take.needsConfirmation
        else {
            offer(hint)
            return
        }
        writeOnce(text, to: target, confirmed: false) { error in
            if let error { offer(error) }
        }
    }

    func receiveCorrection(before: String, after: String, recordID: String, projectID: String?) {
        guard !isLocked, !closing, !privateMode, settings.flag("learning") else { return }
        if let observing, !prefs.allowsLearning(in: observing.bundleID) { return }
        var changes: Fields = ["id": recordID, "before": before, "after": after, "learn": true]
        if let projectID {
            changes["projectId"] = projectID
        } else {
            guard prefs.learnPersonalCorrections, settings.int("historyDays") != 0, let observing else { return }
            changes["global"] = true
            changes["sourceApp"] = observing.appName
        }
        if let result = try? Core.object("learnCorrection", changes),
            result.flag("learned") || result.flag("suggested")
        {
            try? reloadKnowledge()
        }
    }
}
