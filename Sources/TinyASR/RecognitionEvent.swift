import Foundation

/// One event of a live session (see tinyasr.h).
public enum RecognitionEvent: Equatable, Sendable {
    /// Final words, appended.
    case commit([RecognizedWord])
    /// Replaces every committed word of the session (at finish, when paragraphing is on).
    case replace([RecognizedWord])
    /// Words that may still change; replaces the previous partial.
    case partial(open: [RecognizedWord], tail: [RecognizedWord])
    /// The end-of-turn head at a pause: above 0.5 the sentence ends.
    case endOfTurn(at: Double, probability: Double)

    private struct Raw: Decodable {
        let type: String
        var words: [RecognizedWord]?
        var open: [RecognizedWord]?
        var tail: [RecognizedWord]?
        var at: Double?
        var p: Double?
    }

    /// Parses the JSON array a push or finish returns. Unknown event types are skipped.
    public static func parse(_ json: String) -> [RecognitionEvent] {
        guard let data = json.data(using: .utf8), let raws = try? JSONDecoder().decode([Raw].self, from: data) else { return [] }
        return raws.compactMap { raw in
            switch raw.type {
            case "commit": .commit(raw.words ?? [])
            case "replace": .replace(raw.words ?? [])
            case "partial": .partial(open: raw.open ?? [], tail: raw.tail ?? [])
            case "eou": .endOfTurn(at: raw.at ?? 0, probability: raw.p ?? 0)
            default: nil
            }
        }
    }

    /// Parses the JSON array of words a file recognition returns.
    public static func parseWords(_ json: String) -> [RecognizedWord] {
        guard let data = json.data(using: .utf8) else { return [] }
        return (try? JSONDecoder().decode([RecognizedWord].self, from: data)) ?? []
    }
}
