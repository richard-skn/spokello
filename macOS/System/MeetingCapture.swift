import AppKit
@preconcurrency import ScreenCaptureKit

/// Only the application explicitly selected in the system picker may contribute audio.
/// No display inventory, screen output, recording URL, or system-wide fallback.
@MainActor
final class MeetingCapture: NSObject, SCContentSharingPickerObserver, SCStreamDelegate, SCStreamOutput {
    enum Event {
        case selected(String)
        case cancelled, started
        case audio(Data, Double)
        case failed(String)
    }

    var receive: (Event) -> Void = { _ in }
    private var picker: SCContentSharingPicker?
    private var filter: SCContentFilter?
    private var application: NSRunningApplication?
    var bundleID: String? { application?.bundleIdentifier }
    private var stream: SCStream?
    private var excluded: [String] = []

    @available(macOS 15.2, *)
    func choose(excluding bundles: [String]) {
        guard picker == nil else { return }
        excluded = bundles + [Bundle.main.bundleIdentifier].compactMap { $0 }
        let selector = SCContentSharingPicker.shared
        var config = SCContentSharingPickerConfiguration()
        config.allowedPickerModes = [.singleApplication]
        config.excludedBundleIDs = excluded
        config.allowsChangingSelectedContent = false
        selector.defaultConfiguration = config
        selector.maximumStreamCount = 1
        selector.add(self)
        picker = selector
        selector.isActive = true
        selector.present(using: .application)
    }

    func valid(excluding bundles: [String]) -> Bool {
        guard let application, !application.isTerminated, let id = application.bundleIdentifier else { return false }
        return !bundles.contains { $0.caseInsensitiveCompare(id) == .orderedSame }
    }

    nonisolated static func permitted(_ bundle: String, pid: pid_t, windowOwners: [pid_t?], excluding apps: [String])
        -> Bool
    {
        pid > 0 && pid != getpid() && !bundle.isEmpty && windowOwners.allSatisfy { $0 == pid }
            && !apps.contains { $0.caseInsensitiveCompare(bundle) == .orderedSame }
    }

    func start(excluding bundles: [String]) {
        guard let filter, stream == nil, valid(excluding: bundles) else {
            receive(.failed(tr("Die App für den Ton ist nicht mehr verfügbar. Wähle sie erneut.")))
            return
        }
        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = true
        config.sampleRate = 24_000
        config.channelCount = 1
        let source = SCStream(filter: filter, configuration: config, delegate: self)
        do {
            try source.addStreamOutput(self, type: .audio, sampleHandlerQueue: .main)
        } catch {
            receive(.failed(tr("macOS konnte die gewählte Tonquelle nicht einrichten.")))
            return
        }
        stream = source
        source.startCapture { [weak self] error in
            DispatchQueue.main.async {
                guard let self, self.stream === source else {
                    if error == nil { source.stopCapture { _ in } }
                    return
                }
                if error != nil {
                    self.receive(
                        .failed(tr("Die App gibt keinen Ton frei. Prüfe die Freigabe oder wähle nur das Mikrofon.")))
                } else {
                    self.receive(.started)
                }
            }
        }
    }

    func close() {
        receive = { _ in }
        let source = stream
        stream = nil
        if let source {
            try? source.removeStreamOutput(self, type: .audio)
            source.stopCapture { _ in }
        }
        picker?.remove(self)
        picker?.isActive = false
        picker = nil
        application = nil
        filter = nil
    }

    nonisolated func contentSharingPicker(
        _ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?
    ) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.picker === picker else { return }
            guard #available(macOS 15.2, *), self.filter == nil, stream == nil,
                filter.style == .application, filter.includedApplications.count == 1,
                let selected = filter.includedApplications.first, !selected.applicationName.isEmpty,
                Self.permitted(
                    selected.bundleIdentifier, pid: selected.processID,
                    windowOwners: filter.includedWindows.map { $0.owningApplication?.processID },
                    excluding: self.excluded),
                let app = NSRunningApplication(processIdentifier: selected.processID),
                app.bundleIdentifier == selected.bundleIdentifier, !app.isTerminated
            else {
                self.receive(.failed(tr("Die Auswahl ist nicht eindeutig oder die App ist ausgeschlossen.")))
                return
            }
            self.application = app
            self.filter = filter
            self.receive(.selected(selected.applicationName))
        }
    }

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.picker === picker, self.filter == nil else { return }
            self.receive(.cancelled)
        }
    }

    nonisolated func contentSharingPickerStartDidFailWithError(_ error: Error) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.picker != nil, self.filter == nil else { return }
            self.receive(.failed(tr("macOS konnte die App-Auswahl nicht öffnen.")))
        }
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.stream === stream else { return }
            self.receive(.failed(tr("Die Freigabe für den App-Ton wurde unterbrochen.")))
        }
    }

    nonisolated func stream(
        _ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType
    ) {
        guard type == .audio else { return }
        // The audio output above uses the main queue, as does the microphone's packet drain.
        MainActor.assumeIsolated {
            guard self.stream === stream else { return }
            guard self.application?.isTerminated == false else {
                receive(.failed(tr("Die App für den Ton wurde geschlossen.")))
                return
            }
            let time = sample.presentationTimeStamp.seconds
            guard time.isFinite, let bytes = Self.pcm(sample) else {
                receive(.failed(tr("Das Tonformat der gewählten App hat sich geändert.")))
                return
            }
            receive(.audio(bytes, time))
        }
    }

    nonisolated static func pcm(_ sample: CMSampleBuffer) -> Data? {
        if let bytes = MicPCM.data(from: sample) { return bytes }
        guard sample.dataReadiness == .ready,
            let description = sample.formatDescription,
            let format = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee,
            format.mFormatID == kAudioFormatLinearPCM, format.mSampleRate == 24_000,
            format.mChannelsPerFrame == 1, format.mBitsPerChannel == 32, format.mBytesPerFrame == 4,
            format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
            format.mFormatFlags & kAudioFormatFlagIsBigEndian == 0,
            (1...24_000).contains(sample.numSamples), let block = sample.dataBuffer,
            block.dataLength == sample.numSamples * 4
        else { return nil }
        var floats = [Float](repeating: 0, count: sample.numSamples)
        guard
            CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: block.dataLength, destination: &floats)
                == noErr
        else { return nil }
        var bytes = Data(count: floats.count * 2)
        let valid = bytes.withUnsafeMutableBytes { output in
            for (i, sample) in floats.enumerated() {
                guard sample.isFinite else { return false }
                let value = Int16(max(-1, min(1, sample)) * 32_767).littleEndian
                output.storeBytes(of: value, toByteOffset: i * 2, as: Int16.self)
            }
            return true
        }
        return valid ? bytes : nil
    }
}
