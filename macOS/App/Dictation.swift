import AVFoundation
import AppKit

/// A fresh job for every attempt. Retrying saved audio preserves the original record ID.
final class Taking {
    let job = UUID().uuidString
    let queue = DispatchQueue(label: "app.whisperless.take", qos: .userInitiated)
    let shortcut: Shortcut
    let target: MacTextTarget?
    let noteCaret: NoteCaret?
    let stillMissing: (() -> Bool)?
    let project: String?
    let probe: Bool
    let live: Bool
    let retry: Bool
    let learn: Bool
    let destination: Destination
    var started = false
    var ending = false

    init(
        key: Shortcut, target: MacTextTarget?, project: String?, probe: Bool,
        live: Bool, retry: Bool, learn: Bool, noteCaret: NoteCaret? = nil,
        stillMissing: (() -> Bool)? = nil
    ) {
        shortcut = key
        self.target = target
        self.noteCaret = noteCaret
        self.stillMissing = stillMissing
        self.project = project
        self.probe = probe
        self.live = live
        self.retry = retry
        self.learn = learn
        destination = (probe || retry) ? .ask : key.destination
    }
}

extension AppModel {
    var activeNoteCaret: NoteCaret? {
        guard mainVisible, !setup, !privateMode, !isLocked, selected == .notes else { return nil }
        return noteSession.caret
    }

    func startTaking(key: Shortcut, test: Bool, retry: LocalItem? = nil) {
        guard !busy, !closing, !isLocked, !isolated else { return }
        guard retry != nil || (test ? showsProbe : (prefs.complete && !setup)) else {
            resetRecordingKeys()
            return
        }
        if !keyPresent || keyBusy {
            resetRecordingKeys()
            if !keyBusy {
                if setup {
                    goToStep(2)
                    showApp()
                } else {
                    navigate(.account)
                }
                report("Zum Diktieren benötigst du deinen OpenAI-Schlüssel.", error: true)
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
            report("Erlaube zuerst den Mikrofonzugriff und drücke dann dein Kürzel erneut.", error: true)
            return
        }
        if pending.count >= 5 && !test {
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
        let needsField = !test && retry == nil && key.destination != .note
        let caret = needsField ? activeNoteCaret : nil
        let external = needsField && caret == nil
        // App exceptions apply even to the dedicated note key. Only a field target needs AX.
        let origin = !test && retry == nil ? NSWorkspace.shared.frontmostApplication : nil
        let readContext = external && prefs.useContext && !prefs.excludes(origin?.bundleIdentifier) && !privateMode
        let live = prefs.live && retry == nil

        do {
            if retry == nil {
                // Start collecting immediately. AX target validation may take a few milliseconds.
                try microphone.start(uid: prefs.microphone.isEmpty ? nil : prefs.microphone)
            }
            let target = (external ? origin : nil).flatMap { app in
                MacTextTarget.capture(
                    contextLimit: readContext ? 960 : 0, excludedApps: Set(prefs.excluded),
                    expectedPID: app.processIdentifier)
            }
            let bundle = target?.bundleID ?? origin?.bundleIdentifier
            let switched =
                !test && retry == nil
                && NSWorkspace.shared.frontmostApplication?.processIdentifier != origin?.processIdentifier
            let excluded = switched || prefs.excludes(bundle) || (!test && retry == nil && bundle == nil)
            let permit = readContext && !excluded
            let learn =
                !test && retry == nil && !privateMode && settings.flag("learning") && !excluded
                && prefs.allowsLearning(in: bundle)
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
                learn: learn, noteCaret: caret, stillMissing: stillMissing)
            // A fallback note needs a second focus check after transcription, on the main thread.
            let note = !test && retry == nil && key.destination == .note
            var data: Fields = [
                "id": retry?.id ?? take.job, "job": take.job, "mode": key.mode,
                "model": live ? "gpt-live-transcribe" : prefs.batchModel, "textModel": prefs.textModel,
                "languages": prefs.languages, "live": live,
                "useDictionary": prefs.useDictionary && retry == nil && !excluded && !privateMode,
                "learn": learn, "test": test, "note": note, "automatic": key.destination == .fallbackNote,
                "retry": retry != nil,
            ]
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
            showError(error)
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
            overlay.listen()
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
        if prefs.showLevels { overlay.process() }
        refreshMenu()
        let job = take.job
        take.queue.async { [weak self] in
            let result = Result { try Core.object("finish", ["id": job]) }
            DispatchQueue.main.async {
                guard let self, let current = self.active, current.job == job else { return }
                self.active = nil
                self.preview = ""
                self.phase = .idle
                self.overlay.hide()
                self.resetRecordingKeys()
                self.refreshMenu()
                switch result {
                case .success(let reply): self.deliver(reply, take: current)
                case .failure(let error): self.showError(error)
                }
                if !current.probe { self.refresh() }
            }
        }
    }

    func cancel(silent: Bool = false) {
        guard let take = active else { return }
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
        guard let key = prefs.shortcuts.first(where: { $0.mode == item.value.string("mode") }) else { return }
        startTaking(key: key, test: false, retry: item)
    }

    func deliver(_ reply: Fields, take: Taking) {
        let text = reply.string("text")
        guard !text.isEmpty, !isLocked else { return }
        if take.probe {
            probeResults.insert(reply, at: 0)
            if probeResults.count > 2 { probeResults.removeLast() }
            if !mainVisible { report("Dein Probediktat ist in Whisperless bereit.") }
            return
        }
        if !reply.fields("saved").string("noteId").isEmpty {
            report("Notiz gesichert.")
            return
        }
        var warning = reply.string("warning")
        if warning.isEmpty, take.destination == .fallbackNote, !privateMode,
            take.target == nil, take.noteCaret == nil, take.stillMissing?() == true
        {
            do {
                try saveDictatedNote(text, sourceID: reply.string("id"), project: take.project)
                report("Kein Textfeld aktiv. Notiz gesichert.")
                return
            } catch { warning = error.localizedDescription }
        }
        if !take.retry, warning.isEmpty, let caret = take.noteCaret,
            activeNoteCaret == caret, noteSession.insert(text, at: caret)
        {
            return
        }
        if !take.retry, warning.isEmpty, let target = take.target,
            !target.requiresConfirmation && target.isCurrent()
        {
            do {
                try target.insert(text)
                observeEdit(target, recordID: reply.string("id"), projectID: take.project, allowed: take.learn)
                return
            } catch { warning = error.localizedDescription }
        }
        queueDraft(
            text, raw: reply.string("rawText"), message: warning, allowsNote: take.destination != .field,
            sourceID: reply.string("id"), project: take.project)
    }

    func observeEdit(_ target: MacTextTarget, recordID: String, projectID: String?, allowed: Bool) {
        guard allowed, let projectID, settings.flag("learning"), !privateMode else { return }
        observing?.stopObserving()
        observing = target
        target.observeCorrection(for: 5) { [weak self] before, after in
            self?.receiveCorrection(before: before, after: after, recordID: recordID, projectID: projectID)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.5) { [weak self, weak target] in
            if self?.observing === target { self?.observing = nil }
        }
    }

    func receiveCorrection(before: String, after: String, recordID: String, projectID: String) {
        guard !isLocked, !closing, !privateMode, settings.flag("learning") else { return }
        let changes: Fields = [
            "id": recordID, "projectId": projectID, "before": before, "after": after, "learn": true,
        ]
        if let result = try? Core.object("learnCorrection", changes), result.flag("learned") {
            try? reloadKnowledge()
        }
    }
}
