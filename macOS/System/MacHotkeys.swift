import AppKit
import Carbon.HIToolbox

/// Register on the main thread. Normal shortcuts use Carbon, without a keyboard monitor.
final class MacHotkeys {
    struct Binding: Equatable {
        let id: Int
        let keyCode: UInt16
        let modifiers: NSEvent.ModifierFlags
    }

    var onKey: (Int, Bool, TimeInterval) -> Void = { _, _, _ in }
    var onEscape: () -> Void = {}
    var onModifierCancelled: ((Int) -> Void)?

    private var handler: EventHandlerRef?
    private var keys: [MacChord: (key: RegisteredKey, id: Int)] = [:]
    private var held = Set<Int>()
    private var escape: RegisteredKey?
    private var heldEscape: (key: RegisteredKey, id: Int)?
    private var escapeMonitor: KeyMonitor?
    private var modifierIDs: [UInt16: Int] = [:]
    private var flags: KeyMonitor?
    private var chordMonitor: KeyMonitor?
    private var modifier = ModifierSequence()
    private var delay: (timer: Timer, pressed: TimeInterval)?

    static var modifierPermissionError: String {
        tr("Einzelne Sondertasten brauchen die Freigabe zum Einfügen oder die Eingabeüberwachung.")
    }

    static func validated(_ bindings: [Binding]) throws -> [MacChord: Int] {
        var result: [MacChord: Int] = [:]
        for binding in bindings {
            let chord = try MacChord(binding)
            guard result[chord] == nil, !result.values.contains(binding.id) else {
                throw ShortcutError(tr("Jedes Kürzel und jeder Modus darf nur einmal vorkommen."))
            }
            result[chord] = binding.id
        }
        return result
    }

    func install(_ bindings: [Binding]) throws {
        let requested = try Self.validated(bindings)
        guard held.isEmpty, modifier.active == nil else {
            throw ShortcutError(tr("Lass zuerst das aktive Tastenkürzel los."))
        }
        var singles: [UInt16: Int] = [:]
        for (chord, id) in requested where chord.isModifier { singles[chord.code] = id }
        if !singles.isEmpty && !AXIsProcessTrusted() && !CGPreflightListenEventAccess() {
            throw ShortcutError(Self.modifierPermissionError)
        }
        if handler == nil { try registerHandler() }
        let next = try Self.updated(
            requested, previous: keys, reserved: MacChord.systemShortcuts(),
            register: RegisteredKey.init)
        if singles.isEmpty {
            flags = nil
        } else {
            try startModifierMonitoring()
        }
        modifierIDs = singles
        keys = next
    }

    // Retain old registrations until every new one succeeds. ARC rolls back partial sets.
    static func updated<Key>(
        _ requested: [MacChord: Int], previous: [MacChord: (key: Key, id: Int)],
        reserved: Set<MacChord>, register: (MacChord) throws -> Key
    )
        throws -> [MacChord: (key: Key, id: Int)]
    {
        var next: [MacChord: (key: Key, id: Int)] = [:]
        // Report the first conflict in the same order as the shortcut list.
        for (chord, id) in requested.sorted(by: { $0.value < $1.value }) where !chord.isModifier {
            guard !reserved.contains(chord) else {
                throw ShortcutError(tr("macOS verwendet dieses Tastenkürzel bereits."))
            }
            next[chord] = (try previous[chord]?.key ?? register(chord), id)
        }
        return next
    }

    func setEscapeEnabled(_ enabled: Bool, for id: Int? = nil) {
        guard enabled else {
            escape = nil
            heldEscape = nil
            escapeMonitor = nil
            return
        }
        guard escape == nil, escapeMonitor == nil else { return }
        if handler != nil { escape = try? RegisteredKey(.escape) }
        // In hold mode the original modifiers are still depressed at cancellation time.
        if let id, held.contains(id), let chord = keys.first(where: { $0.value.id == id })?.key,
            let modified = chord.cancellation, !MacChord.systemShortcuts().contains(modified),
            let registered = try? RegisteredKey(modified)
        {
            heldEscape = (registered, id)
        }
        if escape == nil {
            escapeMonitor = KeyMonitor(.keyDown) { [weak self] event in
                guard !event.isARepeat, event.keyCode == kVK_Escape,
                    event.modifierFlags.intersection(MacChord.mask).isEmpty
                else { return }
                self?.onEscape()
            }
        }
    }

    /// Interrupt an unfinished gesture on sleep, screen lock or user switch without emitting a key-up.
    func resetInput() {
        setEscapeEnabled(false)
        clearDelay()
        modifier = ModifierSequence()
        held.removeAll()
    }

    var modifiersPaused: Bool { flags == nil && !modifierIDs.isEmpty }

    func startModifierMonitoring() throws {
        guard flags == nil else { return }
        guard let monitor = KeyMonitor(.flagsChanged, { [weak self] in self?.modifierChanged($0) }) else {
            throw ShortcutError(tr("Einzelne Sondertasten sind derzeit nicht verfügbar."))
        }
        flags = monitor
    }

    // A revoked passive monitor cannot deliver its pending key-up. Leave Carbon keys alone.
    func stopModifierMonitoring() -> Bool {
        guard flags != nil else { return false }
        flags = nil
        clearDelay()
        modifier = ModifierSequence()
        held.subtract(modifierIDs.values)
        return true
    }

    func uninstall() {
        resetInput()
        flags = nil
        modifierIDs.removeAll()
        keys.removeAll()
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }

    deinit { uninstall() }

    private func registerHandler() throws {
        var types = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, context in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                var token = EventHotKeyID()
                guard
                    GetEventParameter(
                        event, EventParamName(kEventParamDirectObject),
                        EventParamType(typeEventHotKeyID), nil,
                        MemoryLayout<EventHotKeyID>.size, nil, &token) == noErr,
                    token.signature == RegisteredKey.signature
                else { return OSStatus(eventNotHandledErr) }
                let owner = Unmanaged<MacHotkeys>.fromOpaque(context).takeUnretainedValue()
                let down = GetEventKind(event) == kEventHotKeyPressed
                if owner.escape?.token == token.id || owner.heldEscape?.key.token == token.id {
                    if down { owner.onEscape() }
                } else if let id = owner.keys.values.first(where: { $0.key.token == token.id })?.id {
                    if down { owner.apply(owner.modifier.cancel()) }
                    owner.deliver(id, down, at: GetEventTime(event))
                } else {
                    return OSStatus(eventNotHandledErr)
                }
                return noErr
            }, types.count, &types, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard status == noErr else { throw ShortcutError(tr("Tastenkürzel konnten nicht aktiviert werden.")) }
    }

    private func deliver(_ id: Int, _ down: Bool, at timestamp: TimeInterval) {
        let changed = down ? held.insert(id).inserted : held.remove(id) != nil
        if !down, heldEscape?.id == id { heldEscape = nil }
        if changed { onKey(id, down, timestamp) }
    }

    // A small grace period keeps an ordinary Option chord from starting a recording.
    private func modifierChanged(_ event: NSEvent) {
        guard flags != nil else { return }
        apply(
            modifier.change(event.keyCode, flags: event.modifierFlags, id: modifierIDs[event.keyCode]),
            at: event.timestamp)
    }

    @discardableResult
    func waitForSecondTap(_ id: Int, _ action: @escaping () -> Void) -> DispatchWorkItem {
        let item = DispatchWorkItem(block: action)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) { [weak self] in
            guard let self, !item.isCancelled else { return }
            // A second modifier press may still be waiting for the chord grace period.
            if self.delay != nil && self.modifier.active?.id == id {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.16, execute: item)
            } else {
                item.perform()
            }
        }
        return item
    }

    private func apply(_ action: ModifierSequence.Action, at timestamp: TimeInterval = 0) {
        switch action {
        case .ignore: break
        case .cancel(let id):
            clearDelay()
            if held.remove(id) != nil {
                if let onModifierCancelled { onModifierCancelled(id) } else { onEscape() }
            }
        case .release(let id):
            // Starting the microphone can block the first callback. Measure a tap by its actual events.
            let pressed = delay?.pressed
            clearDelay()
            if let pressed { deliver(id, true, at: pressed) }
            deliver(id, false, at: timestamp)
        case .press(let id):
            chordMonitor = KeyMonitor([.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]) {
                [weak self] _ in
                guard let self else { return }
                self.apply(self.modifier.cancel())
            }
            guard chordMonitor != nil else {
                apply(modifier.cancel())
                return
            }
            let timer = Timer(timeInterval: 0.15, repeats: false) { [weak self] timer in
                guard let self, self.delay?.timer === timer else { return }
                self.delay = nil
                self.deliver(id, true, at: timestamp)
            }
            delay = (timer, timestamp)
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    private func clearDelay() {
        delay?.timer.invalidate()
        delay = nil
        chordMonitor = nil
    }
}

/// Treat a cancelled combination as one gesture until all modifiers have been released.
struct ModifierSequence {
    enum Action: Equatable {
        case ignore
        case press(Int)
        case release(Int)
        case cancel(Int)
    }
    private(set) var active: (code: UInt16, id: Int)?
    private var blocked = false

    mutating func change(_ code: UInt16, flags: NSEvent.ModifierFlags, id: Int?) -> Action {
        let flags = flags.intersection(MacChord.mask)
        if flags.isEmpty {
            let previous = active
            self = Self()
            guard let previous else { return .ignore }
            return previous.code == code ? .release(previous.id) : .cancel(previous.id)
        }
        if blocked { return .ignore }
        if let active {
            if active.code == code && flags == MacChord.modifier(for: code) { return .ignore }
            return cancel()
        }
        guard let id, flags == MacChord.modifier(for: code) else {
            blocked = true
            return .ignore
        }
        active = (code, id)
        return .press(id)
    }

    mutating func cancel() -> Action {
        guard let active else { return .ignore }
        self.active = nil
        blocked = true
        return .cancel(active.id)
    }
}

private struct ShortcutError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

struct MacChord: Hashable {
    static let mask: NSEvent.ModifierFlags = [.command, .control, .option, .shift, .function]
    static let escape = MacChord(code: UInt16(kVK_Escape), flags: 0)
    let code: UInt16
    let flags: UInt32
    var isModifier: Bool { Self.modifier(for: code) != nil }
    var cancellation: MacChord? {
        // Leave the system's Force Quit shortcut and variations of it alone.
        let reserved = UInt32(cmdKey | optionKey)
        guard flags != 0, flags & reserved != reserved else { return nil }
        return MacChord(code: UInt16(kVK_Escape), flags: flags)
    }

    static func modifier(for code: UInt16) -> NSEvent.ModifierFlags? {
        switch Int(code) {
        case kVK_Option, kVK_RightOption: return .option
        case kVK_Function: return .function
        default: return nil
        }
    }

    private init(code: UInt16, flags: UInt32) {
        self.code = code
        self.flags = flags
    }

    init(_ binding: MacHotkeys.Binding) throws {
        let key = Int(binding.keyCode)
        var modifiers = binding.modifiers.intersection(Self.mask)
        if let single = Self.modifier(for: binding.keyCode) {
            guard modifiers.isEmpty || modifiers == single else {
                throw ShortcutError(
                    tr("Wähle Option oder Fn einzeln oder kombiniere Option mit einer weiteren Taste."))
            }
            self.init(code: binding.keyCode, flags: 0)
            return
        }
        let functionKey = [
            kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8,
            kVK_F9, kVK_F10, kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15,
            kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
        ].contains(key)
        if functionKey { modifiers.remove(.function) }
        guard key <= 127, !(kVK_Command...kVK_RightControl).contains(key), key != kVK_RightCommand,
            !modifiers.contains(.function),
            functionKey || !modifiers.intersection([.option, .command, .control]).isEmpty
        else { throw ShortcutError(tr("Wähle ein Kürzel mit ⌘, ⌃ oder ⌥ oder eine Funktionstaste.")) }
        var carbon = 0
        if modifiers.contains(.command) { carbon |= cmdKey }
        if modifiers.contains(.control) { carbon |= controlKey }
        if modifiers.contains(.option) { carbon |= optionKey }
        if modifiers.contains(.shift) { carbon |= shiftKey }
        self.init(code: binding.keyCode, flags: UInt32(carbon))
    }

    fileprivate static func systemShortcuts() -> Set<MacChord> {
        var values: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&values) == noErr,
            let rows = values?.takeRetainedValue() as? [[String: Any]]
        else { return [] }
        return Set(
            rows.compactMap { row in
                guard row[kHISymbolicHotKeyEnabled] as? Bool == true,
                    let code = row[kHISymbolicHotKeyCode] as? UInt16,
                    let flags = row[kHISymbolicHotKeyModifiers] as? UInt32
                else { return nil }
                return MacChord(code: code, flags: flags)
            })
    }
}

private final class RegisteredKey {
    static let signature: OSType = 0x5748_4C53
    private static var next: UInt32 = 0
    let token: UInt32
    private let ref: EventHotKeyRef

    init(_ chord: MacChord) throws {
        Self.next &+= 1
        token = Self.next
        var hotkey: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(chord.code), chord.flags,
            EventHotKeyID(signature: Self.signature, id: token), GetApplicationEventTarget(),
            OptionBits(kEventHotKeyExclusive), &hotkey)
        guard status == noErr, let hotkey else {
            throw ShortcutError(tr("Dieses Tastenkürzel ist belegt oder wird von macOS nicht unterstützt."))
        }
        ref = hotkey
    }

    deinit { UnregisterEventHotKey(ref) }
}

private final class KeyMonitor {
    private let global: Any
    private let local: Any

    init?(_ mask: NSEvent.EventTypeMask, _ read: @escaping (NSEvent) -> Void) {
        guard let outside = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: read) else { return nil }
        guard
            let inside = NSEvent.addLocalMonitorForEvents(
                matching: mask,
                handler: { event in
                    read(event)
                    return event
                })
        else {
            NSEvent.removeMonitor(outside)
            return nil
        }
        global = outside
        local = inside
    }

    deinit {
        NSEvent.removeMonitor(global)
        NSEvent.removeMonitor(local)
    }
}
