import CoreAudio
import Foundation

struct MeetingHint: Hashable {
    let app: String
    let isBrowser: Bool
    let bundleID: String

    private static let apps = [
        "us.zoom.xos": "Zoom", "com.microsoft.teams2": "Microsoft Teams", "com.microsoft.teams": "Microsoft Teams",
        "com.cisco.webexmeetingsapp": "Webex", "Cisco-Systems.Spark": "Webex", "com.apple.FaceTime": "FaceTime",
        "com.tinyspeck.slackmacgap": "Slack", "com.hnc.Discord": "Discord", "net.whatsapp.WhatsApp": "WhatsApp",
        "net.whatsapp.WhatsAppDesktop": "WhatsApp", "org.whispersystems.signal-desktop": "Signal",
        "ru.keepcoder.Telegram": "Telegram", "org.telegram.desktop": "Telegram",
    ]
    private static let browsers = [
        "com.apple.Safari": "Safari", "com.apple.SafariTechnologyPreview": "Safari Technology Preview",
        "com.google.Chrome": "Google Chrome", "org.chromium.Chromium": "Chromium", "org.mozilla.firefox": "Firefox",
        "app.zen-browser.zen": "Zen", "org.mozilla.firefoxdeveloperedition": "Firefox Developer Edition",
        "org.mozilla.nightly": "Firefox Nightly", "com.duckduckgo.macos.browser": "DuckDuckGo",
        "com.microsoft.edgemac": "Microsoft Edge", "com.brave.Browser": "Brave", "company.thebrowser.Browser": "Arc",
        "com.vivaldi.Vivaldi": "Vivaldi", "com.operasoftware.Opera": "Opera",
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
        let key = helpers[parent]?.lowercased() ?? parent
        guard !excluded.contains(where: { [id, parent, key].contains($0.lowercased()) }) else { return nil }
        if let entry = apps.first(where: { $0.key.lowercased() == key })
            ?? browsers.first(where: { $0.key.lowercased() == key })
        {
            return Self(app: entry.value, isBrowser: browsers[entry.key] != nil, bundleID: entry.key)
        }
        guard let entry = included.first(where: { $0.key.lowercased() == key }) else { return nil }
        let name = entry.value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        return Self(app: String(name.prefix(64)), isBrowser: false, bundleID: entry.key)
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

/// The first sample is a baseline. Prompts are offered once per app, including its helper processes.
struct MeetingHintState {
    static let delay: TimeInterval = 3
    private var initial = true
    private var heldUntil: [String: TimeInterval] = [:]
    private var pendingSince: TimeInterval = 0
    private(set) var pending: MeetingHint?
    private(set) var shown: MeetingHint?

    mutating func update(_ active: Set<MeetingHint>, now: TimeInterval) {
        let apps = Set(active.map(\.group))
        if let shown, !apps.contains(shown.group) { self.shown = nil }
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
            return $0.bundleID < $1.bundleID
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
final class MeetingDetection {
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
        source.start { [weak self, weak source] previous, hint in
            DispatchQueue.main.async { [weak self, weak source] in
                guard let self, let source, self.observer === source else { return }
                // A later call may start while the first app still holds its microphone.
                if previous != nil, hint != nil {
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
    private let queue = DispatchQueue(label: "Whisperless.meeting.hints", qos: .utility)
    private var properties = Set<AudioProperty>()
    private var state = MeetingHintState()
    private var receive: ((MeetingHint?, MeetingHint?) -> Void)?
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

    func start(receive: @escaping (MeetingHint?, MeetingHint?) -> Void) {
        queue.async {
            self.receive = receive
            self.refresh()
        }
    }

    func stop() {
        queue.async {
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
                receive(previous, nil)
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
        let active = Set(
            processes.compactMap { id -> MeetingHint? in
                guard AudioProperty(id, kAudioProcessPropertyIsRunningInput).number() == 1,
                    let pid = AudioProperty(id, kAudioProcessPropertyPID).number(), pid != getpid(),
                    let bundle = AudioProperty(id, kAudioProcessPropertyBundleID).bundle()
                else { return nil }
                return MeetingHint.match(
                    bundle, pid: pid_t(bitPattern: pid), excluding: excluded, including: included)
            })
        let previous = state
        state.update(active, now: ProcessInfo.processInfo.systemUptime)
        if state.shown != previous.shown { receive(previous.shown, state.shown) }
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
