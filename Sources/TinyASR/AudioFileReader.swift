@preconcurrency import AVFoundation

/// Reads an audio file (anything AVAudioFile opens: wav, m4a, mp3, caf, aiff…) as 16 kHz mono float samples, the format tinyasr takes, a few seconds at a time.
/// Not thread-safe: read it from one task at a time.
public final class AudioFileReader: @unchecked Sendable {
    /// 16 kHz mono float, what tinyasr takes.
    public static let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!

    private let file: AVAudioFile
    private let converter: AVAudioConverter
    /// 0...1 of the file read so far.
    public private(set) var progress = 0.0

    /// Seconds of audio in the file.
    public var duration: Double { Double(file.length) / file.processingFormat.sampleRate }

    public init(url: URL) throws {
        do {
            file = try AVAudioFile(forReading: url)
        } catch {
            throw TinyASRError.unreadableAudio
        }
        guard file.length > 0, let converter = AVAudioConverter(from: file.processingFormat, to: Self.format) else {
            throw TinyASRError.unreadableAudio
        }
        self.converter = converter
    }

    private var isAtEnd = false
    private var isFinished = false

    /// The next few seconds of audio, or nil at the end of the file.
    public func nextChunk(seconds: Double = 4) throws -> [Float]? {
        guard !isFinished else { return nil }
        let inputFrames = AVAudioFrameCount(file.processingFormat.sampleRate * seconds)
        let outputFrames = AVAudioFrameCount(Self.format.sampleRate * seconds) + 1024
        guard let input = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: inputFrames),
              let output = AVAudioPCMBuffer(pcmFormat: Self.format, frameCapacity: outputFrames)
        else { throw TinyASRError.unreadableAudio }

        while true {
            var conversionError: NSError?
            let status = converter.convert(to: output, error: &conversionError) { _, inputStatus in
                if self.isAtEnd { inputStatus.pointee = .endOfStream; return nil }
                do {
                    try self.file.read(into: input, frameCount: inputFrames)
                } catch {
                    self.isAtEnd = true
                }
                if input.frameLength == 0 { self.isAtEnd = true; inputStatus.pointee = .endOfStream; return nil }
                inputStatus.pointee = .haveData
                return input
            }
            if status == .error { throw TinyASRError.unreadableAudio }
            progress = min(Double(file.framePosition) / Double(file.length), 1)
            if status == .endOfStream || (isAtEnd && output.frameLength == 0) { isFinished = true }
            if output.frameLength > 0, let channel = output.floatChannelData?[0] {
                return Array(UnsafeBufferPointer(start: channel, count: Int(output.frameLength)))
            }
            if isFinished { return nil }
        }
    }
}
