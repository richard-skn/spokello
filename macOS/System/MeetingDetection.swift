import AppKit
import Carbon.HIToolbox
import Combine
import CoreAudio
import Foundation

struct MeetingHint: Hashable {
    let app: String
    let isBrowser: Bool
    let bundleID: String
    // Only a native input process can own a one-shot recording. Never persist it.
    var inputPID: pid_t?

    private static let apps = [
        "us.zoom.xos": "Zoom", "com.microsoft.teams2": "Microsoft Teams", "com.microsoft.teams": "Microsoft Teams",
        "com.cisco.webexmeetingsapp": "Webex", "Cisco-Systems.Spark": "Webex", "com.apple.FaceTime": "FaceTime",
        "com.tinyspeck.slackmacgap": "Slack", "com.hnc.Discord": "Discord", "net.whatsapp.WhatsApp": "WhatsApp",
        "net.whatsapp.WhatsAppDesktop": "WhatsApp", "org.whispersystems.signal-desktop": "Signal",
        "ru.keepcoder.Telegram": "Telegram", "org.telegram.desktop": "Telegram",
        "org.jitsi.jitsi-meet": "Jitsi Meet", "com.citrixonline.GoToMeeting": "GoTo Meeting",
    ]
    static let browsers = [
        "com.apple.Safari": "Safari", "com.apple.SafariTechnologyPreview": "Safari Technology Preview",
        "com.google.Chrome": "Google Chrome", "org.chromium.Chromium": "Chromium", "org.mozilla.firefox": "Firefox",
        "app.zen-browser.zen": "Zen", "org.mozilla.firefoxdeveloperedition": "Firefox Developer Edition",
        "org.mozilla.nightly": "Firefox Nightly", "com.duckduckgo.macos.browser": "DuckDuckGo",
        "com.microsoft.edgemac": "Microsoft Edge", "com.brave.Browser": "Brave", "company.thebrowser.Browser": "Arc",
        "com.vivaldi.Vivaldi": "Vivaldi", "com.operasoftware.Opera": "Opera",
        "com.google.Chrome.beta": "Chrome Beta", "com.google.Chrome.dev": "Chrome Dev",
        "com.google.Chrome.canary": "Chrome Canary", "com.microsoft.edgemac.Beta": "Edge Beta",
        "com.microsoft.edgemac.Dev": "Edge Dev", "com.microsoft.edgemac.Canary": "Edge Canary",
        "com.brave.Browser.beta": "Brave Beta", "com.brave.Browser.nightly": "Brave Nightly",
        "company.thebrowser.dia": "Dia", "net.librewolf.librewolf": "LibreWolf",
        "com.operasoftware.OperaGX": "Opera GX", "net.imput.helium": "Helium",
    ]
    private static let helpers = [
        "com.apple.avconferenced": "com.apple.FaceTime", "us.zoom.zoomhybridconf": "us.zoom.xos",
        "com.microsoft.teams2.webview": "com.microsoft.teams2",
    ]

    private static let sharedHelpers = [
        "com.apple.webkit.gpu": "WebKit", "com.apple.webkit.webcontent": "WebKit",
        "com.apple.webkit.webcontent.enhancedsecurity": "WebKit", "org.mozilla.plugincontainer": "Firefox / Zen",
    ]

    static func match(
        _ bundle: String, pid: pid_t? = nil, excluding excluded: Set<String>,
        including included: [String: String] = [:]
    ) -> Self? {
        if let pid, pid <= 0 || pid == getpid() { return nil }
        guard !bundle.isEmpty else { return nil }
        let id = bundle.lowercased()
        let own = Bundle.main.bundleIdentifier?.lowercased() ?? "app.whisperless.macos"
        guard id != own, !id.hasPrefix(own + ".") else { return nil }
        // Shared browser processes do not identify their host. Never guess a host across exclusions.
        if let name = sharedHelpers[id] {
            return excluded.isEmpty ? Self(app: name, isBrowser: true, bundleID: bundle) : nil
        }
        let parts = id.split(separator: ".", omittingEmptySubsequences: false)
        let parent = parts.prefix(while: { $0 != "helper" }).joined(separator: ".")
        // A standalone Chromium web app can be reported with its own bundle ID.
        // Resolve only known browser parents and well-formed extension IDs.
        if let split = parent.range(of: ".app.", options: .backwards) {
            let host = String(parent[..<split.lowerBound])
            let code = parent[split.upperBound...]
            if code.utf8.count == 32, code.utf8.allSatisfy({ (97...112).contains($0) }),
                let browser = browsers.first(where: { $0.key.lowercased() == host })
            {
                guard !excluded.contains(where: { [id, parent, host].contains($0.lowercased()) }) else { return nil }
                let name = code == "kjgfgldnnfoeklkmfkjfagphfepbbdan" ? "Google Meet" : browser.value
                return Self(app: name, isBrowser: true, bundleID: name == "Google Meet" ? parent : browser.key)
            }
        }
        let key = helpers[parent]?.lowercased() ?? parent
        guard !excluded.contains(where: { [id, parent, key].contains($0.lowercased()) }) else { return nil }
        if let entry = apps.first(where: { $0.key.lowercased() == key })
            ?? browsers.first(where: { $0.key.lowercased() == key })
        {
            let browser = browsers[entry.key] != nil
            return Self(app: entry.value, isBrowser: browser, bundleID: entry.key, inputPID: browser ? nil : pid)
        }
        guard let entry = included.first(where: { $0.key.lowercased() == key }) else { return nil }
        let name = entry.value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        // Registering a browser's web app explicitly must not promote it to
        // a native recording source. Respect the host's exclusions as well.
        let hosts = browsers.keys.map { $0.lowercased() }.filter { key.hasPrefix($0 + ".") }
        let shared = sharedHelpers.keys.contains { key == $0 || key.hasPrefix($0 + ".") }
        guard !shared || excluded.isEmpty, !excluded.contains(where: { hosts.contains($0.lowercased()) })
        else { return nil }
        let browser = !hosts.isEmpty || shared
        return Self(app: String(name.prefix(64)), isBrowser: browser, bundleID: entry.key, inputPID: browser ? nil : pid)
    }

    /// Only after an opt-in and a sustained input signal from this exact browser.
    /// Never ask the address bar for text or inspect sibling tabs or page contents.
    func activeAddress() -> String? {
        guard isBrowser, Self.browsers[bundleID] != nil, !Task.isCancelled, AXIsProcessTrusted(),
            !IsSecureEventInputEnabled(), let front = NSWorkspace.shared.frontmostApplication,
            front.bundleIdentifier == bundleID
        else { return nil }
        let pid = front.processIdentifier
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.08)
        guard let window = app.element(kAXFocusedWindowAttribute), window.belongs(to: pid) else { return nil }
        AXUIElementSetMessagingTimeout(window, 0.08)
        var address = window.attribute(kAXDocumentAttribute)
        if address == nil, var cursor = app.element(kAXFocusedUIElementAttribute) {
            for _ in 0..<12 {
                guard !Task.isCancelled, cursor.belongs(to: pid), !CFEqual(cursor, window) else { break }
                AXUIElementSetMessagingTimeout(cursor, 0.08)
                if cursor.attribute(kAXRoleAttribute) as? String == "AXWebArea" {
                    if let owner = cursor.element(kAXWindowAttribute), CFEqual(owner, window) {
                        address = cursor.attribute(kAXURLAttribute)
                    }
                    break
                }
                guard let parent = cursor.element(kAXParentAttribute) else { break }
                cursor = parent
            }
        }
        guard !Task.isCancelled, let raw = (address as? URL)?.absoluteString ?? (address as? String),
            raw.hasPrefix("https://"), raw.utf8.count <= 8192, !IsSecureEventInputEnabled(),
            NSWorkspace.shared.frontmostApplication == front,
            let current = app.element(kAXFocusedWindowAttribute), CFEqual(window, current)
        else { return nil }
        return String(raw.prefix { $0 != "?" && $0 != "#" })
    }

    static func automaticChoices(excluding excluded: [String], including included: [String: String]) -> [MeetingHint]
    {
        let ids = Set(apps.keys).union(included.keys)
        let choices = ids.compactMap { match($0, excluding: Set(excluded), including: included) }.filter {
            !$0.isBrowser
        }
        var groups = Set<String>()
        return choices.sorted { ($0.app, $0.bundleID) < ($1.app, $1.bundleID) }.filter {
            groups.insert($0.group).inserted
        }
    }

    var group: String {
        if Self.apps[bundleID] != nil || Self.sharedHelpers[bundleID.lowercased()] != nil { return app }
        return bundleID.lowercased()
    }
}

/// The inspector receives categories only, never an app, process or address.
enum MeetingSignal: Equatable {
    case checking, unavailable, quiet, unknownApp, excluded, baseline, recent, pending
    case detected(browser: Bool)
}

/// The first sample is a baseline. Prompts are offered once per app, including its helper processes.
struct MeetingHintState {
    enum Change: Equatable {
        case hint(MeetingHint)
        case ended
    }

    static let delay: TimeInterval = 3
    private var initial = true
    private var activeAtStart = Set<String>()
    private var heldUntil: [String: TimeInterval] = [:]
    private var pendingSince: TimeInterval = 0
    private(set) var pending: MeetingHint?
    private(set) var shown: MeetingHint?
    private(set) var inputs = Set<MeetingHint>()

    func signal(ifEmpty reason: MeetingSignal) -> MeetingSignal {
        if let shown { return .detected(browser: shown.isBrowser) }
        if pending != nil { return .pending }
        if inputs.isEmpty { return reason }
        return activeAtStart.isEmpty ? .recent : .baseline
    }

    // Hint priority can change while an authorized call is still running.
    // Once recording, follow its exact source until it disappears.
    func change(since previous: MeetingHint?, recording: MeetingHint?) -> Change? {
        if let recording { return inputs.contains(recording) ? nil : .ended }
        guard previous != shown else { return nil }
        return shown.map(Change.hint) ?? .ended
    }

    mutating func update(_ active: Set<MeetingHint>, now: TimeInterval) {
        inputs = active
        let apps = Set(active.map(\.group))
        if initial { activeAtStart = apps } else { activeAtStart.formIntersection(apps) }
        if let shown, !active.contains(shown) { self.shown = nil }
        heldUntil = heldUntil.filter { $0.value > now }
        for (app, until) in heldUntil where until == .infinity && !apps.contains(app) {
            heldUntil[app] = now + 120
        }
        for app in apps where initial || heldUntil[app] != nil {
            heldUntil[app] = .infinity
        }
        initial = false
        let next = active.filter { heldUntil[$0.group] == nil }.min {
            if $0.isBrowser != $1.isBrowser { return !$0.isBrowser }
            return ($0.bundleID, $0.inputPID ?? 0) < ($1.bundleID, $1.inputPID ?? 0)
        }
        if next != pending {
            pending = next
            pendingSince = now
        } else if let next, now - pendingSince >= Self.delay {
            shown = next
            for app in apps { heldUntil[app] = .infinity }
            pending = nil
        }
    }
}

@MainActor
final class MeetingDetection: ObservableObject {
    enum Notice { case waiting, pageOpen, busy, offered, site, genericBrowser }
    @Published private(set) var signal = MeetingSignal.checking
    @Published var notice = Notice.waiting

    static var supported: Bool {
        guard #available(macOS 14.2, *) else { return false }
        var address = AudioProperty.processes.address
        return AudioObjectHasProperty(AudioProperty.processes.id, &address)
    }

    private var observer: MeetingInputObserver?
    private var receive: ((MeetingHint?) -> Void)?

    deinit { observer?.stop() }

    func start(
        excluding bundles: [String], including included: [String: String] = [:],
        recording: @escaping () -> MeetingHint?,
        receive: @escaping (MeetingHint?) -> Void
    ) {
        let excluded = Set(bundles.map { $0.lowercased() })
        if observer?.excluded == excluded && observer?.included == included {
            self.receive = receive
            return
        }
        stop()
        guard Self.supported else { return }
        let source = MeetingInputObserver(excluding: excluded, including: included)
        observer = source
        self.receive = receive
        source.start(report: { [weak self, weak source] signal in
            DispatchQueue.main.async { [weak self, weak source] in
                guard let self, let source, self.observer === source, self.signal != signal else { return }
                self.signal = signal
            }
        }) { [weak self, weak source] previous, snapshot in
            DispatchQueue.main.async { [weak self, weak source] in
                guard let self, let source, self.observer === source,
                    let change = snapshot.change(since: previous, recording: recording())
                else { return }
                self.notice = .waiting
                guard case .hint(let hint) = change else {
                    self.receive?(nil)
                    return
                }
                // A later call may start while the first app still holds its microphone.
                if previous != nil {
                    self.receive?(nil)
                    guard self.observer === source else { return }
                }
                self.receive?(hint)
            }
        }
    }

    func stop() {
        guard let observer else { return }
        self.observer = nil
        observer.stop()
        signal = .checking
        notice = .waiting
        let close = receive
        receive = nil
        close?(nil)
    }
}

private struct AudioProperty: Hashable {
    static let processes = Self(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList)
    static let devices = Self(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDevices)
    static let restarted = Self(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyServiceRestarted)

    let id: AudioObjectID
    let selector: AudioObjectPropertySelector

    init(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) {
        self.id = id
        self.selector = selector
    }

    var address: AudioObjectPropertyAddress {
        .init(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    func objects() -> Set<AudioObjectID>? {
        var property = address
        var size: UInt32 = 0
        let stride = UInt32(MemoryLayout<AudioObjectID>.stride)
        guard AudioObjectGetPropertyDataSize(id, &property, 0, nil, &size) == noErr, size % stride == 0 else {
            return nil
        }
        if size == 0 { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size / stride))
        guard AudioObjectGetPropertyData(id, &property, 0, nil, &size, &ids) == noErr, size % stride == 0,
            size / stride <= ids.count
        else { return nil }
        return Set(ids.prefix(Int(size / stride)))
    }

    func number() -> UInt32? {
        var property = address
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout.size(ofValue: value))
        guard AudioObjectGetPropertyData(id, &property, 0, nil, &size, &value) == noErr,
            size == MemoryLayout.size(ofValue: value)
        else { return nil }
        return value
    }

    func bundle() -> String? {
        var property = address
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout.size(ofValue: value))
        guard AudioObjectGetPropertyData(id, &property, 0, nil, &size, &value) == noErr,
            size == MemoryLayout.size(ofValue: value)
        else { return nil }
        return value?.takeRetainedValue() as String?
    }
}

/// All Core Audio reads, listener changes and timers run on a single serial queue.
private final class MeetingInputObserver {
    let excluded: Set<String>
    let included: [String: String]
    private let queue = DispatchQueue(label: "Spokello.meeting.hints", qos: .utility)
    private var properties = Set<AudioProperty>()
    private var state = MeetingHintState()
    private var report: ((MeetingSignal) -> Void)?
    private var receive: ((MeetingHint?, MeetingHintState) -> Void)?
    private var scheduled = false
    private var confirmation: DispatchWorkItem?
    // Keep the same Objective-C block identity on add/remove. A bridged Swift closure is reboxed per call.
    private typealias Listener = @convention(block) (UInt32, UnsafePointer<AudioObjectPropertyAddress>) -> Void
    private typealias Registration =
        @convention(c) (
            AudioObjectID, UnsafePointer<AudioObjectPropertyAddress>, DispatchQueue?, @escaping Listener
        ) -> OSStatus
    private lazy var listener: Listener = { [weak self] count, addresses in
        guard let self, self.receive != nil else { return }
        if UnsafeBufferPointer(start: addresses, count: Int(count)).contains(where: {
            $0.mSelector == kAudioHardwarePropertyServiceRestarted
        }) {
            self.listen(to: [])
        }
        guard !self.scheduled else { return }
        self.scheduled = true
        self.queue.asyncAfter(deadline: .now() + .milliseconds(200)) { [weak self] in
            self?.scheduled = false
            self?.refresh()
        }
    }

    init(excluding excluded: Set<String>, including included: [String: String]) {
        self.excluded = excluded
        self.included = included
    }

    func start(
        report: @escaping (MeetingSignal) -> Void,
        receive: @escaping (MeetingHint?, MeetingHintState) -> Void
    ) {
        queue.async {
            self.report = report
            self.receive = receive
            self.refresh()
        }
    }

    func stop() {
        queue.async {
            self.report = nil
            self.receive = nil
            self.confirmation?.cancel()
            self.listen(to: [])
        }
    }

    private func listen(to wanted: Set<AudioProperty>) {
        let add: Registration = AudioObjectAddPropertyListenerBlock
        let remove: Registration = AudioObjectRemovePropertyListenerBlock
        for item in properties.subtracting(wanted) {
            var address = item.address
            _ = remove(item.id, &address, queue, listener)
            properties.remove(item)
        }
        for item in wanted.subtracting(properties) {
            var address = item.address
            if add(item.id, &address, queue, listener) == noErr {
                properties.insert(item)
            }
        }
    }

    private func refresh(retry: Bool = true) {
        guard let receive else { return }
        let system: Set<AudioProperty> = [.processes, .devices, .restarted]
        if properties.isEmpty { listen(to: system) }
        guard let processes = AudioProperty.processes.objects() else {
            // A process may exit between Core Audio's size and data calls.
            if retry {
                queue.asyncAfter(deadline: .now() + .milliseconds(400)) { [weak self] in
                    self?.refresh(retry: false)
                }
            } else {
                confirmation?.cancel()
                let previous = state.shown
                state = MeetingHintState()
                report?(.unavailable)
                receive(previous, state)
            }
            return
        }
        // Some systems omit input-only notifications. General I/O changes just trigger a fresh input check.
        var wanted = system
        for id in processes {
            wanted.insert(AudioProperty(id, kAudioProcessPropertyIsRunningInput))
            wanted.insert(AudioProperty(id, kAudioProcessPropertyIsRunning))
        }
        for id in AudioProperty.devices.objects() ?? [] {
            wanted.insert(AudioProperty(id, kAudioDevicePropertyDeviceIsRunningSomewhere))
        }
        listen(to: wanted)
        var empty: MeetingSignal = properties.contains(.processes) ? .quiet : .unavailable
        let active = Set(
            processes.compactMap { id -> MeetingHint? in
                guard let input = AudioProperty(id, kAudioProcessPropertyIsRunningInput).number() else {
                    if empty == .quiet { empty = .unavailable }
                    return nil
                }
                guard input == 1 else { return nil }
                guard let pid = AudioProperty(id, kAudioProcessPropertyPID).number() else {
                    if empty == .quiet { empty = .unavailable }
                    return nil
                }
                guard pid != getpid() else { return nil }
                guard let bundle = AudioProperty(id, kAudioProcessPropertyBundleID).bundle() else {
                    if empty == .quiet { empty = .unavailable }
                    return nil
                }
                let owner = pid_t(bitPattern: pid)
                let hint = MeetingHint.match(bundle, pid: owner, excluding: excluded, including: included)
                if hint == nil && empty != .excluded {
                    // Classify an exclusion using only the metadata already read for this signal.
                    let blocked = !excluded.isEmpty
                        && MeetingHint.match(bundle, pid: owner, excluding: [], including: included) != nil
                    empty = blocked ? .excluded : .unknownApp
                }
                return hint
            })
        let previous = state
        state.update(active, now: ProcessInfo.processInfo.systemUptime)
        report?(state.signal(ifEmpty: empty))
        if state.shown != previous.shown || !previous.inputs.isSubset(of: active) {
            receive(previous.shown, state)
        }
        if state.pending != previous.pending {
            confirmation?.cancel()
            if state.pending != nil {
                let check = DispatchWorkItem { [weak self] in self?.refresh() }
                confirmation = check
                queue.asyncAfter(deadline: .now() + MeetingHintState.delay, execute: check)
            }
        }
    }
}
