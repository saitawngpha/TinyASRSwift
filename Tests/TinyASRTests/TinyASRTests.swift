@preconcurrency import AVFoundation
import Foundation
import Testing
@testable import TinyASR

struct LibraryTests {
    @Test func linksTheLibrary() {
        #expect(TinyASREngine.libraryVersion == 10)
    }

    @Test func missingModelFailsWithReason() async {
        let engine = TinyASREngine(modelURL: URL(fileURLWithPath: "/nonexistent.tzf"), vadURL: URL(fileURLWithPath: "/nonexistent.onnx"))
        await #expect {
            try await engine.load()
        } throws: { error in
            guard case .loadFailed(let reason) = error as? TinyASRError else { return false }
            return !reason.isEmpty
        }
    }

    @Test func corruptModelFailsWithoutCrashing() async throws {
        let junk = FileManager.default.temporaryDirectory.appendingPathComponent("junk-\(UUID()).tzf")
        try Data(repeating: 7, count: 4096).write(to: junk)
        defer { try? FileManager.default.removeItem(at: junk) }
        let engine = TinyASREngine(modelURL: junk, vadURL: junk)
        await #expect(throws: TinyASRError.self) { try await engine.load() }
    }
}

struct EventTests {
    @Test func parsesEveryEventType() {
        let json = #"[{"type":"commit","words":[{"text":"Hello,","start":0.00,"end":0.50},{"text":"x","start":0.5,"end":0.9,"join":true}]},{"type":"partial","open":[{"text":"wor","start":1.0,"end":1.2}],"tail":[]},{"type":"eou","at":3.1,"p":0.93},{"type":"later"}]"#
        #expect(RecognitionEvent.parse(json) == [
            .commit([RecognizedWord(text: "Hello,", start: 0, end: 0.5), RecognizedWord(text: "x", start: 0.5, end: 0.9, join: true)]),
            .partial(open: [RecognizedWord(text: "wor", start: 1, end: 1.2)], tail: []),
            .endOfTurn(at: 3.1, probability: 0.93),
        ])
        #expect(RecognitionEvent.parse("[").isEmpty)
        #expect(RecognitionEvent.parseWords("null").isEmpty)
    }

    @Test func transcriptKeepsCommittedAndReplacesPartial() {
        let w = { (t: String, j: Bool) in RecognizedWord(text: t, start: 0, end: 1, join: j) }
        var transcript = LiveTranscript()
        transcript.apply([.partial(open: [w("a", false)], tail: [])])
        transcript.apply([.partial(open: [w("b", false)], tail: [w("c", true)])])
        #expect(transcript.pending.joinedText == "bc")
        transcript.apply([.commit([w("b", false), w("c", false)])])
        #expect(transcript.committed.joinedText == "b c")
        #expect(transcript.pending.isEmpty)
        transcript.apply([.replace([w("z", false)])])
        #expect(transcript.committed.joinedText == "z")
    }
}

struct AudioFileReaderTests {
    /// A 44.1 kHz stereo file must come out as 16 kHz mono, all of it.
    @Test func convertsToSixteenKilohertzMono() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("tone-\(UUID()).caf")
        defer { try? FileManager.default.removeItem(at: url) }
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
        let frames: AVAudioFrameCount = 44_100 * 3 + 123
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        for channel in 0..<2 {
            for i in 0..<Int(frames) { buffer.floatChannelData![channel][i] = 0.5 * sin(Float(i) * 2 * .pi * 440 / 44_100) }
        }
        do {
            let file = try AVAudioFile(forWriting: url, settings: format.settings)
            try file.write(from: buffer)
        }
        let reader = try AudioFileReader(url: url)
        #expect(abs(reader.duration - Double(frames) / 44_100) < 0.001)
        var count = 0, peak: Float = 0
        while let chunk = try reader.nextChunk(seconds: 1) {
            count += chunk.count
            peak = max(peak, chunk.map(abs).max() ?? 0)
        }
        #expect(abs(count - Int(Double(frames) / 44_100 * 16_000)) < 200)
        #expect(peak > 0.4 && peak < 0.6)
        #expect(reader.progress == 1)
    }

    @Test func rejectsANonAudioFile() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("text-\(UUID()).wav")
        try Data("not audio".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(throws: TinyASRError.unreadableAudio) { try AudioFileReader(url: url) }
    }
}

/// Runs a real model when these are set (CI has no model): TINYASR_TEST_MODEL (.tzf), TINYASR_TEST_VAD (.onnx),
/// TINYASR_TEST_AUDIO (any audio with speech), TINYASR_TEST_LANGUAGE, and optionally TINYASR_TEST_EXPECTED (exact text).
struct ModelTests {
    static let env = ProcessInfo.processInfo.environment
    static var configured: Bool { ["TINYASR_TEST_MODEL", "TINYASR_TEST_VAD", "TINYASR_TEST_AUDIO", "TINYASR_TEST_LANGUAGE"].allSatisfy { env[$0] != nil } }

    @Test(.enabled(if: configured)) func transcribesFileAndLive() async throws {
        let engine = TinyASREngine(modelURL: URL(fileURLWithPath: Self.env["TINYASR_TEST_MODEL"]!),
                                   vadURL: URL(fileURLWithPath: Self.env["TINYASR_TEST_VAD"]!))
        let language = Self.env["TINYASR_TEST_LANGUAGE"]!
        let audio = URL(fileURLWithPath: Self.env["TINYASR_TEST_AUDIO"]!)
        #expect(try await engine.languages().contains(language))

        let words = try await engine.transcribe(try AudioFileReader(url: audio), language: language)
        #expect(!words.isEmpty)
        if let expected = Self.env["TINYASR_TEST_EXPECTED"] { #expect(words.joinedText == expected) }

        try await engine.startLive(language: language)
        var transcript = LiveTranscript()
        let reader = try AudioFileReader(url: audio)
        while let chunk = try reader.nextChunk(seconds: 0.1) { transcript.apply(await engine.push(chunk)) }
        transcript.apply(await engine.finishLive())
        #expect(transcript.committed.count > words.count / 2)
        #expect(await engine.isLive == false)

        await #expect(throws: TinyASRError.self) { try await engine.startLive(language: "xx-none") }
    }
}
