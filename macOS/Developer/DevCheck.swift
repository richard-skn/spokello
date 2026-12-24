#if DEV_CHECK
    import SwiftUI
    import ScreenCaptureKit

    /// Render only this process's own views, using a throwaway database and no system permissions.
    @main @MainActor enum DevCheck {
        static func main() async {
            do {
                try await check()
            } catch {
                fputs("Spokello Dev: \(error.localizedDescription)\n", stderr)
                exit(1)
            }
        }

        private static func checkSwipes(_ session: SetupSession) {
            session.go(.language)
            session.release(120)
            precondition(session.step == .language)
            session.drag(-40)
            precondition(session.pull < 0)
            session.release(-40)
            precondition(session.step == .language && session.pull == 0)
            session.drag(-45)
            session.release(-45, projected: -170)
            precondition(session.step == .recognition)
            session.drag(-100)
            session.drag(96)
            session.release(96)
            precondition(session.step == .language && session.pull == 0)
            var stroke = TrackpadStroke()
            func scroll(_ x: CGFloat, _ y: CGFloat, _ phase: NSEvent.Phase, momentum: NSEvent.Phase = []) -> Bool {
                stroke.scroll(
                    dx: x, dy: y, phase: phase, momentum: momentum, drag: session.drag,
                    release: { session.release($0) })
            }
            precondition(!scroll(2, -18, .began) && !scroll(-150, 0, .changed) && !scroll(0, 0, .ended))
            precondition(session.pull == 0 && session.step == .language)
            precondition(scroll(-92, 3, .began) && scroll(0, 0, .cancelled))
            precondition(session.pull == 0 && session.step == .language)
            precondition(scroll(-35, 2, .began) && scroll(-60, 1, .changed) && scroll(0, 0, .ended))
            precondition(!scroll(-140, 0, .changed, momentum: .changed))
            precondition(!scroll(-120, 0, .changed) && !scroll(0, 0, .ended))
            precondition(session.step == .recognition && session.pull == 0)
            session.release(-104)
            session.release(-140)
            precondition(session.step == .permissions && !session.model.hasMic)
            session.go(.language)
            print("OK Wischrichtung, Abbruch, Umkehr, vertikales Scrollen, Nachlauf und Zugriff")
        }

        private static func logo(in view: NSView) -> VoiceTrace.WaveView? {
            if let wave = view as? VoiceTrace.WaveView { return wave }
            for child in view.subviews {
                if let wave = logo(in: child) { return wave }
            }
            return nil
        }

        private static func check() async throws {
            guard #available(macOS 14.4, *) else { throw CocoaError(.featureUnsupported) }
            let app = NSApplication.shared
            app.setActivationPolicy(.prohibited)
            app.finishLaunching()
            precondition(Bundle.main.bundleIdentifier == "app.whisperless.macos.dev.check")
            let data = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("data")
            precondition(
                data.path == CommandLine.arguments.last && !FileManager.default.fileExists(atPath: data.path))
            let session = SetupSession()
            session.start(in: data)
            let model = session.model
            defer { model.close() }
            let console = CGSessionCopyCurrentDictionary() as? [String: Any]
            let offscreen =
                console?["CGSSessionScreenIsLocked"] as? Bool == true
                || CGDisplayIsAsleep(CGMainDisplayID()) != 0
            if offscreen { print("Display gesperrt oder im Ruhezustand. Nur deckende Ansichten ohne Liquid Glass.") }
            precondition(model.startupError.isEmpty && !model.permissionsReady && !model.speechReady)
            precondition(model.isolated && !model.overlay.enabled && !MacUpdates.shared.available)
            precondition(Set(SetupStep.allCases.map(\.setupID)) == Set(0...Preferences.lastSetupStep))
            let output = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appending(path: "target/spokello-design/\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            print("Bilder: \(output.path)")
            model.prefs.interfaceLanguage = .german
            let original = model.prefs.batchModel
            model.prefs.setLocal(false)
            precondition(!model.prefs.isLocal)
            model.prefs.setLocal(true)
            precondition(original == model.prefs.batchModel)
            checkSwipes(session)
            for (prefix, width, height, dark, reduce) in [
                ("hell", 960, 680, false, false), ("dunkel", 960, 680, true, false),
                ("klein", 858, 575, false, false), ("ruhig", 858, 575, true, true),
                ("gross", 1120, 794, false, false),
            ] {
                let size = NSSize(width: width, height: height)
                let window = makeSpokelloWindow(
                    size: size,
                    content: DevWindow(session: session).environmentObject(model)
                        .environment(\.setupFallback, reduce || offscreen))
                guard let host = window.contentView, let windowView = host.superview,
                    let close = window.standardWindowButton(.closeButton)
                else { throw CocoaError(.coderValueNotFound) }
                window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                window.hasShadow = false
                window.ignoresMouseEvents = true
                if offscreen { window.alphaValue = 0 }
                window.orderBack(nil)
                defer {
                    window.orderOut(nil)
                    window.contentView = nil
                }
                // Only our own test window can be rendered. NSView.cacheDisplay omits system glass.
                var filter: SCContentFilter?
                if !offscreen {
                    try await Task.sleep(for: .milliseconds(150))
                    let own = try await SCShareableContent.currentProcess
                    guard
                        let frame = own.windows.first(where: {
                            $0.windowID == window.windowNumber && $0.owningApplication?.processID == getpid()
                        })
                    else { throw CocoaError(.fileReadNoSuchFile) }
                    filter = SCContentFilter(desktopIndependentWindow: frame)
                }
                let config = SCStreamConfiguration()
                config.width = width * 2
                config.height = height * 2
                config.showsCursor = false
                config.ignoreShadowsSingleWindow = true
                func capture(_ name: String) async throws {
                    let welcome = name == "1" || name.hasSuffix("-1")
                    let overview = name.hasPrefix("7")
                    let settle = overview ? 560 : 350
                    try await Task.sleep(for: .milliseconds(welcome && !reduce && !offscreen ? 1550 : settle))
                    // SwiftUI can keep the outgoing view alive while a spring settles.
                    if !welcome && !overview {
                        for _ in 0..<20 {
                            guard Self.logo(in: host) != nil else { break }
                            try await Task.sleep(for: .milliseconds(30))
                        }
                    }
                    host.layoutSubtreeIfNeeded()
                    window.displayIfNeeded()
                    precondition(host.bounds.size == size && window.frame.size == size)
                    precondition(window.minSize == NSSize(width: 858, height: 575))
                    precondition(window.toolbarStyle == .unified && window.toolbar?.isVisible == true)
                    let button = close.convert(close.bounds, to: nil)
                    // Allow differences between macOS releases, but keep the button clear of the rounded corner.
                    let inset = min(button.minX, size.height - button.maxY) - 5
                    precondition(inset >= button.height / 2)
                    if overview {
                        precondition(Self.logo(in: host).map { $0.size <= 32 } == true)
                    } else if !welcome, Self.logo(in: host) != nil {
                        fputs("Unexpected setup wave in \(prefix)-\(name)\n", stderr)
                        throw CocoaError(.coderInvalidValue)
                    }
                    let bitmap: NSBitmapImageRep
                    if let filter {
                        let image = try await SCScreenshotManager.captureImage(
                            contentFilter: filter, configuration: config)
                        bitmap = NSBitmapImageRep(cgImage: image)
                    } else {
                        guard let rep = windowView.bitmapImageRepForCachingDisplay(in: windowView.bounds) else {
                            throw CocoaError(.fileWriteUnknown)
                        }
                        windowView.cacheDisplay(in: windowView.bounds, to: rep)
                        bitmap = rep
                    }
                    try bitmap.representation(using: .png, properties: [:])!.write(
                        to: output.appendingPathComponent("\(offscreen ? "deckend-" : "")\(prefix)-\(name).png"))
                }
                // Every size starts with a new profile.
                model.prefs.complete = false
                session.showSetup(original: false)
                model.devAccess(false)
                let item = model.local.rows.first { $0.id == original }!
                model.devInstall(item, remove: true)
                precondition(session.step == .language)
                try await capture("1")
                guard let logo = logo(in: host), let bar = logo.wave.sublayers?.first else {
                    throw CocoaError(.coderValueNotFound)
                }
                let start = bar.animation(forKey: "voice")?.beginTime
                precondition((start == nil) == logo.reduced && (!reduce || logo.reduced))
                session.drag(-140)
                try await Task.sleep(for: .milliseconds(70))
                precondition(Self.logo(in: host) === logo && logo.wave.sublayers?.first === bar)
                precondition(bar.animation(forKey: "voice")?.beginTime == start)
                session.release(-140)
                precondition(session.step == .recognition)
                try await capture("2")
                session.setUpLater()
                precondition(model.setupPending && !model.setup && !session.openingOverview)
                model.resumeSetup()
                precondition(model.setup && session.step == .recognition)
                model.prefs.setLocal(false)
                try await capture("2-cloud")
                session.advance()
                precondition(session.step == .permissions && !model.hasMic)
                try await capture("3-start")
                session.advance()
                precondition(model.hasMic && !model.permissionsReady)
                session.release(-130)
                precondition(session.step == .permissions && !model.permissionsReady)
                try await capture("3")
                session.advance()
                precondition(model.permissionsReady && model.permissionTask == nil)
                try await capture("3-ok")
                model.microphoneAccess(test: true)
                precondition(model.metering && model.active == nil)
                session.advance()
                precondition(!model.metering && model.meterTimeout == nil && session.step == .configuration)
                session.release(-130)
                precondition(!model.speechReady && session.step == .configuration)
                try await capture("4-cloud")
                session.advance()
                precondition(model.speechReady && session.step == .practice)
                session.back()
                session.back()
                session.back()
                precondition(session.step == .recognition && model.permissionsReady)
                model.prefs.setLocal(true)
                model.storedProviders = []
                session.advance()
                session.advance()
                precondition(session.step == .configuration && !model.speechReady)
                session.release(-120)
                precondition(session.step == .configuration && !model.speechReady)
                try await capture("4")
                session.advance()
                precondition(model.speechReady && session.step == .practice)
                try await capture("5")
                let key = model.prefs.exerciseKey
                model.practice(key, down: true)
                session.release(-130)
                session.release(130)
                precondition(session.step == .practice)
                precondition(model.practiceActive && model.active == nil)
                model.practice(key, down: false)
                precondition(!model.practiceActive && !model.practiceLabel.isEmpty && !model.busy)
                try await capture("5-satz")
                session.release(-102)
                session.release(-102)
                precondition(session.step == .finish)
                model.setAutostart(true)
                precondition(model.autostart == .enabled)
                model.setAutostart(false)
                try await capture("6")
                session.advance()
                precondition(session.openingOverview && model.ready && model.latest.isEmpty)
                try await capture("7")
                let extra = model.local.rows.first { $0.id == "local/base" && !$0.installed }!
                let active = model.prefs.batchModel
                model.changeLocalModel(extra, remove: false)
                precondition(model.local.downloading == extra.id && model.local.progress == 0)
                model.stopDownload()
                precondition(model.local.shouldStop)
                try await Task.sleep(for: .milliseconds(480))
                precondition(model.local.operation == nil && !model.local.ready(extra.id) && model.notice == nil)
                model.changeLocalModel(extra, remove: false)
                model.local.progress = 0.4
                try await capture("7-download")
                precondition(model.local.progress > 0.4 && model.notice == nil)
                model.local.progress = 1
                precondition(model.local.downloadStatus == tr("Wird geprüft …") && model.notice == nil)
                try await Task.sleep(for: .milliseconds(450))
                precondition(model.local.ready(extra.id) && model.local.downloading == nil)
                precondition(model.notice?.downloadedModel == extra.name && model.prefs.batchModel == active)
                try await capture("7-success")
                model.changeLocalModel(extra, remove: true)
                precondition(model.notice == nil && !model.local.ready(extra.id) && model.ready)
                session.showSetup(original: true)
                precondition(session.original && model.prefs.step == 0)
                session.setUpLater()
                precondition(model.prefs.complete && model.ready && !model.setup)
                if prefix == "klein" {
                    session.showSetup(original: false)
                    model.devAccess(false)
                    for language in AppLanguage.allCases where language != .system && language != .german {
                        model.prefs.interfaceLanguage = language
                        precondition(
                            AppLanguage.current == language && tr("Später einrichten") != "Später einrichten")
                        try await capture(language.rawValue + "-1")
                        session.advance()
                        try await capture(language.rawValue + "-2")
                        session.back()
                    }
                    model.prefs.interfaceLanguage = .german
                }
                print("OK \(prefix) \(width) × \(height)")
            }
            precondition(!model.metering && model.active == nil && model.latest.isEmpty)
        }
    }
#endif
