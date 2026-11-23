import Foundation

/// Decides when a listening turn is over, from when the transcript last changed (each new partial
/// means the learner is still talking). Pure, so the timing is tested without a microphone.
public struct EndOfUtterance: Sendable {
    public let options: ListenOptions
    public private(set) var started: Double
    public private(set) var lastSpeech: Double?
    private var lastText = ""

    /// `now` is seconds on any monotonic clock.
    public init(options: ListenOptions, now: Double) {
        self.options = options
        started = now
    }

    /// A partial transcript arrived. Only a changed, non-empty one counts as speech.
    public mutating func heard(_ text: String, at now: Double) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != lastText else { return }
        lastText = trimmed
        lastSpeech = now
    }

    /// Why the turn should end now, or nil to keep listening.
    public func check(at now: Double) -> SpokenUtterance.Ending? {
        if now - started >= options.maxDuration.seconds { return .limit }
        guard let lastSpeech else {
            return now - started >= options.noSpeechTimeout.seconds ? .noSpeech : nil
        }
        return now - lastSpeech >= options.silence.seconds ? .silence : nil
    }
}

extension Duration {
    /// The duration in seconds as a Double.
    public var seconds: Double {
        let c = components
        return Double(c.seconds) + Double(c.attoseconds) / 1e18
    }
}
