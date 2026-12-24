import AVFoundation
import SoundAnalysis

/// One local check of the opening five seconds. The recording continues either way.
final class MacSpeechCheck: NSObject, SNResultsObserving {
    enum Problem {
        case quiet, noVoice

        var code: String { self == .quiet ? "SP-MIC-05" : "SP-STT-01" }
        var message: String {
            self == .quiet
                ? tr("Kaum etwas zu hören. Prüfe dein Mikrofon.")
                : tr("Noch keine Stimme erkannt. Die Aufnahme läuft weiter.")
        }
    }

    private static let rate = 24_000
    private static let samples = rate * 5
    private lazy var buffer = AVAudioFormat(
        commonFormat: .pcmFormatInt16, sampleRate: Double(Self.rate), channels: 1, interleaved: false
    ).flatMap { AVAudioPCMBuffer(pcmFormat: $0, frameCapacity: AVAudioFrameCount(Self.samples)) }

    // Only the recording thread writes the buffer. Hand it off once, when full.
    func append(_ data: Data) -> Bool {
        guard let buffer, let start = buffer.int16ChannelData?[0] else { return false }
        let offset = Int(buffer.frameLength)
        let count = min(Self.samples - offset, data.count / MemoryLayout<Int16>.size)
        guard count > 0 else { return false }
        _ = data.copyBytes(to: UnsafeMutableBufferPointer(start: start + offset, count: count))
        buffer.frameLength += AVAudioFrameCount(count)
        return Int(buffer.frameLength) == Self.samples
    }

    private let lock = NSLock()
    private var completed = false
    private var confidence: Double?

    // No transcription or additional audio source. Inconclusive results stay silent.
    nonisolated func evaluate() async -> Problem? {
        guard !Task.isCancelled, let buffer, Int(buffer.frameLength) == Self.samples,
            let start = buffer.int16ChannelData?[0]
        else { return nil }
        // Match the microphone signal floor in core::safety::sound_check.
        let frame = Self.rate / 50
        var audible = 0
        for offset in stride(from: 0, to: Self.samples, by: frame) {
            let samples = UnsafeBufferPointer(start: start + offset, count: frame)
            let energy = samples.reduce(0) { $0 + Int($1) * Int($1) }
            if energy > frame * 36 * 36 { audible += 1 }
            if audible == 3 { break }
        }
        guard audible == 3 else { return .quiet }
        guard !Task.isCancelled,
            let request = try? SNClassifySoundRequest(classifierIdentifier: .version1)
        else { return nil }
        request.windowDuration = CMTime(value: 12, timescale: 10)
        let analyzer = SNAudioStreamAnalyzer(format: buffer.format)
        do { try analyzer.add(request, withObserver: self) } catch { return nil }
        guard !Task.isCancelled else { return nil }
        analyzer.analyze(buffer, atAudioFramePosition: 0)
        analyzer.completeAnalysis()
        return lock.withLock {
            guard completed, let confidence, confidence < 0.05 else { return nil }
            return .noVoice
        }
    }

    func request(_ request: SNRequest, didProduce result: SNResult) {
        guard let result = result as? SNClassificationResult,
            let speech = result.classification(forIdentifier: "speech"),
            let whisper = result.classification(forIdentifier: "whispering")
        else { return }
        lock.withLock { confidence = max(confidence ?? 0, speech.confidence, whisper.confidence) }
    }

    func requestDidComplete(_ request: SNRequest) {
        lock.withLock { completed = true }
    }
}
