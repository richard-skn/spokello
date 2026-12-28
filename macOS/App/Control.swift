import AVFoundation
import AppKit
import Carbon.HIToolbox

extension AppModel {
    func installKeys(resumeModifiers: Bool = false) {
        guard !isolated else { return }
        do {
            if resumeModifiers {
                try shortcuts.startModifierMonitoring()
            } else {
                try shortcuts.install(prefs.visibleShortcuts.filter(\.enabled).map(\.binding))
            }
            shortcutError = ""
        } catch {
            shortcutError = error.spokelloMessage
            refreshIssue("SP-SHORTCUT-01")
        }
    }

    @discardableResult
    func applyKeys(_ proposed: [Shortcut]) -> Bool {
        var next = prefs
        next.shortcuts = proposed
        return applyKeyboard(next)
    }

    func setAdvanced(_ enabled: Bool) {
        guard enabled != prefs.advancedModes else { return }
        var next = prefs
        if enabled { next.standardKey = prefs.standardKey }
        next.advancedModes = enabled
        if applyKeyboard(next) { endEditingKey() }
    }

    @discardableResult
    func updateKey(_ key: Shortcut) -> Bool {
        var next = prefs
        if key.unified == true {
            next.standardKey = key
        } else {
            guard next.shortcuts.indices.contains(key.id) else { return false }
            next.shortcuts[key.id] = key
        }
        return applyKeyboard(next)
    }

    private func applyKeyboard(_ proposed: Preferences) -> Bool {
        guard !busy, proposed.shortcuts.map(\.id) == [0, 1, 2, 3] else { return false }
        let bindings = proposed.visibleShortcuts.filter(\.enabled).map(\.binding)
        do {
            _ = try MacHotkeys.validated(bindings)
            if !isolated { try shortcuts.install(bindings) }
            prefs = proposed
            refreshMenu()
            shortcutError = ""
            clearPractice()
            return true
        } catch {
            refreshIssue("SP-SHORTCUT-01")
            report(error.spokelloMessage, error: true, issue: true)
            return false
        }
    }

    func startEditingKey(_ id: Int) {
        guard !busy else { return }
        if editingKey == id {
            endEditingKey()
            return
        }
        endEditingKey()
        clearPractice()
        shortcuts.uninstall()
        editingKey = id
        shortcutMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, !event.isARepeat else { return nil }
            if event.keyCode == kVK_Escape {
                self.endEditingKey()
                return nil
            }
            let specials: [Int: String] = [
                kVK_Space: "Leertaste", kVK_Tab: "Tab", kVK_Return: "↩",
                kVK_Delete: "⌫", kVK_LeftArrow: "←", kVK_RightArrow: "→",
                kVK_DownArrow: "↓", kVK_UpArrow: "↑",
            ]
            let fn = [
                kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
                kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
            ]
            let code = Int(event.keyCode)
            let label =
                fn.firstIndex(of: code).map { "F\($0+1)" } ?? specials[code] ?? event.charactersIgnoringModifiers?
                .uppercased() ?? ""
            let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
            self.chooseKey(id, code: event.keyCode, label: label, flags: flags)
            return nil
        }
    }

    func chooseKey(_ id: Int, code: UInt16, label: String, flags: NSEvent.ModifierFlags = []) {
        guard !label.isEmpty, var key = prefs.editableShortcuts.first(where: { $0.id == id }) else { return }
        key.key = label
        key.code = code
        key.modifiers = flags.rawValue
        key.enabled = true
        updateKey(key)
        endEditingKey()
    }

    func endEditingKey() {
        if let monitor = shortcutMonitor {
            NSEvent.removeMonitor(monitor)
            shortcutMonitor = nil
        }
        if editingKey != nil {
            editingKey = nil
            installKeys()
        }
    }

    private func gesture(_ operation: String, _ event: String, _ key: Shortcut, at timestamp: TimeInterval = 0)
        -> String
    {
        let now = ProcessInfo.processInfo.systemUptime
        let time = UInt64((timestamp > 0 && timestamp <= now ? timestamp : now) * 1000)
        let values: Fields = [
            "id": key.id, "event": event, "style": (key.customStyle ?? prefs.style).rawValue, "ms": time,
        ]
        return (try? Core.call(operation, values) as? String) ?? "none"
    }

    private func resetGesture(_ operation: String) { _ = gesture(operation, "reset", prefs.shortcuts[0]) }

    func clearPractice() {
        resetPractice?.cancel()
        practiceShortcutID = nil
        practiceActive = false
        practiceLabel = ""
        resetGesture("practice")
    }

    var showsProbe: Bool {
        mainVisible && setup && prefs.step == 3
    }

    // The user chose to record a test inside our window. Only an intentional release
    // can submit a batch probe. A regular dictation remains usable across applications.
    func cancelListeningProbe() {
        if active?.probe == true && phase == .listening { cancel(silent: true) }
    }

    func resignMainFocus() {
        mainVisible = false
        cancelListeningProbe()
        overlay.endPreview()
        endEditingKey()
        clearPractice()
        stopMeter()
    }

    func prepareForWindowClose() {
        stopPermissionSetup()
        overlay.endPreview()
        keyFieldID = UUID()
        endEditingKey()
        clearPractice()
        stopMeter()
        stopPlayback()
        probeResults = []
        probeError = ""
        if active?.probe == true { cancel(silent: true) }
        if setup && prefs.complete { setup = false }
        mainVisible = false
    }

    func practice(_ shortcut: Shortcut, down: Bool) {
        applyPractice(shortcut, event: down ? "down" : "up")
    }

    func applyPractice(_ shortcut: Shortcut, event: String, at timestamp: TimeInterval = 0) {
        switch gesture("practice", event, shortcut, at: timestamp) {
        case "start":
            practiceShortcutID = shortcut.id
            practiceActive = true
            practiceLabel = tr("{0} · Taste erkannt", shortcut.name)
        case "finish":
            practiceActive = false
            practiceLabel = tr("{0} · Test erfolgreich", shortcut.name)
        case "latched":
            practiceLabel = tr("Freihändig · erneut drücken zum Beenden")
        case "wait":
            resetPractice = shortcuts.waitForSecondTap(shortcut.id) { [weak self] in
                self?.applyPractice(shortcut, event: "timeout")
            }
        default: break
        }
    }

    func handle(id: Int, down: Bool, at timestamp: TimeInterval = 0) {
        guard !closing, !isLocked, !meeting.active, insertionCheck == nil, editingKey == nil,
            let key = prefs.visibleShortcuts.first(where: { $0.id == id && $0.enabled })
        else { return }
        if setup && !busy && !mainVisible {
            if down { showApp() }
            return
        }
        if !busy && mainVisible && (setup ? prefs.step == 0 : selected == .shortcuts) {
            applyPractice(key, event: down ? "down" : "up", at: timestamp)
            return
        }
        let internalTest = showsProbe
        if !busy && !prefs.complete && !setup && !internalTest {
            // Settings and the status menu can be opened without completing or skipping setup.
            if down { resumeSetup() }
            return
        }
        if internalTest && down && !busy { probeMode = key.id < 3 ? key.id : 1 }
        if setup && !busy {
            // Opening the wizard can make it key before the shortcut is released.
            guard down else { return }
            if !internalTest {
                report(tr("Bei „Dein erstes Diktat“ kannst du das Kürzel mit deiner Stimme testen."))
                return
            }
        }
        if phase == .processing || (active != nil && active?.shortcut.id != id) { return }
        react(gesture("gesture", down ? "down" : "up", key, at: timestamp), key: key, test: internalTest)
    }

    private func react(_ command: String, key: Shortcut, test: Bool) {
        switch command {
        case "start":
            startTaking(key: key, test: test)
            // Option/Fn need a passive monitor even when the window is closed.
            // Once both permissions are gone a release or second tap may never arrive.
            guard !isolated, let take = active, MacChord.modifier(for: key.code) != nil else { return }
            modifierWatch = Task { @MainActor [weak self, weak take] in
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                    guard let self, let take, self.active === take, self.phase == .listening else { return }
                    self.refreshPermissions()
                }
            }
        case "finish": finishTaking()
        case "wait":
            let current = active?.job
            shortcuts.waitForSecondTap(key.id) { [weak self] in
                guard let self, let current, self.active?.job == current else { return }
                self.react(self.gesture("gesture", "timeout", key), key: key, test: test)
            }
        default: break
        }
    }

    func resetRecordingKeys() {
        resetGesture("gesture")
        shortcuts.setEscapeEnabled(false)
    }

    func microphoneAccess(test: Bool) {
        #if SPOKELLO_DEV
            if isolated {
                micPermission = .authorized
                if test { devMeter() }
                return
            }
        #endif
        guard !busy, !isolated, !closing, !isLocked else { return }
        if MacMicrophone.permission == .authorized {
            updateSystem()
            if test { beginMeter() }
            return
        }
        if MacMicrophone.permission == .notDetermined {
            let request = UUID()
            pendingMeterAccess = request
            MacMicrophone.requestPermission { [weak self] allowed in
                guard let self, !self.closing, !self.isLocked, self.pendingMeterAccess == request else { return }
                self.pendingMeterAccess = nil
                self.updateSystem()
                if allowed && self.mainVisible && test
                    && (self.setup ? self.prefs.step == 1 : self.selected == .audio)
                {
                    self.beginMeter()
                }
            }
        } else {
            openPrivacy("Microphone")
        }
    }

    func stopPermissionSetup() {
        guard let permissionTask else { return }
        permissionTask.cancel()
        self.permissionTask = nil
        accessHelper.close()
    }

    private var canContinueSetup: Bool {
        !Task.isCancelled && !isolated && !busy && !closing && !isLocked && !keyBusy
            && (setup ? prefs.step == 1 : selected == .general)
    }

    func setUpDictation() {
        #if SPOKELLO_DEV
            if isolated {
                devAccess(true)
                return
            }
        #endif
        guard !isolated, !busy, !closing, !isLocked, !keyBusy, permissionTask == nil else { return }
        if setup && prefs.step != 1 {
            goToStep(1)
        } else if !setup && selected != .general {
            navigate(.general)
        }
        refreshPermissions()
        guard !permissionsReady else {
            if setup { goToStep(2) }
            return
        }
        stopMeter()
        permissionTask = Task { @MainActor [weak self] in
            guard let self, !Task.isCancelled else { return }
            defer { if !Task.isCancelled { self.stopPermissionSetup() } }
            await self.requestDictationAccess()
        }
    }

    private func requestDictationAccess() async {
        guard canContinueSetup else { return }
        switch micPermission {
        case .authorized: break
        case .notDetermined:
            let allowed = await withCheckedContinuation { reply in
                MacMicrophone.requestPermission { reply.resume(returning: $0) }
            }
            guard canContinueSetup else { return }
            updateSystem()
            guard allowed, hasMic else { return }
        case .denied:
            guard openPrivacy("Microphone"), await waitForAccess({ hasMic }) else { return }
        default:
            report(tr("Mikrofonzugriff auf diesem Mac eingeschränkt"), error: true)
            return
        }
        guard canContinueSetup else { return }
        if !insertionReady {
            if let target = blockedInsertionApp, MacTextTarget.supportsAppSelection {
                MacTextTarget.canAccess(target, prompt: true)
            } else {
                MacTextTarget.requestPermission()
            }
            // Give macOS time to register the request before opening the list.
            try? await Task.sleep(for: .milliseconds(350))
            guard canContinueSetup else { return }
            refreshPermissions()
            if !insertionReady {
                guard openPrivacy("Accessibility") else { return }
                accessHelper.show(selectingApps: granted && blockedInsertionApp != nil)
                guard await waitForAccess({ insertionReady }) else { return }
                accessHelper.close()
            }
        }
        if needsInputAccess && !inputAccess {
            guard CGRequestListenEventAccess() || openPrivacy("ListenEvent") else { return }
            guard await waitForAccess({ inputAccess || !needsInputAccess }) else { return }
        }
        guard canContinueSetup, permissionsReady else { return }
        if setup { goToStep(2) }
    }

    private func waitForAccess(_ allowed: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(120)
        while canContinueSetup && ContinuousClock.now < deadline {
            refreshPermissions()
            if allowed() { return true }
            try? await Task.sleep(for: .milliseconds(750))
        }
        return false
    }

    @discardableResult
    func openPrivacy(_ pane: String) -> Bool {
        guard !isolated, !closing, !isLocked, ["Accessibility", "Microphone", "ListenEvent"].contains(pane) else {
            return false
        }
        let section = "?Privacy_\(pane)"
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security" + section) else {
            return false
        }
        guard NSWorkspace.shared.open(url) else {
            report(tr("Öffne in den Systemeinstellungen „Datenschutz & Sicherheit“."), error: true)
            return false
        }
        return true
    }

    func beginMeter() {
        guard !busy, !isolated, !metering, !closing, !isLocked, mainVisible else { return }
        overlay.endPreview()
        stopPlayback()
        do {
            try microphone.start(uid: prefs.microphone.isEmpty ? nil : prefs.microphone, meterOnly: true)
            metering = true
            let end = DispatchWorkItem { [weak self] in self?.stopMeter() }
            meterTimeout = end
            DispatchQueue.main.asyncAfter(deadline: .now() + 12, execute: end)
        } catch { showError(error) }
    }

    func stopMeter() {
        pendingMeterAccess = nil
        meterTimeout?.cancel()
        meterTimeout = nil
        if metering {
            microphone.cancel()
            levels.value = 0
            metering = false
        }
    }

    func audioError(_ message: String, providerFailed: Bool = false, beforeFirstPacket: Bool = false) {
        let probe = active?.probe == true
        if busy { cancel(silent: true) }
        stopMeter()
        updateSystem()
        // A failed provider start can precede the first mic packet.
        if providerFailed {
            refreshIssue()
            if lastIssue == nil { refreshIssue("SP-LIVE-07") }
        } else if !hasMic {
            refreshIssue("SP-MIC-03")
        } else {
            refreshIssue(beforeFirstPacket ? "SP-MIC-04" : "SP-MIC-02")
        }
        report(message, error: true, probe: probe, issue: true)
    }
}
