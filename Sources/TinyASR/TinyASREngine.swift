import CTinyASR
import Foundation

/// A tinyasr model and the recognition that uses it. Every library call runs on this actor, because tinyasr's
/// session and file objects are not thread-safe. One live session at a time; file transcriptions run in between.
public actor TinyASREngine {
    /// Version of the C library (its API and the model files it reads).
    public static var libraryVersion: UInt32 { tinyasr_version() }

    public let modelURL: URL
    public let vadURL: URL
    private let threads: UInt32
    // Opaque C handles, only touched on this actor (and in deinit, when nothing else can).
    nonisolated(unsafe) private var models: OpaquePointer?
    nonisolated(unsafe) private var session: OpaquePointer?

    /// - Parameters:
    ///   - modelURL: the recognizer, a `.tzf` file (uncompressed).
    ///   - vadURL: `silero_vad.onnx` (v5 or v6, uncompressed).
    ///   - threads: threads per step; nil uses the performance cores, as tinyasr recommends on Apple devices.
    public init(modelURL: URL, vadURL: URL, threads: Int? = nil) {
        self.modelURL = modelURL
        self.vadURL = vadURL
        self.threads = threads.map { UInt32(max($0, 1)) } ?? Self.performanceCores
    }

    deinit {
        tinyasr_session_free(session)
        tinyasr_free(models)
    }

    /// Loads the model (about a second for a 40 MB model); later calls return at once. Other calls load it too.
    public func load() throws {
        guard models == nil else { return }
        var error = Self.errorBuffer()
        guard let loaded = tinyasr_load_file(modelURL.path, vadURL.path, &error, error.count) else {
            throw TinyASRError.loadFailed(reason: Self.string(error))
        }
        tinyasr_set_threads(loaded, threads)
        models = loaded
    }

    /// Frees the model's memory (~120 MB). The next call loads it again.
    public func unload() {
        cancelLive()
        tinyasr_free(models)
        models = nil
    }

    /// The model's language codes, in its order. A recognition takes exactly one of them.
    public func languages() throws -> [String] {
        try load()
        return (0..<tinyasr_lang_count(models)).compactMap { tinyasr_lang(models, $0).map { String(cString: $0) } }
    }

    // MARK: Live

    /// Starts a live session, ending any earlier one. Feed it 16 kHz mono audio with `push`.
    /// - Parameter beam: beam width of the full-context passes (0: tinyasr's default of 4; 1: greedy, fastest).
    public func startLive(language: String, beam: UInt32 = 0) throws {
        try load()
        cancelLive()
        var error = Self.errorBuffer()
        guard let created = tinyasr_session_new(models, language, nil, beam, 0, &error, error.count) else {
            throw TinyASRError.unsupportedLanguage(reason: Self.string(error))
        }
        session = created
    }

    /// Feeds 16 kHz mono samples in [-1, 1]. Returns what changed.
    public func push(_ samples: [Float]) -> [RecognitionEvent] {
        guard let session, !samples.isEmpty else { return [] }
        let json = samples.withUnsafeBufferPointer { tinyasr_session_push(session, $0.baseAddress, $0.count) }
        return json.map { RecognitionEvent.parse(String(cString: $0)) } ?? []
    }

    /// Ends the session: the last words, after a full-context pass over the open sentence.
    public func finishLive() -> [RecognitionEvent] {
        guard let session else { return [] }
        let events = tinyasr_session_finish(session).map { RecognitionEvent.parse(String(cString: $0)) } ?? []
        tinyasr_session_free(session)
        self.session = nil
        return events
    }

    public func cancelLive() {
        tinyasr_session_free(session)
        session = nil
    }

    public var isLive: Bool { session != nil }

    // MARK: Files

    /// Transcribes a recording with the full-context pass, piece by piece, in bounded memory.
    /// - Parameters:
    ///   - onProgress: 0...1 of the file read so far.
    ///   - onWords: each finished piece's words, in order.
    /// - Throws: `CancellationError` when the task is cancelled, between pieces.
    /// - Returns: all the words.
    @discardableResult
    public func transcribe(_ file: AudioFileReader, language: String, beam: UInt32 = 0,
                           onProgress: @Sendable (Double) -> Void = { _ in },
                           onWords: @Sendable ([RecognizedWord]) -> Void = { _ in }) throws -> [RecognizedWord] {
        try load()
        var error = Self.errorBuffer()
        guard let recognition = tinyasr_file_new(models, language, beam, &error, error.count) else {
            throw TinyASRError.unsupportedLanguage(reason: Self.string(error))
        }
        defer { tinyasr_file_free(recognition) }

        var all: [RecognizedWord] = []
        func drain() {
            while let json = tinyasr_file_next(recognition) {
                let words = RecognitionEvent.parseWords(String(cString: json))
                if !words.isEmpty { all += words; onWords(words) }
            }
        }
        while let samples = try file.nextChunk() {
            try Task.checkCancellation()
            samples.withUnsafeBufferPointer { tinyasr_file_push(recognition, $0.baseAddress, $0.count) }
            drain()
            onProgress(file.progress)
        }
        try Task.checkCancellation()
        tinyasr_file_finish(recognition)
        drain()
        onProgress(1)
        return all
    }

    /// Transcribes samples already in memory (16 kHz mono).
    @discardableResult
    public func transcribe(samples: [Float], language: String, beam: UInt32 = 0) throws -> [RecognizedWord] {
        try load()
        var error = Self.errorBuffer()
        guard let recognition = tinyasr_file_new(models, language, beam, &error, error.count) else {
            throw TinyASRError.unsupportedLanguage(reason: Self.string(error))
        }
        defer { tinyasr_file_free(recognition) }
        samples.withUnsafeBufferPointer { tinyasr_file_push(recognition, $0.baseAddress, $0.count) }
        tinyasr_file_finish(recognition)
        var all: [RecognizedWord] = []
        while let json = tinyasr_file_next(recognition) { all += RecognitionEvent.parseWords(String(cString: json)) }
        return all
    }

    // MARK: Helpers

    /// tinyasr's steps wait for their slowest thread, so efficiency cores would only slow it down.
    private static var performanceCores: UInt32 {
        var cores: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("hw.perflevel0.physicalcpu", &cores, &size, nil, 0) == 0, cores > 0 else { return 2 }
        return UInt32(min(cores, 6))
    }

    private static func errorBuffer() -> [CChar] { [CChar](repeating: 0, count: 512) }

    private static func string(_ buffer: [CChar]) -> String {
        String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}
