import AVFoundation
import AppKit
import Carbon.HIToolbox

/// A fresh job for every attempt. Retrying saved audio preserves the original record ID.
final class Taking {
    let job = UUID().uuidString
    let queue = DispatchQueue(label: "app.spokello.take", qos: .userInitiated)
    let shortcut: Shortcut
    let initialTarget: MacTextTarget?
    let keepInitialField: Bool
    private(set) var target: MacTextTarget?
    private var lastField: MacTextTarget?
    let noteCaret: NoteCaret?
    let stillMissing: (() -> Bool)?
    let project: String?
    let probe: Bool
    let live: Bool
    let retry: Bool
    let copyRequested: Bool
    var clipboardVersion: Int?
    let destination: Destination
    var started = false
    var ending = false
    var released: ContinuousClock.Instant?
    private(set) var destinationChanged = false
    private(set) var contextInFlight = false
    var indication: OverlayDestination = .undetermined
    var displayedPID: pid_t?
    var destinationBundle: String?
    var pinnedPID: pid_t?
    var focusTimer: Timer?
    var focusRead: Task<Void, Never>?
    var speechCheck: MacSpeechCheck? = MacSpeechCheck()
    var speechTask: Task<Void, Never>?

    var targetsField: Bool { !probe && !retry && destination != .note && noteCaret == nil }
    var needsConfirmation: Bool {
        guard let target, !target.requiresConfirmation else { return true }
        // A newly focused field may have auto-selected its entire contents.
        return target !== initialTarget && (target.hasSelection || contextInFlight)
    }

    var handoffProblem: String {
        guard let target else { return initialTarget == nil ? "field_missing" : "field_lost" }
        if target.attempted { return target.confirmationProblem }
        return needsConfirmation ? "confirmation_required" : target.writeProblem
    }

    func stopTracking() {
        stopSpeechCheck()
        focusTimer?.invalidate()
        focusTimer = nil
        focusRead?.cancel()
        focusRead = nil
    }

    func stopSpeechCheck() {
        speechCheck = nil
        speechTask?.cancel()
        speechTask = nil
    }

    func changedDestination() {
        guard !destinationChanged else { return }
        destinationChanged = true
        let cleared = try? Core.call("targetChanged", ["id": job]) as? Bool
        contextInFlight = cleared != true && (initialTarget?.context.isEmpty == false || project != nil)
    }

    func follow(_ current: MacTextTarget?) {
        guard targetsField, target !== current, !keepInitialField || current == nil else { return }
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
        stillMissing: (() -> Bool)? = nil, keepInitialField: Bool = false
    ) {
        shortcut = key
        initialTarget = target
        self.keepInitialField = keepInitialField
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
    // Remember only the blocked destination for an explicit setup action in this session.
    private func insertionBlocked(in bundle: String) {
        blockedInsertionApp =
            !privateMode && !prefs.excludes(bundle) && TargetPolicy.allowedApp(bundle) ? bundle : nil
        refreshPermissions()
        refreshMenu()
    }

    private func prepareEditor(_ app: NSRunningApplication) {
        if !isolated && !prefs.excludes(app.bundleIdentifier) { MacTextTarget.prepareEditor(in: app) }
    }

    func applicationActivated() {
        if active == nil {
            refreshOpenDestination()
            return
        }
        guard let take = active, !take.ending, !isLocked, !closing, !take.probe, !take.retry,
            take.destination != .note
        else {
            return
        }
        if take.noteCaret != nil {
            take.changedDestination()
            take.indication = .undetermined
            overlay.retarget(take.indication)
        } else if !take.keepInitialField {
            readFocus(take)
        }
    }

    func trackDestination(_ take: Taking, originPID: pid_t? = nil, expectedPID: pid_t? = nil) {
        guard take.targetsField, !isolated || expectedPID != nil, active === take else { return }
        take.pinnedPID = expectedPID
        let foreground = NSWorkspace.shared.frontmostApplication
        if take.keepInitialField {
            // Never read a second app's editor, context or writing profile.
            let origin =
                take.initialTarget?.application ?? (foreground?.processIdentifier == originPID ? foreground : nil)
            showDestination(take, app: origin)
            return
        }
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
        take.destinationBundle = app?.bundleIdentifier
        if take.destinationChanged { lastContext = nil }
        guard prefs.showLevels else { return }
        let target = take.keepInitialField || take.target?.frontmostApp != nil ? take.target : nil
        overlay.followWindow(target)
        if let app, app.processIdentifier != getpid(), let icon = app.icon {
            let name = app.localizedName ?? app.bundleIdentifier ?? tr("App")
            if target != nil, !take.needsConfirmation {
                take.indication = .application(icon: icon, name: name)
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
        let menu = allowsMenuPaste(in: app.bundleIdentifier)
        take.focusRead = Task.detached(priority: .utility) { [weak self] in
            guard !Task.isCancelled else { return }
            let current = MacTextTarget.following(previous, expectedPID: pid, allowMenuPaste: menu)
            await self?.acceptFocus(current, job: job, pid: pid)
        }
    }

    private func acceptFocus(_ current: MacTextTarget?, job: String, pid: pid_t) {
        guard !Task.isCancelled, let take = active, !take.ending, take.focusTimer != nil, take.job == job, !isLocked,
            !closing
        else { return }
        take.focusRead = nil
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier == pid, take.target !== current
        else { return }
        let previous = take.target
        take.follow(current)
        if take.target !== previous { showDestination(take, app: app) }
    }

    private func finalFocus(_ take: Taking, input: EditorInput?, released: UInt64) {
        take.stopTracking()
        guard let input, !isolated || take.pinnedPID != nil else {
            finishTranscription(take, released: released)
            return
        }
        let foreground = NSWorkspace.shared.frontmostApplication
        let pid = foreground?.processIdentifier
        guard let pid,
            (take.keepInitialField && take.target != nil)
                || (pid == take.displayedPID && (take.pinnedPID == nil || take.pinnedPID == pid))
        else {
            forgetRecipient(take)
            finishTranscription(take, released: released)
            return
        }
        guard let target = take.target else {
            // No field was selected during capture. A new editor cannot become
            // the recipient now. A fallback note has a separate missing-field check.
            finishTranscription(take, released: released)
            return
        }
        let keep = take.keepInitialField
        target.pinInput(input, keepInitialField: keep)
        let job = take.job
        // AX calls into a slow application must not stall the waveform, menu or
        // Escape. The last field can only be confirmed, never replaced.
        take.focusRead = Task.detached(priority: .userInitiated) { [weak self] in
            let valid = target.matchesAtRelease(keepInitialField: keep)
            guard !Task.isCancelled else { return }
            await self?.checkedRecipient(job: job, valid: valid, input: input, released: released)
        }
        // A stalled recipient loses its permission to receive this dictation.
        // A late result or a cancelled job must never start a second finish.
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(850)) { [weak self] in
            self?.checkedRecipient(job: job, valid: false, input: input, released: released)
        }
    }

    private func checkedRecipient(job: String, valid: Bool, input: EditorInput, released: UInt64) {
        guard let take = active, take.job == job, take.ending, take.focusRead != nil,
            !isLocked, !closing
        else { return }
        take.stopTracking()
        let foreground = NSWorkspace.shared.frontmostApplication
        let changed = take.displayedPID != foreground?.processIdentifier || input != EditorInput()
        if !valid || (changed && !(take.keepInitialField && take.target?.isInBackground == true)) {
            forgetRecipient(take)
        }
        finishTranscription(take, released: released)
    }

    private func forgetRecipient(_ take: Taking) {
        take.changedDestination()
        take.follow(nil)
        lastContext = nil
        // Do not pick a style, project or excerpt from the new recipient.
        take.indication = .undetermined
        if prefs.showLevels { overlay.retarget(take.indication) }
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
        if route.isLocal { loadLocalModels() }
        let recovering = retry?.value.flag("recoverLive") == true
        let correction = recovering ? nil : correctionModel(for: use)
        if keyBusy {
            resetRecordingKeys()
            refreshIssue("SP-KEY-05")
            report(
                tr("Anbieter noch nicht bereit. Versuche es gleich erneut."),
                error: true, probe: test, issue: true)
            return
        }
        if !speechReady(for: use) {
            resetRecordingKeys()
            refreshIssue(route.isLocal ? "SP-STT-03" : "SP-KEY-01")
            report(
                route.isLocal
                    ? tr("Wähle für {0} ein geladenes Modell unter „Audio & Sprache“.", use.title)
                    : tr("Für {0} fehlt der Schlüssel für {1}.", use.title, route.providerName), error: true,
                probe: test, issue: true)
            return
        }
        if !route.isLocal, expiredProvider == route.provider {
            resetRecordingKeys()
            refreshIssue("SP-KEY-03")
            report(
                AppLanguage.coreMessage("API-Schlüssel abgelaufen. Unter „Anbieter“ ersetzen."),
                error: true, probe: test, issue: true)
            return
        }
        let languages = route.recognitionLanguages
        if !languages.isEmpty {
            do {
                try Core.call("checkSpeechLanguages", ["languages": languages])
            } catch {
                resetRecordingKeys()
                refreshIssue("SP-STT-04")
                showError(error, probe: test, issue: true)
                return
            }
        }
        let external = needsField && caret == nil
        // App exceptions apply even to the dedicated note key. Only a field target needs AX.
        let origin = !test && retry == nil ? NSWorkspace.shared.frontmostApplication : nil
        // Capture the intended recipient even when the microphone is also blocked.
        // Copy, note, draft-panel and follow-focus workflows may still succeed.
        let blocked: String?
        if external, prefs.keepInitialField, key.destination != .fallbackNote,
            !prefs.showInsertionPanel, !prefs.copyDictations || privateMode,
            let app = origin, app.processIdentifier != getpid(), let bundle = app.bundleIdentifier,
            TargetPolicy.allowedApp(bundle), !MacTextTarget.canAccess(bundle)
        {
            blocked = bundle
        } else {
            blocked = nil
        }
        if retry == nil && MacMicrophone.permission != .authorized {
            resetRecordingKeys()
            if let blocked { insertionBlocked(in: blocked) }
            refreshIssue("SP-MIC-03")
            report(
                tr("Erlaube zuerst den Mikrofonzugriff und drücke dann dein Kürzel erneut."), error: true,
                probe: test, issue: true
            )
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
        if let blocked {
            resetRecordingKeys()
            insertionBlocked(in: blocked)
            refreshIssue("SP-PASTE-03")
            report(
                tr("Einfügen gesperrt. Klicke unter „Allgemein“ auf „Diktat einrichten“."),
                error: true, issue: true)
            return
        }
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
                    contextLimit: readContext ? 480 : 0, chatTerms: prefs.useChatTerms,
                    excludedApps: Set(prefs.excluded),
                    expectedPID: app.processIdentifier, allowMenuPaste: allowsMenuPaste(in: app.bundleIdentifier))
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
            } else if test || excluded || privateMode {
                projectID = nil
            } else if let caret {
                projectID = caret.project
            } else {
                projectID = nextProject ?? identity.flatMap { projectLinks[$0] } ?? dictionaryProject
            }
            var stillMissing: (() -> Bool)?
            if external, key.destination == .fallbackNote, target == nil, !switched, !privateMode,
                let pid = origin?.processIdentifier, let missing = MissingTarget.capture(expectedPID: pid)
            {
                stillMissing = missing.isCurrent
            }
            let take = Taking(
                key: key, target: target, project: projectID, probe: test, live: live, retry: retry != nil,
                copyRequested: prefs.copyDictations && !privateMode, noteCaret: caret, stillMissing: stillMissing,
                keepInitialField: external && prefs.keepInitialField)
            if take.targetsField, !privateMode, !excluded, let bundle, TargetPolicy.allowedApp(bundle),
                !IsSecureEventInputEnabled()
            {
                // Remember only the counter, never what the user copied.
                take.clipboardVersion = dictationBoard?.changeCount
            }
            // A fallback note needs a second focus check after transcription, on the main thread.
            let note = !test && retry == nil && key.destination == .note
            var data: Fields = [
                "id": retry?.id ?? take.job, "job": take.job, "mode": key.mode,
                "model": live ? SpeechCatalog.liveModel : route.batchModel,
                "textModel": correction ?? "", "textProvider": correction.map(SpeechCatalog.provider) ?? "",
                "languages": languages, "live": live,
                "useDictionary": !excluded && !test && retry == nil && !privateMode && key.mode != "raw",
                "learn": false, "test": test, "note": note, "automatic": key.destination == .fallbackNote,
                "retry": retry != nil,
                "originalOnWarning": (privateMode || !prefs.reviewCorrections)
                    && (key.mode == "standard" || (!test && retry == nil)),
                "allowOpenAIText": correction.map(SpeechCatalog.provider) == "openai",
                "skipRewrite": correction == nil,
                "profile": prefs.writingProfile(in: external ? bundle : nil, privateMode: privateMode),
            ]
            if live {
                data["liveDelay"] = route.liveTempo.rawValue
                data["allowRecovery"] = prefs.keepLiveForRetry && !excluded && !privateMode && !test
            }
            if recovering { data["recoverLive"] = true }
            if let projectID { data["projectId"] = projectID }
            if let target, !excluded {
                data["sourceApp"] = target.appName
                if permit { data["excerpt"] = target.context }
            }
            try Core.call("begin", data)
            if liveRecovery != nil { syncLiveRecovery() }
            active = take
            if !test && retry == nil {
                nextProject = nil
                lastContext = identity.map { ($0, target?.appName ?? tr("App")) }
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

            if !route.isLocal {
                let job = take.job
                let provider = route.provider
                take.queue.async { [weak self] in
                    let result = Result { _ = try Core.call("connect", ["id": job]) }
                    DispatchQueue.main.async {
                        guard let self, self.active?.job == job else { return }
                        if case .failure(let error) = result {
                            if (error as? AppError)?.failureCode == "SP-KEY-03" {
                                self.expiredProvider = provider
                            }
                            self.finishTaking(startFailure: error.spokelloMessage)
                        } else if self.expiredProvider == provider {
                            self.expiredProvider = nil
                        }
                    }
                }
                if live && test { followLivePreview(job) }
            }
            let limit = DispatchWorkItem { [weak self, weak take] in
                if let self, let take, self.active === take { self.finishTaking() }
            }
            timeLimit = limit
            DispatchQueue.main.asyncAfter(deadline: .now() + 480, execute: limit)
        } catch {
            let micStartFailed = retry == nil && !microphone.isRunning
            microphone.cancel()
            resetRecordingKeys()
            if recovering { syncLiveRecovery() }
            let fallback = recovering ? "SP-LIVE-08" : (micStartFailed ? "SP-MIC-01" : "SP-APP-01")
            refreshIssue((error as? AppError)?.failureCode ?? fallback)
            showError(error, probe: test, issue: true)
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
        guard let take = active, phase == .listening, !take.ending else { return }
        menuLevel(level)
        guard prefs.showLevels else { return }
        if !take.started {
            take.started = true
            overlay.listen(destination: take.indication)
        }
        overlay.level(level)
    }

    func received(_ data: Data) {
        guard let take = active, phase == .listening else { return }
        let result = Core.append(data, to: take.job)
        if result == 0, !take.ending, let check = take.speechCheck, check.append(data) {
            take.speechCheck = nil
            take.speechTask = Task { @MainActor [weak self, weak take] in
                guard let problem = await check.evaluate(), !Task.isCancelled,
                    let self, let take, self.active === take, self.phase == .listening, !take.ending,
                    !self.isLocked, !self.closing
                else { return }
                if take.live, let partial = try? Core.call("partial", ["id": take.job]) as? String,
                    !partial.isEmpty
                {
                    return
                }
                _ = try? Core.call("signalWarning", ["id": take.job, "code": problem.code])
                self.overlay.speechAlert(problem.message)
            }
        }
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
        let presses = take.targetsField ? EditorInput() : nil
        take.released = .now
        take.ending = true
        take.stopSpeechCheck()
        overlay.endSpeechAlert()
        timeLimit?.cancel()
        timeLimit = nil
        partialTimer?.invalidate()
        partialTimer = nil
        if !take.retry {
            do { try microphone.stop() } catch {
                audioError(
                    startFailure ?? error.spokelloMessage, providerFailed: startFailure != nil,
                    beforeFirstPacket: error is MicPackets.StoppedBeforeAudio)
                return
            }
        }
        levels.value = 0
        phase = .processing
        let job = take.job
        if startFailure != nil {
            // No text can be delivered. Report the failure without waiting for the editor.
            take.stopTracking()
            finishTranscription(take, released: released)
            refreshMenu()
            return
        }
        if take.targetsField && (take.live || take.target != nil) {
            // Both paths start recognition while AX verifies the original field.
            // Only finish can apply context, rewrite, save or deliver text.
            let operation = take.live ? "sealLive" : "recognizeBuffered"
            take.queue.async { _ = try? Core.call(operation, ["id": job]) }
        }
        if prefs.showLevels { overlay.process(destination: take.indication) }
        // Lock the recipient at release. A slow model must not route a finished
        // dictation to a different chat opened while waiting.
        finalFocus(take, input: presses, released: released)
        refreshMenu()
    }

    private func finishTranscription(_ take: Taking, released: UInt64) {
        let job = take.job
        take.queue.async { [weak self] in
            let result = Result { try Core.object("finish", ["id": job]) }
            DispatchQueue.main.async {
                guard let self, let current = self.active, current.job == job else { return }
                current.stopTracking()
                self.active = nil
                self.preview = ""
                self.phase = .idle
                self.resetRecordingKeys()
                switch result {
                case .success(var reply):
                    // Include the last audio packet and the worker queue in the visible wait.
                    if current.probe {
                        reply["latencyMs"] = Int((DispatchTime.now().uptimeNanoseconds - released) / 1_000_000)
                    }
                    self.deliver(reply, take: current)
                case .failure(let error):
                    self.refreshIssue()
                    self.syncLiveRecovery()
                    if self.liveRecovery == job {
                        self.report(
                            error.spokelloMessage + " " + tr("Im Verlauf hast du 2 Minuten zum Retten."),
                            error: true, issue: true)
                    } else {
                        self.showError(error, probe: current.probe, issue: true)
                    }
                }
                // A delayed editor read-back still blocks the next press.
                // Keep the processing indicator until that check finishes.
                if self.insertionCheck == nil { self.overlay.finishProcessing() }
                self.refreshMenu()
                if !current.probe { self.refreshAfterDelivery() }
            }
        }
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
        // Finish may have written the failure while its main-queue callback was still pending.
        if take.live && cancelled != true {
            _ = try? Core.call("discardLiveRecovery", ["id": take.job])
        }
        resetRecordingKeys()
        overlay.hide()
        refreshMenu()
        guard !silent else { return }
        if cancelled != true {
            // A completed write cannot be undone. Never insert a queued result after Escape.
            if !take.probe { refresh() }
            if cancelled == false {
                report(
                    tr("Verarbeitung bereits beendet. Nichts eingefügt. Deine Speicherregeln gelten."), error: true)
            } else {
                report(tr("Abbruch nicht bestätigt. Nichts eingefügt. Prüfe den Verlauf."), error: true)
            }
        }
    }

    func syncLiveRecovery() {
        let current = (try? Core.call("liveRecovery")) as? String
        guard current != liveRecovery else { return }
        liveRecovery = current
        liveRecoveryRequest = nil
        refreshMenu()
        guard let id = current else { return }
        // Capture only an opaque reference. Audio is never copied across the bridge.
        DispatchQueue.main.asyncAfter(deadline: .now() + 120) { [weak self] in
            guard let self, self.liveRecovery == id else { return }
            self.discardLiveRecovery()
        }
    }

    func discardLiveRecovery() {
        if let id = liveRecovery { _ = try? Core.call("discardLiveRecovery", ["id": id]) }
        liveRecovery = nil
        liveRecoveryRequest = nil
        refreshMenu()
    }

    func openRecovery(_ id: String) {
        guard !isolated, !isLocked, !closing, !privateMode, !busy else { return }
        syncLiveRecovery()
        guard id == liveRecovery else { return }
        navigate(.history)
        liveRecoveryRequest = id
    }

    func retryAudio(_ item: LocalItem) {
        if item.value.flag("recoverLive") {
            syncLiveRecovery()
            guard item.id == liveRecovery, !privateMode, !isolated else { return }
        }
        guard let key = prefs.key(for: item.value.string("mode")) else { return }
        startTaking(key: key, test: false, retry: item)
    }

    private var dictationBoard: NSPasteboard? { isolated ? nil : .general }

    private enum CopyResult: String { case copied, changed, failed, skipped }

    private func copyDictation(_ reply: Fields, take: Taking, missed: Bool) -> CopyResult {
        guard take.targetsField, !privateMode, !isLocked, !closing, !IsSecureEventInputEnabled(),
            let version = take.clipboardVersion, let board = dictationBoard,
            let bundle = take.target?.bundleID ?? take.destinationBundle,
            TargetPolicy.allowedApp(bundle), !prefs.excludes(bundle),
            reply["sensitive"] as? Bool == false, reply["needsReview"] as? Bool == false,
            reply.fields("saved").string("noteId").isEmpty
        else { return .skipped }
        let requested = take.copyRequested && prefs.copyDictations
        guard missed || (requested && reply.string("warning").isEmpty && reply.string("rewriteWarning").isEmpty)
        else { return .skipped }
        guard MacMenuPaste.canCopy(to: board, since: version) else { return .changed }
        // A recovery copy stays on this Mac unless regular automatic copying was requested.
        board.prepareForNewContents(with: requested ? [] : .currentHostOnly)
        return board.setString(reply.string("text"), forType: .string) ? .copied : .failed
    }

    func recordDelivery(
        _ id: String?, _ status: String, released: ContinuousClock.Instant? = nil, assistant: String? = nil
    ) {
        guard let id, !id.isEmpty, !privateMode, !isLocked, !closing, settings.int("historyDays") != 0 else { return }
        var data: Fields = ["id": id, "status": status]
        if let released, settings.flag("stats") {
            let elapsed = released.duration(to: .now).components
            let ms = elapsed.seconds * 1000 + elapsed.attoseconds / 1_000_000_000_000_000
            if (0...86_400_000).contains(ms) {
                data["waitMs"] = ms
                if let assistant { data["app"] = assistant }
            }
        }
        do {
            let changed = try Core.call("recordDelivery", data) as? Bool
            if changed == true, selected == .history, status == "manual" || status == "manualUncertain" {
                try reloadHistory()
            }
        } catch {
            refreshIssue("SP-STORE-01")
            showError(error, issue: true)
        }
    }

    func deliver(_ reply: Fields, take: Taking) {
        let text = reply.string("text")
        guard !isLocked, !closing else { return }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            refreshIssue("SP-STT-01")
            report(
                tr("Kein Text erkannt. Prüfe den Pegel und sprich noch einmal."),
                error: true, probe: take.probe, issue: true)
            return
        }
        let failureCode = reply["failureCode"] as? String
        if failureCode != nil { refreshIssue() }
        if take.probe {
            probeResults = [reply]
            return
        }
        if take.retry {
            // A completed record or expired retention slot must never swallow a new result.
            retryResult = RetryText(text: text, warning: AppLanguage.coreMessage(reply.string("warning")))
            if selected != .history || !mainVisible { navigate(.history) }
            return
        }
        // Optional rewriting may fall back to a usable transcript. Keep diagnostic
        // metadata, but only interrupt for a failure that affects delivery or storage.
        if !reply.fields("saved").string("noteId").isEmpty { return }
        let recordID = reply.fields("saved").string("id")
        let warning = AppLanguage.coreMessage(reply.string("warning"))
        // A warning from an older core still needs review.
        let review =
            reply.flag("needsReview") && warning.isEmpty
            ? tr("Prüfe dein Diktat") : (reply["needsReview"] as? Bool == false ? "" : warning)
        let storageError = !warning.isEmpty && review.isEmpty ? warning : nil
        if let storageError {
            if failureCode != "SP-STORE-01" { refreshIssue("SP-STORE-01") }
            report(storageError, error: true, issue: true)
        }
        var hint: String?
        if take.contextInFlight, take.target !== take.initialTarget {
            hint = tr("Das Diktat hatte Kontext aus einem anderen Feld. Prüfe das Ziel vor dem Einfügen.")
        } else if take.target !== take.initialTarget, take.target?.hasSelection == true {
            hint = tr("Im neuen Feld ist Text markiert. Beim Einfügen wird die Auswahl ersetzt.")
        }
        if warning.isEmpty, !take.destinationChanged, take.destination == .fallbackNote, !privateMode,
            take.target == nil, take.noteCaret == nil, take.stillMissing?() == true
        {
            do {
                try saveDictatedNote(text, sourceID: reply.string("id"), project: take.project)
                recordDelivery(recordID, "note")
                return
            } catch {
                hint = error.spokelloMessage
                report(error.spokelloMessage, error: true)
            }
        }
        let joinWords = take.shortcut.mode == "standard" || take.shortcut.mode == "corrected"
        if !take.retry, !take.destinationChanged, review.isEmpty, let caret = take.noteCaret,
            activeNoteCaret == caret, noteSession.insert(text, at: caret, joinWords: joinWords)
        {
            recordDelivery(recordID, "note")
            return
        }
        func offer(_ hint: String?) {
            let switched =
                take.keepInitialField
                && (take.displayedPID != NSWorkspace.shared.frontmostApplication?.processIdentifier
                    || take.initialTarget?.isInBackground == true)
            let showPanel = review.isEmpty ? prefs.showInsertionPanel : prefs.reviewCorrections
            let menuOnly = switched || (take.targetsField && !showPanel)
            let missed = take.targetsField && review.isEmpty
            var problem = hint
            if missed {
                let attempted = take.target?.attempted == true
                let bundle = take.target?.bundleID ?? take.destinationBundle
                let denied =
                    !attempted && bundle != Bundle.main.bundleIdentifier
                    && bundle.map { !MacTextTarget.canAccess($0) } == true
                if denied, let bundle { insertionBlocked(in: bundle) }
                let code = denied ? "SP-PASTE-03" : (attempted ? "SP-PASTE-02" : "SP-PASTE-01")
                let result = copyDictation(reply, take: take, missed: true)
                refreshIssue(code, check: denied ? nil : take.handoffProblem, clipboard: result.rawValue)
                let reason: String
                switch result {
                case .copied:
                    reason =
                        attempted
                        ? tr("Text in die Zwischenablage kopiert. Prüfe, ob er schon im Feld steht.")
                        : tr("Nicht eingefügt. Text in die Zwischenablage kopiert.")
                case .changed:
                    reason = tr("Zwischenablage inzwischen geändert. Diktat als Entwurf verfügbar.")
                case .failed:
                    reason = tr("Kopieren fehlgeschlagen. Diktat als Entwurf verfügbar.")
                case .skipped:
                    reason =
                        denied
                        ? tr("Kopiere den Text oder wähle „Diktat einrichten“ unter „Allgemein“.")
                        : hint ?? tr("Zielfeld nicht sicher erkannt. Diktat als Entwurf verfügbar.")
                }
                // Preserve the extra confirmation for changed context or a new selection.
                if let hint, take.target !== take.initialTarget, take.needsConfirmation, result != .skipped {
                    problem = reason + " " + hint
                } else {
                    problem = reason
                }
                if menuOnly { overlay.toast(reason, error: result != .copied, copied: result == .copied) }
            }
            let details = [storageError, problem].compactMap { $0 }.joined(separator: " ")
            queueDraft(
                text, raw: reply.string("rawText"), message: review, allowsNote: take.destination != .field,
                sourceID: reply.string("id"), project: take.destinationChanged ? nil : take.project,
                destinationHint: details.isEmpty ? nil : details, unconfirmed: take.target?.attempted == true,
                menuOnly: menuOnly, standard: take.shortcut.mode == "standard",
                allowClipboard: reply["sensitive"] as? Bool == false, joinWords: joinWords)
            let draft = take.targetsField && review.isEmpty ? "draft" : "prepared"
            recordDelivery(recordID, take.target?.attempted == true ? "uncertain" : draft)
        }
        // insert() checks window, editor identity, contents and selection immediately
        // before writing. Avoid another round of cross-process reads here.
        guard take.targetsField, review.isEmpty, let target = take.target, !take.needsConfirmation
        else {
            offer(hint)
            return
        }
        writeOnce(
            text, to: target, confirmed: false, allowClipboard: reply["sensitive"] as? Bool == false,
            joinWords: joinWords
        ) { error in
            if let error {
                offer(error)
            } else {
                self.blockedInsertionApp = nil
                if self.copyDictation(reply, take: take, missed: false) == .failed {
                    self.report(tr("Kopieren fehlgeschlagen."), error: true)
                }
                let measure =
                    reply.fields("saved").flag("counted") && reply["sensitive"] as? Bool == false
                    && !self.prefs.excludes(target.bundleID)
                self.recordDelivery(
                    recordID, "confirmed", released: measure ? take.released : nil,
                    assistant: measure ? target.assistant : nil)
            }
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
