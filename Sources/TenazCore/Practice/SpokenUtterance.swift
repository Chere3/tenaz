import Foundation

/// One recognised word with its timing and confidence (from `SFTranscriptionSegment`).
/// `confidence` is 0 on partial results; only the final utterance carries real values.
public struct SpokenWord: Equatable, Sendable, Codable {
    public var text: String
    /// 0...1 on the final result.
    public var confidence: Double
    /// Seconds from the start of listening.
    public var start: Double
    public var duration: Double

    public init(text: String, confidence: Double, start: Double, duration: Double) {
        self.text = text
        self.confidence = confidence
        self.start = start
        self.duration = duration
    }
}

/// What one turn of listening produced.
public struct SpokenUtterance: Equatable, Sendable, Codable {
    public enum Ending: String, Sendable, Codable {
        /// The learner stopped talking for `ListenOptions.silence`.
        case silence
        /// The learner pressed "done".
        case manual
        /// `ListenOptions.maxDuration` ran out.
        case limit
        /// Nothing was said within `ListenOptions.noSpeechTimeout`.
        case noSpeech
    }

    public var text: String
    public var words: [SpokenWord]
    public var ending: Ending
    /// Seconds of audio listened to.
    public var duration: Double
    /// Words per minute and mean pause (s), from the recogniser's metadata; nil when not reported.
    public var speakingRate: Double?
    public var averagePause: Double?
    /// Pitch per frame (log-normalised, from voice analytics) and the frame length in seconds; empty when not reported.
    public var pitch: [Double]
    public var pitchFrame: Double

    public init(text: String, words: [SpokenWord] = [], ending: Ending, duration: Double = 0,
                speakingRate: Double? = nil, averagePause: Double? = nil, pitch: [Double] = [], pitchFrame: Double = 0) {
        self.text = text
        self.words = words
        self.ending = ending
        self.duration = duration
        self.speakingRate = speakingRate
        self.averagePause = averagePause
        self.pitch = pitch
        self.pitchFrame = pitchFrame
    }

    public var wordCount: Int { text.split(whereSeparator: \.isWhitespace).count }
}

/// How to listen for one turn.
public struct ListenOptions: Equatable, Sendable {
    /// Silence after speech that ends the turn (conversation ~1.6 s; a single minimal-pair word ~0.8 s).
    public var silence: Duration
    /// Hard cap for the turn (TOEFL answers: 45 s).
    public var maxDuration: Duration
    /// Give up when nothing is heard for this long.
    public var noSpeechTimeout: Duration
    /// Phrases the recogniser should favour (`contextualStrings`). For pronunciation scoring pass the
    /// target only when you WANT bias; leave empty to hear what was really said (ship vs sheep).
    public var contextualStrings: [String]
    /// Punctuated output for conversation; off for drills, which compare bare words.
    public var addsPunctuation: Bool

    public init(silence: Duration = .milliseconds(1600), maxDuration: Duration = .seconds(60),
                noSpeechTimeout: Duration = .seconds(8), contextualStrings: [String] = [], addsPunctuation: Bool = true) {
        self.silence = silence
        self.maxDuration = maxDuration
        self.noSpeechTimeout = noSpeechTimeout
        self.contextualStrings = contextualStrings
        self.addsPunctuation = addsPunctuation
    }

    public static let conversation = ListenOptions()
    public static let toefl = ListenOptions(silence: .seconds(4), maxDuration: .seconds(45), noSpeechTimeout: .seconds(15))
    public static let drillWord = ListenOptions(silence: .milliseconds(800), maxDuration: .seconds(6),
                                                noSpeechTimeout: .seconds(5), addsPunctuation: false)
    public static let drillLine = ListenOptions(silence: .milliseconds(1200), maxDuration: .seconds(30),
                                                noSpeechTimeout: .seconds(6), addsPunctuation: false)
}
