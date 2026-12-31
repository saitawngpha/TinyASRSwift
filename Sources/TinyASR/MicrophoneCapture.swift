#if os(iOS)
@preconcurrency import AVFoundation

/// A piece of microphone audio, already 16 kHz mono, and how loud it was (0...1).
public struct AudioChunk: Sendable {
    public let samples: [Float]
    public let level: Double
}

/// The microphone (iOS) as a stream of 16 kHz mono chunks. The tap runs on an audio thread, so nothing here is main-actor.
public final class MicrophoneCapture: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let lock = NSLock()
    private var continuation: AsyncStream<AudioChunk>.Continuation?

    public init() {}

    public static func requestPermission() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    /// Starts recording. The stream ends after `stop()`.
    public func start() throws -> AsyncStream<AudioChunk> {
        stop()
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .measurement)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            throw TinyASRError.microphoneUnavailable
        }
        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0,
              let converter = AVAudioConverter(from: inputFormat, to: AudioFileReader.format)
        else { throw TinyASRError.microphoneUnavailable }

        let (stream, continuation) = AsyncStream.makeStream(of: AudioChunk.self)
        lock.withLock { self.continuation = continuation }
        let ratio = AudioFileReader.format.sampleRate / inputFormat.sampleRate
        input.installTap(onBus: 0, bufferSize: 4096, format: inputFormat) { [weak self] buffer, _ in
            guard let self else { return }
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
            guard let output = AVAudioPCMBuffer(pcmFormat: AudioFileReader.format, frameCapacity: capacity) else { return }
            var consumed = false
            var error: NSError?
            converter.convert(to: output, error: &error) { _, status in
                if consumed { status.pointee = .noDataNow; return nil }
                consumed = true
                status.pointee = .haveData
                return buffer
            }
            guard error == nil, output.frameLength > 0, let channel = output.floatChannelData?[0] else { return }
            let samples = Array(UnsafeBufferPointer(start: channel, count: Int(output.frameLength)))
            let chunk = AudioChunk(samples: samples, level: Self.level(of: samples))
            _ = self.lock.withLock { self.continuation?.yield(chunk) }
        }
        do {
            engine.prepare()
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            lock.withLock { self.continuation = nil }
            continuation.finish()
            throw TinyASRError.microphoneUnavailable
        }
        return stream
    }

    public func stop() {
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        let continuation = lock.withLock { () -> AsyncStream<AudioChunk>.Continuation? in
            defer { self.continuation = nil }
            return self.continuation
        }
        continuation?.finish()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Loudness on a 0...1 scale from -50 dB to 0 dB.
    private static func level(of samples: [Float]) -> Double {
        guard !samples.isEmpty else { return 0 }
        let rms = sqrt(samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count))
        let decibels = 20 * log10(max(Double(rms), 1e-6))
        return min(max((decibels + 50) / 50, 0), 1)
    }
}
#endif
