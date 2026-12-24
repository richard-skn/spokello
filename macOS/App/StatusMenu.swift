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
        if let take = model.active, !model.isLocked, !model.closing, model.phase != .idle {
            if model.phase == .listening {
                add(
                    menu, "finishTake", tr("Aufnahme beenden"), "stop.circle", value: take.job,
                    enabled: !take.ending)
            }
            let cancel = model.phase == .listening ? tr("Diktat abbrechen") : tr("Verarbeitung abbrechen")
            add(menu, "cancelTake", cancel, "xmark.circle", value: take.job, enabled: true)
            menu.addItem(.separator())
            add(menu, "open", tr("Spokello öffnen"), "macwindow", enabled: true)
            return
        }
        if !model.isLocked && !model.privateMode && model.startupError.isEmpty && !model.closing {
            add(menu, "copyLatest", tr("Letztes Diktat kopieren"), "doc.on.doc", enabled: model.canCopyLatest)
            if let id = model.liveRecovery {
                add(
                    menu, "recover", tr("Live-Diktat retten …"), "waveform.badge.magnifyingglass", value: id,
                    enabled: canChangeStatus && !model.isolated && model.issuePreview == nil)
            }
        }
        add(menu, "open", tr("Spokello öffnen"), "macwindow", enabled: !model.isLocked && !model.closing)
        if !model.isLocked && model.startupError.isEmpty && !model.closing {
            if !model.prefs.complete && !model.setup && model.reviewDraft == nil {
                add(menu, "setup", tr("Einrichtung fortsetzen"), "slider.horizontal.3")
            }
            if !model.speechReady {
                add(
                    menu, "account",
                    model.prefs.isLocal
                        ? tr("Lokales Modell wählen …") : tr("{0} einrichten …", model.prefs.providerName),
                    model.prefs.isLocal ? "internaldrive" : "key")
            }
            if !model.permissionsReady {
                add(menu, "permissions", tr("Diktat einrichten"), "lock.shield", enabled: canChangeStatus)
            }
            let now = Date()
            let drafts = model.pending.filter { $0.expires > now }
            if !drafts.isEmpty { menu.addItem(.separator()) }
            if let review = model.reviewDraft, review.expires > now {
                add(menu, "review", tr("Prüfung fortsetzen"), "text.bubble", value: review.id)
            } else {
                let destination =
                    drafts.count > 1
                    ? submenu(menu, "drafts", tr("{0} Entwürfe", drafts.count), "text.bubble") : menu
                for (index, draft) in drafts.enumerated() {
                    if draft.sample, model.pending.first?.id == draft.id, model.granted,
                        let target = model.currentCandidate
                    {
                        add(
                            destination, "confirmTest", tr("Testtext in {0} einfügen", target.appName), "text.cursor",
                            value: target)
                    }
                    let label =
                        draft.sample
                        ? tr("Einfügetest")
                        : draft.unconfirmed
                            ? tr("Einfügen nicht bestätigt")
                            : (drafts.count == 1 ? tr("Ziel wählen") : tr("Diktat {0}", index + 1))
                    let remaining = durationText(Int(ceil(draft.expires.timeIntervalSince(now))))
                    add(destination, "draft", "\(label) · \(remaining)", "text.bubble", value: draft.id)
                }
            }
            menu.addItem(.separator())
            add(menu, "newNote", tr("Neue Notiz"), "square.and.pencil")
            add(
                menu, "meetings", model.meeting.active ? tr("Zum laufenden Meeting …") : tr("Meetings …"),
                model.meeting.recording ? "record.circle.fill" : "person.2",
                enabled: model.meeting.active || canChangeStatus)
            if model.meeting.recording {
                add(
                    menu, "stopMeeting", tr("Aufnahme beenden"), "stop.circle", value: model.meeting.draftID,
                    enabled: true)
            }
            add(menu, "practice", tr("Mikrofon testen"), "mic")
            add(
                menu, "insertTest", tr("Einfügen testen …"), "text.cursor",
                enabled: model.canStartInsertionTest,
                detail: tr("Mit einem leeren Feld, ohne Mikrofon"))
            if !model.privateMode {
                add(menu, "dictionary", tr("Wörterbuch …"), "character.book.closed", enabled: canChangeStatus)
                if !model.projects.isEmpty { projectChoices(menu) }
            }
            menu.addItem(.separator())
            menu.addItem(.sectionHeader(title: tr("Schnelleinstellungen")))
            microphoneChoices(menu)
            styleChoices(menu)
            processingChoices(menu)
            shortcutOverview(menu)
            add(menu, "private", tr("Privatmodus"), "hand.raised", checked: model.privateMode)
            menu.addItem(.separator())
            if !model.privateMode, let issue = model.lastIssue {
                add(
                    menu, "issue", tr("Fehler melden …"), "stethoscope", value: issue.id,
                    enabled: canChangeStatus && model.canPreviewIssue)
            }
            add(menu, "settings", tr("Einstellungen …"), "gearshape")
        } else {
            menu.addItem(.separator())
        }
        add(menu, "quit", tr("Spokello beenden"), "power")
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
        let child = submenu(menu, "project", tr("Projekt für nächstes Diktat"), "folder")
        let session = model.dictionaryProject.map { tr("Sitzung · {0}", model.project($0)) } ?? tr("Automatisch")
        add(child, "project.auto", session, checked: model.nextProject == nil)
        if model.dictionaryProject != nil {
            add(child, "project.end", tr("Projekt für diese Sitzung lösen"))
        }
        child.addItem(.separator())
        for project in model.projects {
            add(child, "project.choice", project.name, value: project.id, checked: model.nextProject == project.id)
        }
    }

    private func microphoneChoices(_ menu: NSMenu) {
        let uid = model.prefs.microphone
        let selected = model.devices.first { $0.uid == uid }
        let name = uid.isEmpty ? tr("Systemstandard") : selected?.name ?? tr("Nicht verbunden")
        let shortName = name.count > 20 ? String(name.prefix(19)) + "…" : name
        let child = submenu(menu, "microphone", tr("Mikrofon · ") + shortName, "mic")
        add(child, "microphone.default", tr("Systemstandard"), checked: uid.isEmpty)
        for device in model.devices where !device.uid.isEmpty {
            add(child, "microphone.device", device.name, value: device.uid, checked: device.uid == uid)
        }
        if !uid.isEmpty && selected == nil {
            add(child, "microphone.missing", tr("Nicht verbunden"), checked: true, enabled: false)
        }
        child.addItem(.separator())
        add(child, "microphone.settings", tr("Audio & Sprache …"), "slider.horizontal.3")
    }

    private func styleChoices(_ menu: NSMenu) {
        let child = submenu(menu, "style", tr("Bedienung · ") + model.prefs.activeStyle.name, "hand.tap")
        for style in GestureStyle.allCases {
            let item = add(child, "style." + style.rawValue, style.name, checked: model.prefs.activeStyle == style)
            item.toolTip = style.hint
        }
        if model.prefs.visibleShortcuts.contains(where: { $0.unified != true && $0.enabled && $0.customStyle != nil })
        {
            child.addItem(.separator())
            add(child, "style.custom", tr("Individuelle Bedienarten bleiben aktiv"), enabled: false)
        }
    }

    private func processingChoices(_ menu: NSMenu) {
        let live = model.prefs.liveEnabled
        let title = live ? tr("Live") : tr("Nach dem Diktat")
        let child = submenu(menu, "processing", tr("Verarbeitung · ") + title, "waveform.path")
        add(
            child, "processing.batch", tr("Nach dem Diktat"), checked: !live,
            detail: model.prefs.isLocal
                ? tr("Auf diesem Mac verarbeiten") : tr("Audio erst am Ende an {0}", model.prefs.providerName))
        if model.prefs.supportsLive {
            add(
                child, "processing.live", tr("Live"), checked: live, detail: tr("Audio schon beim Sprechen an OpenAI")
            )
            child.addItem(.separator())
            child.addItem(.sectionHeader(title: tr("Textkorrektur")))
            let rewrite = !model.prefs.textChoice(for: .dictation).isEmpty
            add(
                child, "processing.quick", tr("Schnell"), checked: !rewrite,
                detail: tr("Lokal gliedern, keine zweite Anfrage"))
            add(
                child, "processing.rewrite",
                tr("Mit ")
                    + (rewrite
                        ? SpeechCatalog.name(SpeechCatalog.provider(model.prefs.textChoice(for: .dictation)))
                        : "OpenAI"),
                checked: rewrite,
                detail: tr("Zusätzlich den Text korrigieren lassen"))
        }
    }

    private func shortcutOverview(_ menu: NSMenu) {
        let count = model.prefs.visibleShortcuts.filter(\.enabled).count
        let child = submenu(menu, "shortcuts", tr("Tastenkürzel · {0} aktiv", count), "keyboard")
        for key in model.prefs.visibleShortcuts {
            let style = (key.customStyle ?? model.prefs.style).name
            let detail = (key.enabled ? style : tr("Aus")) + " · " + key.destination.name
            let item = add(
                child, "shortcut.\(key.id)", key.name + "   " + key.keys.joined(), key.icon,
                enabled: false, detail: detail)
            item.setAccessibilityLabel("\(key.name), \(key.spokenKeys), \(detail)")
        }
        child.addItem(.separator())
        add(child, "shortcuts.settings", tr("Tastenkürzel anpassen …"), "slider.horizontal.3")
    }

    // Menu tracking can outlive a take, a project, a device or the draft it was opened for.
    @objc func statusAction(_ entry: NSMenuItem) {
        guard entry.isEnabled, !model.isLocked, !model.closing, let id = entry.identifier?.rawValue else { return }
        if id == "status.open" {
            if !model.isolated { show() }
            return
        }
        if id == "status.finishTake" || id == "status.cancelTake" {
            guard let take = model.active, entry.representedObject as? String == take.job else { return }
            if id == "status.finishTake" {
                model.finishTaking()
            } else {
                model.cancel()
            }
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
        case "status.copyLatest": model.copyLatest()
        case "status.recover":
            guard !model.privateMode, model.issuePreview == nil, let id = model.liveRecovery,
                entry.representedObject as? String == id
            else { return }
            model.openRecovery(id)
        case "status.issue":
            guard let issue = model.lastIssue, entry.representedObject as? UUID == issue.id else { return }
            model.previewIssue()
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
        case "status.permissions":
            guard !model.permissionsReady, canChangeStatus, !model.isolated else { return }
            show()
            model.setUpDictation()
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
        case "status.dictionary":
            guard !model.privateMode, canChangeStatus else { return }
            model.knowledgeScope = model.dictionaryProject ?? ""
            model.navigate(.dictionary)
        case "status.project.end":
            guard !model.privateMode, canChangeStatus else { return }
            model.dictionaryProject = nil
            model.nextProject = nil
            model.refreshMenu()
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

/// The two peaks echo the double l in Spokello. Only the microphone callback advances it.
@MainActor
struct MenuMark {
    private(set) var level: CGFloat = 0
    static let idle = image(nil)
    static let pending = image(nil, badge: true)
    static let listening = (0...12).map { image(CGFloat($0) / 12) }
    static let recording = (0...12).map { image(CGFloat($0) / 12, badge: true) }

    mutating func next(_ sample: Float, reduced: Bool, meeting: Bool = false) -> NSImage {
        let value = sample.isFinite ? CGFloat(min(1, max(0, sample))) : 0
        level = reduced ? 0.5 : level + (value - level) * (value > level ? 0.68 : 0.2)
        let frame = Int((level * 12).rounded())
        return meeting ? Self.recording[frame] : Self.listening[frame]
    }

    private static func image(_ input: CGFloat?, badge: Bool = false) -> NSImage {
        let width: CGFloat = badge ? (input == nil ? 24 : 31) : 19
        let image = NSImage(size: NSSize(width: width, height: 18), flipped: false) { bounds in
            let rect = CGRect(x: bounds.minX, y: bounds.minY, width: 19, height: bounds.height)
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            defer { context.restoreGState() }
            context.setFillColor(NSColor.black.cgColor)
            if badge, input != nil {
                let outer = CGRect(x: 21, y: 4, width: 10, height: 10)
                context.setLineWidth(1.25)
                context.setStrokeColor(NSColor.black.cgColor)
                context.strokeEllipse(in: outer.insetBy(dx: 0.7, dy: 0.7))
                context.fillEllipse(in: outer.insetBy(dx: 2.6, dy: 2.6))
            } else if badge {
                context.fillEllipse(in: CGRect(x: 19, y: 12, width: 5, height: 5))
            }
            if input != nil {
                NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0), xRadius: 5, yRadius: 5).fill()
                context.setBlendMode(.clear)
            }
            let step: CGFloat = input == nil ? 3.7 : 3
            let width: CGFloat = input == nil ? 2.25 : 1.8
            for index in -2...2 {
                let arch: CGFloat = [0.50, 1, 0.32][abs(index)]
                let height = input.map { 2 + arch * (3 + 9 * $0) } ?? (15 * arch)
                let bar = CGRect(
                    x: rect.midX + CGFloat(index) * step - width / 2,
                    y: rect.midY - height / 2, width: width, height: height)
                NSBezierPath(roundedRect: bar, xRadius: width / 2, yRadius: width / 2).fill()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Spokello"
        return image
    }
}
