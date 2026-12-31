import Foundation

/// A word as tinyasr returns it, with its times in seconds.
public struct RecognizedWord: Decodable, Equatable, Sendable {
    public let text: String
    public let start: Double
    public let end: Double
    /// Written without a space before it (a unit inside a word, or a line break).
    public var join: Bool

    public init(text: String, start: Double, end: Double, join: Bool = false) {
        self.text = text; self.start = start; self.end = end; self.join = join
    }

    private enum CodingKeys: String, CodingKey { case text, start, end, join }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        text = try c.decode(String.self, forKey: .text)
        start = try c.decode(Double.self, forKey: .start)
        end = try c.decode(Double.self, forKey: .end)
        join = try c.decodeIfPresent(Bool.self, forKey: .join) ?? false
    }
}

extension Array where Element == RecognizedWord {
    /// The words as text, with a space between words unless the next one joins.
    public var joinedText: String {
        var text = ""
        for word in self {
            if !text.isEmpty, !word.join, !word.text.hasPrefix("\n"), !text.hasSuffix("\n") { text += " " }
            text += word.text
        }
        return text
    }
}
