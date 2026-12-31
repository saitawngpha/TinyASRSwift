import Foundation

public enum TinyASRError: Error, Equatable, Sendable {
    /// The model or VAD file is missing, damaged or for another library version; `reason` is tinyasr's message.
    case loadFailed(reason: String)
    /// The language isn't one of the model's (see `TinyASREngine.languages()`).
    case unsupportedLanguage(reason: String)
    /// The audio file can't be read or converted.
    case unreadableAudio
    /// The microphone can't be started (iOS).
    case microphoneUnavailable
}
