import Foundation

/// What a live session has heard so far: committed words, then the words that may still change.
public struct LiveTranscript: Equatable, Sendable {
    public private(set) var committed: [RecognizedWord] = []
    public private(set) var pending: [RecognizedWord] = []

    public init() {}

    public var isEmpty: Bool { committed.isEmpty && pending.isEmpty }
    /// Seconds of audio the words cover.
    public var duration: Double { (pending.last ?? committed.last)?.end ?? 0 }

    public mutating func apply(_ events: [RecognitionEvent]) {
        for event in events {
            switch event {
            case .commit(let words): committed += words; pending = []
            case .replace(let words): committed = words; pending = []
            case .partial(let open, let tail): pending = open + tail
            case .endOfTurn: break
            }
        }
    }

    public mutating func reset() { self = LiveTranscript() }
}
