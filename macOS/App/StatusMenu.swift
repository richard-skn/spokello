import AppKit
import SwiftUI

@MainActor
extension MacDelegate {
    private var canChangeStatus: Bool {
        !model.isLocked && !model.closing && !model.busy && !model.keyBusy && !model.transformBusy
    }

    func populateStatusMenu(_ menu: NSMenu) {
        menu.autoenablesItems = false
        menu.removeAllItems()
        let summary = NSHostingView(rootView: MenuSummary(model: model))
        summary.sizingOptions = []
        summary.frame = NSRect(x: 0, y: 0, width: 322, height: 104)
        let header = NSMenuItem()
        header.identifier = .init("status.summary")
        header.isEnabled = false
        header.view = summary
        menu.addItem(header)
        menu.addItem(.separator())
        add(menu, "open", "Whisperless öffnen", "macwindow", enabled: !model.isLocked && !model.closing)
        if !model.isLocked && model.startupError.isEmpty && !model.closing {
            if !model.prefs.complete && !model.setup && model.reviewDraft == nil {
                add(menu, "setup", "Einrichtung fortsetzen", "slider.horizontal.3")
            }
            if !model.speechReady {
                add(
                    menu, "account",
                    model.prefs.isLocal ? "Lokales Modell wählen …" : "\(model.prefs.providerName) einrichten …",
                    model.prefs.isLocal ? "internaldrive" : "key")
            }
            if !model.hasMic || !model.granted {
                add(menu, "permissions", "Zugriff einrichten …", "lock.shield")
            }
            let now = Date()
            let drafts = model.pending.filter { $0.expires > now }
            if !drafts.isEmpty { menu.addItem(.separator()) }
            if let review = model.reviewDraft, review.expires > now {
                add(menu, "review", "Prüfung fortsetzen", "text.bubble", value: review.id)
            } else {
                for (index, draft) in drafts.enumerated() {
                    if draft.sample, model.pending.first?.id == draft.id, model.granted,
                        let target = model.currentCandidate
                    {
                        add(
                            menu, "confirmTest", "Testtext in \(target.appName) einfügen", "text.cursor",
                            value: target)
                    }
                    let label =
                        draft.sample
                        ? "Einfügetest"
                        : draft.unconfirmed
                            ? "Einfügen nicht bestätigt"
                            : (drafts.count == 1 ? "Diktat bereit" : "Diktat \(index + 1) bereit")
                    let remaining = durationText(Int(ceil(draft.expires.timeIntervalSince(now))))
                    add(menu, "draft", "\(label) · \(remaining)", "text.bubble", value: draft.id)
                }
            }
            menu.addItem(.separator())
            add(menu, "newNote", "Neue Notiz", "square.and.pencil")
            add(
                menu, "meetings", model.meeting.active ? "Zum laufenden Meeting …" : "Meetings …",
                model.meeting.recording ? "record.circle.fill" : "person.2",
                enabled: model.meeting.active || canChangeStatus)
            if model.meeting.recording {
                add(
                    menu, "stopMeeting", "Aufnahme beenden", "stop.circle", value: model.meeting.draftID,
                    enabled: true)
            }
            add(menu, "practice", "Mikrofon testen", "mic")
            add(
                menu, "insertTest", "Einfügen testen …", "text.cursor",
                enabled: model.canStartInsertionTest,
                detail: "Mit einem leeren Feld, ohne Mikrofon")
            if !model.privateMode && !model.projects.isEmpty { projectChoices(menu) }
            menu.addItem(.separator())
            menu.addItem(.sectionHeader(title: "Schnelleinstellungen"))
            microphoneChoices(menu)
            styleChoices(menu)
            processingChoices(menu)
            shortcutOverview(menu)
            add(menu, "private", "Privatmodus", "hand.raised", checked: model.privateMode)
            menu.addItem(.separator())
            add(menu, "settings", "Einstellungen …", "gearshape")
        } else {
            menu.addItem(.separator())
        }
        add(menu, "quit", "Whisperless beenden", "power")
    }

    @discardableResult
    private func add(
        _ menu: NSMenu, _ id: String, _ title: String, _ symbol: String? = nil,
        value: Any? = nil, checked: Bool = false, enabled: Bool? = nil, detail: String? = nil
    ) -> NSMenuItem {
        let entry = menu.addItem(withTitle: title, action: #selector(statusAction(_:)), keyEquivalent: "")
        entry.identifier = .init("status." + id)
        entry.target = self
        entry.isEnabled = enabled ?? canChangeStatus
        entry.representedObject = value
        entry.state = checked ? .on : .off
        if let symbol {
            entry.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        }
        if let detail {
            if #available(macOS 14.4, *) {
                entry.subtitle = detail
            } else {
                entry.title += " · " + detail
            }
        }
        return entry
    }

    private func submenu(_ menu: NSMenu, _ id: String, _ title: String, _ symbol: String) -> NSMenu {
        let item = add(menu, id, title, symbol)
        let child = NSMenu(title: title)
        child.autoenablesItems = false
        item.action = nil
        item.submenu = child
        return child
    }

    private func projectChoices(_ menu: NSMenu) {
        let child = submenu(menu, "project", "Projekt für nächstes Diktat", "folder")
        add(child, "project.auto", "Automatisch", checked: model.nextProject == nil)
        child.addItem(.separator())
        for project in model.projects {
            add(child, "project.choice", project.name, value: project.id, checked: model.nextProject == project.id)
        }
    }

    private func microphoneChoices(_ menu: NSMenu) {
        let uid = model.prefs.microphone
        let selected = model.devices.first { $0.uid == uid }
        let name = uid.isEmpty ? "Systemstandard" : selected?.name ?? "Nicht verbunden"
        let shortName = name.count > 20 ? String(name.prefix(19)) + "…" : name
        let child = submenu(menu, "microphone", "Mikrofon · " + shortName, "mic")
        add(child, "microphone.default", "Systemstandard", checked: uid.isEmpty)
        for device in model.devices where !device.uid.isEmpty {
            add(child, "microphone.device", device.name, value: device.uid, checked: device.uid == uid)
        }
        if !uid.isEmpty && selected == nil {
            add(child, "microphone.missing", "Nicht verbunden", checked: true, enabled: false)
        }
        child.addItem(.separator())
        add(child, "microphone.settings", "Audio & Sprache …", "slider.horizontal.3")
    }

    private func styleChoices(_ menu: NSMenu) {
        let child = submenu(menu, "style", "Bedienung · " + model.prefs.activeStyle.name, "hand.tap")
        for style in GestureStyle.allCases {
            let item = add(child, "style." + style.rawValue, style.name, checked: model.prefs.activeStyle == style)
            item.toolTip = style.hint
        }
        if model.prefs.visibleShortcuts.contains(where: { $0.unified != true && $0.enabled && $0.customStyle != nil })
        {
            child.addItem(.separator())
            add(child, "style.custom", "Individuelle Bedienarten bleiben aktiv", enabled: false)
        }
    }

    private func processingChoices(_ menu: NSMenu) {
        let live = model.prefs.liveEnabled
        let title = live ? "Live" : "Nach dem Diktat"
        let child = submenu(menu, "processing", "Verarbeitung · " + title, "waveform.path")
        add(
            child, "processing.batch", "Nach dem Diktat", checked: !live,
            detail: model.prefs.isLocal
                ? "Auf diesem Mac verarbeiten" : "Audio erst am Ende an \(model.prefs.providerName)")
        if model.prefs.supportsLive {
            add(child, "processing.live", "Live", checked: live, detail: "Audio schon beim Sprechen an OpenAI")
            child.addItem(.separator())
            child.addItem(.sectionHeader(title: "Textkorrektur"))
            let rewrite = !model.prefs.textChoice(for: .dictation).isEmpty
            add(
                child, "processing.quick", "Schnell", checked: !rewrite,
                detail: "Lokal gliedern, keine zweite Anfrage")
            add(
                child, "processing.rewrite",
                "Mit "
                    + (rewrite
                        ? SpeechCatalog.name(SpeechCatalog.provider(model.prefs.textChoice(for: .dictation)))
                        : "OpenAI"),
                checked: rewrite,
                detail: "Zusätzlich den Text korrigieren lassen")
        }
    }

    private func shortcutOverview(_ menu: NSMenu) {
        let count = model.prefs.visibleShortcuts.filter(\.enabled).count
        let child = submenu(menu, "shortcuts", "Tastenkürzel · \(count) aktiv", "keyboard")
        for key in model.prefs.visibleShortcuts {
            let style = (key.customStyle ?? model.prefs.style).name
            let detail = (key.enabled ? style : "Aus") + " · " + key.destination.name
            let item = add(
                child, "shortcut.\(key.id)", key.name + "   " + key.keys.joined(), key.icon,
                enabled: false, detail: detail)
            item.setAccessibilityLabel("\(key.name), \(key.spokenKeys), \(detail)")
        }
        child.addItem(.separator())
        add(child, "shortcuts.settings", "Tastenkürzel anpassen …", "slider.horizontal.3")
    }

    // Menu tracking can outlive a take, a project, a device or the draft it was opened for.
    @objc func statusAction(_ entry: NSMenuItem) {
        guard entry.isEnabled, !model.isLocked, !model.closing, let id = entry.identifier?.rawValue else { return }
        if id == "status.open" {
            if !model.isolated { show() }
            return
        }
        if id == "status.stopMeeting" {
            guard model.meeting.recording, entry.representedObject as? UUID == model.meeting.draftID else { return }
            model.meeting.stop()
            model.navigate(.meetings)
            return
        }
        if id == "status.meetings", model.startupError.isEmpty, model.meeting.active || canChangeStatus {
            model.navigate(.meetings)
            return
        }
        guard canChangeStatus else { return }
        if id == "status.quit" {
            if !model.isolated { quit() }
            return
        }
        guard model.startupError.isEmpty else { return }
        switch id {
        case "status.setup": model.resumeSetup()
        case "status.review":
            guard let review = model.reviewDraft, review.expires > Date(),
                entry.representedObject as? UUID == review.id
            else { return }
            model.showApp()
        case "status.newNote": newNote()
        case "status.practice": model.navigate(.audio)
        case "status.insertTest": model.startInsertionTest()
        case "status.confirmTest":
            guard model.granted, model.pending.first?.sample == true,
                let target = entry.representedObject as? MacTextTarget, model.currentCandidate === target
            else { return }
            model.draftAction(.insert)
        case "status.account": model.navigate(.account)
        case "status.permissions": model.navigate(.permissions)
        case "status.microphone.settings": model.navigate(.audio)
        case "status.settings": settings()
        case "status.shortcuts.settings": model.navigate(.shortcuts)
        case "status.draft":
            guard let draft = entry.representedObject as? UUID,
                model.pending.contains(where: { $0.id == draft && $0.expires > Date() })
            else { return }
            model.presentDraft(draft)
        case "status.private":
            guard (entry.state == .on) == model.privateMode else { return }
            model.storage("privateMode", !model.privateMode)
        case "status.project.auto", "status.project.choice":
            guard !model.privateMode, !model.projects.isEmpty else { return }
            if id == "status.project.choice" {
                guard let project = entry.representedObject as? String,
                    model.projects.contains(where: { $0.id == project && $0.name == entry.title })
                else { return }
                model.nextProject = project
            } else {
                model.nextProject = nil
            }
            model.refreshMenu()
        case "status.microphone.default", "status.microphone.device":
            var uid = ""
            if id == "status.microphone.device" {
                guard let value = entry.representedObject as? String,
                    let device = model.devices.first(where: { $0.uid == value && $0.name == entry.title }),
                    model.isolated || MacMicrophone.devices().contains(device)
                else { return }
                uid = value
            }
            guard uid != model.prefs.microphone else { return }
            model.stopMeter()
            model.prefs.microphone = uid
        case "status.style.hold", "status.style.toggle", "status.style.hybrid":
            guard let style = GestureStyle(rawValue: String(id.dropFirst("status.style.".count))) else { return }
            model.clearPractice()
            model.prefs.activeStyle = style
            model.refreshMenu()
        case "status.processing.quick", "status.processing.rewrite":
            guard model.prefs.supportsLive else { return }
            if id == "status.processing.quick" {
                model.prefs.assignText("", to: .dictation)
            } else if model.prefs.textChoice(for: .dictation).isEmpty {
                model.prefs.assignText(model.prefs.textModel, to: .dictation)
            }
            model.refreshMenu()
        case "status.processing.batch", "status.processing.live":
            guard model.prefs.supportsLive else { return }
            model.prefs.live = id == "status.processing.live"
            model.refreshMenu()
        default: break
        }
    }
}
