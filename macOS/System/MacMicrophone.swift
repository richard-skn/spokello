import AVFoundation
import CoreAudio
import Foundation

/// Main-thread API. AVFoundation does the device conversion on macOS.
final class MacMicrophone {
    struct Device: Equatable {
        let uid: String
        let name: String
    }

    static var permission: AVAuthorizationStatus {
        AVCaptureDevice.authorizationStatus(for: .audio)
    }

    static func requestPermission(_ done: @escaping (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .audio) { granted in
            DispatchQueue.main.async { done(granted) }
        }
    }

    static func devices() -> [Device] {
        AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified
        ).devices.filter { $0.isConnected && $0.hasMediaType(.audio) }
            .map { Device(uid: $0.uniqueID, name: $0.localizedName) }
    }

    var onLevel: (Float) -> Void = { _ in }
    var onPCM: (Data) -> Void = { _ in }
    var onError: (String) -> Void = { _ in }
    var isRunning: Bool { recording != nil }

    private let control = DispatchQueue(label: "Spokello.mic.control", qos: .userInitiated)
    private var recording: MicRecording?
    private var timer: Timer?
    private var deadline: TimeInterval = 0
    private var checkDeviceAt: TimeInterval = 0

    func start(uid: String? = nil, meterOnly: Bool = false) throws {
        guard !isRunning else { throw MicError(tr("Das Mikrofon wird bereits verwendet.")) }
        guard Self.permission == .authorized else {
            throw MicError(tr("Bitte erlaube Spokello den Zugriff auf das Mikrofon."))
        }
        let useDefault = uid?.isEmpty ?? true
        let input =
            useDefault
            ? AVCaptureDevice.default(for: .audio)
            : uid.flatMap { AVCaptureDevice(uniqueID: $0) }
        guard let device = input, device.isConnected, device.hasMediaType(.audio) else {
            throw MicError(tr("Das ausgewählte Mikrofon ist nicht verfügbar."))
        }
        let active = MicRecording(device: device, useDefault: useDefault, meterOnly: meterOnly)
        recording = active
        let now = ProcessInfo.processInfo.systemUptime
        deadline = now + 6
        checkDeviceAt = now + 0.5
        control.async { active.run() }
        let tick = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.drain() }
        timer = tick
        RunLoop.main.add(tick, forMode: .common)
    }

    func stop() throws {
        guard let active = detach() else { throw MicError(tr("Es läuft keine Mikrofonaufnahme.")) }
        defer { control.async { active.shutdown() } }
        do {
            try checkAuthorization()
        } catch {
            // Shutdown may still be queued behind a slow device startup.
            // Stop accepting samples as soon as permission has been revoked.
            _ = try? active.take(closing: true)
            throw error
        }
        let last = try active.take(closing: true, checkSource: true, deadline: deadline)
        if !active.meterOnly, !last.isEmpty { onPCM(last) }
    }

    func cancel() {
        guard let active = detach() else { return }
        _ = try? active.take(closing: true)
        control.async { active.shutdown() }
    }

    deinit { cancel() }

    private func detach() -> MicRecording? {
        let active = recording
        recording = nil
        timer?.invalidate()
        timer = nil
        return active
    }

    private func checkAuthorization() throws {
        guard Self.permission == .authorized else {
            throw MicError(tr("Der Mikrofonzugriff fehlt. Die Aufnahme wurde verworfen."))
        }
    }

    private func drain() {
        guard let active = recording else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let checkSource = now >= checkDeviceAt
        if checkSource { checkDeviceAt = now + 0.5 }
        do {
            if checkSource { try checkAuthorization() }
            let bytes = try active.take(checkSource: checkSource, deadline: deadline)
            if !bytes.isEmpty {
                deadline = now + 2
                if !active.meterOnly { onPCM(bytes) }
                if recording === active { onLevel(MicPCM.level(bytes)) }
            }
        } catch {
            cancel()
            onError(error.localizedDescription)
        }
    }
}

private struct MicError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

/// Used exclusively on the sample queue. An error stays terminal even after a successful earlier drain.
struct MicPackets {
    struct StoppedBeforeAudio: LocalizedError {
        var errorDescription: String? {
            tr("Das Mikrofon war noch nicht bereit. Bitte halte das Kürzel etwas länger.")
        }
    }

    static var sourceChanged: String { tr("Die Mikrofoneingabe hat sich geändert. Bitte prüfe die Geräteauswahl.") }
    private var bytes = Data()
    private var received = false
    private var error: MicError?
    private(set) var closed = false
    var acceptsAudio: Bool { !closed && error == nil }

    mutating func fail(_ reason: String) {
        guard acceptsAudio else { return }
        error = MicError(reason)
        bytes = Data()
    }

    mutating func append(_ pcm: Data?) {
        guard acceptsAudio else { return }
        guard let pcm, !pcm.isEmpty else {
            fail(tr("Das Mikrofon liefert ein nicht unterstütztes Audioformat."))
            return
        }
        guard pcm.count <= 480_000 - bytes.count else {
            fail(tr("Die Aufnahme konnte nicht rechtzeitig verarbeitet werden."))
            return
        }
        received = true
        bytes.append(pcm)
    }

    mutating func take(closing: Bool = false, sourceValid: Bool = true, timedOut: Bool = false) throws -> Data {
        guard !closed else { throw MicError(tr("Die Aufnahme wurde bereits beendet.")) }
        if !sourceValid { fail(Self.sourceChanged) }
        if timedOut && bytes.isEmpty {
            fail(tr("Vom Mikrofon kommen keine Audiodaten. Bitte prüfe das Eingabegerät."))
        }
        if closing { closed = true }
        defer { bytes = Data() }
        if let error { throw error }
        guard !closing || received else { throw StoppedBeforeAudio() }
        return bytes
    }
}

/// Control and sample delivery use separate serial queues so a slow start never blocks the UI.
private final class MicRecording: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
    let device: AVCaptureDevice
    let useDefault: Bool
    let meterOnly: Bool
    private let session = AVCaptureSession()
    private let output = AVCaptureAudioDataOutput()
    private let samples = DispatchQueue(label: "Spokello.mic.samples", qos: .userInitiated)
    private var packets = MicPackets()
    private var startRequested = false
    private var observers: [NSObjectProtocol] = []
    private var inputListener: AudioObjectPropertyListenerBlock?
    private var inputAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultInputDevice,
        mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)

    init(device: AVCaptureDevice, useDefault: Bool, meterOnly: Bool) {
        self.device = device
        self.useDefault = useDefault
        self.meterOnly = meterOnly
    }

    func run() {
        guard samples.sync(execute: { packets.acceptsAudio }) else { return }
        do {
            let input = try AVCaptureDeviceInput(device: device)
            guard session.canAddInput(input) else { throw MicError(tr("Eingabe nicht verfügbar")) }
            session.addInput(input)
            output.audioSettings = MicPCM.settings
            output.setSampleBufferDelegate(self, queue: samples)
            guard session.canAddOutput(output) else { throw MicError(tr("Ausgabe nicht verfügbar")) }
            session.addOutput(output)
            observeFailures()
            guard sourceIsCurrent else {
                samples.sync { packets.fail(MicPackets.sourceChanged) }
                return
            }
            guard samples.sync(execute: { packets.acceptsAudio }) else { return }
            startRequested = true
            session.startRunning()
            if !session.isRunning { throw MicError(tr("Aufnahme konnte nicht starten")) }
        } catch {
            samples.sync {
                packets.fail(tr("Die Aufnahme konnte nicht starten. Prüfe das Mikrofon und die Freigabe."))
            }
        }
    }

    private var sourceIsCurrent: Bool {
        device.isConnected && (!useDefault || AVCaptureDevice.default(for: .audio)?.uniqueID == device.uniqueID)
    }

    private func observeFailures() {
        let events: [(Notification.Name, AnyObject)] = [
            (AVCaptureDevice.wasDisconnectedNotification, device),
            (AVCaptureSession.runtimeErrorNotification, session),
            (AVCaptureSession.wasInterruptedNotification, session),
            (AVCaptureSession.didStopRunningNotification, session),
        ]
        for (event, sender) in events {
            let token = NotificationCenter.default.addObserver(forName: event, object: sender, queue: nil) {
                [weak self] _ in
                self?.samples.async { [weak self] in
                    self?.packets.fail(tr("Die Mikrofonaufnahme wurde unterbrochen. Bitte starte sie erneut."))
                }
            }
            observers.append(token)
        }
        guard useDefault else { return }
        // Default-input notifications are delivered on our serial samples queue.
        let listener: AudioObjectPropertyListenerBlock = { [weak self] count, addresses in
            guard let self, self.packets.acceptsAudio,
                UnsafeBufferPointer(start: addresses, count: Int(count)).contains(where: {
                    $0.mSelector == kAudioHardwarePropertyDefaultInputDevice
                }), !self.sourceIsCurrent
            else { return }
            self.packets.fail(MicPackets.sourceChanged)
        }
        if AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject), &inputAddress,
            samples, listener) == noErr
        {
            inputListener = listener
        }
    }

    func shutdown() {
        for token in observers { NotificationCenter.default.removeObserver(token) }
        observers.removeAll()
        if let inputListener {
            AudioObjectRemovePropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject), &inputAddress,
                samples, inputListener)
            self.inputListener = nil
        }
        output.setSampleBufferDelegate(nil, queue: nil)
        if startRequested { session.stopRunning() }
    }

    func captureOutput(
        _ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard packets.acceptsAudio else { return }
        packets.append(MicPCM.data(from: sampleBuffer))
    }

    func take(closing: Bool = false, checkSource: Bool = false, deadline: TimeInterval = .infinity) throws -> Data {
        let valid = !checkSource || sourceIsCurrent
        return try samples.sync {
            try packets.take(
                closing: closing, sourceValid: valid,
                timedOut: ProcessInfo.processInfo.systemUptime >= deadline)
        }
    }
}

enum MicPCM {
    static let settings: [String: Any] = [
        AVFormatIDKey: kAudioFormatLinearPCM,
        AVSampleRateKey: 24_000,
        AVNumberOfChannelsKey: 1,
        AVLinearPCMBitDepthKey: 16,
        AVLinearPCMIsBigEndianKey: false,
        AVLinearPCMIsFloatKey: false,
        AVLinearPCMIsNonInterleaved: false,
    ]

    static func data(from sample: CMSampleBuffer) -> Data? {
        guard CMSampleBufferDataIsReady(sample),
            let description = CMSampleBufferGetFormatDescription(sample),
            let format = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee,
            format.mFormatID == kAudioFormatLinearPCM, format.mSampleRate == 24_000,
            format.mChannelsPerFrame == 1, format.mBitsPerChannel == 16, format.mBytesPerFrame == 2,
            format.mFormatFlags & kAudioFormatFlagIsSignedInteger != 0,
            format.mFormatFlags & (kAudioFormatFlagIsFloat | kAudioFormatFlagIsBigEndian) == 0,
            let buffer = CMSampleBufferGetDataBuffer(sample)
        else { return nil }
        let count = CMBlockBufferGetDataLength(buffer)
        guard count > 0, count <= 480_000, count == CMSampleBufferGetNumSamples(sample) * 2 else {
            return nil
        }
        var data = Data(count: count)
        let status = data.withUnsafeMutableBytes { bytes in
            CMBlockBufferCopyDataBytes(buffer, atOffset: 0, dataLength: count, destination: bytes.baseAddress!)
        }
        return status == noErr ? data : nil
    }

    static func level(_ pcm: Data) -> Float {
        guard pcm.count >= 2, pcm.count.isMultiple(of: 2) else { return 0 }
        let power: Float = pcm.withUnsafeBytes { raw in
            var sum: Float = 0
            for index in stride(from: 0, to: raw.count, by: 2) {
                let value = Float(raw.loadUnaligned(fromByteOffset: index, as: Int16.self)) / 32_768
                sum += value * value
            }
            return sum / Float(raw.count / 2)
        }
        guard power > 0 else { return 0 }
        return min(1, max(0, (10 * log10f(power) + 58) / 48))
    }
}
