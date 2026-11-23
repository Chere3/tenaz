import TenazCore

/// One thing to do in a drill session.
enum DrillStep: Equatable {
    /// Hear a native line, say it right after.
    case shadow(text: String, voice: String?)
    /// Hear one word of the pair, pick which.
    case pairListen(set: MinimalPairSet, pair: MinimalPair, first: Bool)
    /// Say one word of the pair; the recogniser must return it, not its pair.
    case pairSay(set: MinimalPairSet, pair: MinimalPair, first: Bool)
    case readAloud(ReadAloudPassage)
    /// Pick the stressed syllable.
    case stressChoose(StressWord)
    /// Say the word in its carrier line.
    case stressSay(StressWord)
    /// Say a line with the right tune.
    case intonation(IntonationLine)

    /// What the learner says (or the model line), for playback and the typed path.
    var line: String {
        switch self {
        case let .shadow(text, _): text
        case let .pairListen(_, p, first), let .pairSay(_, p, first): p.word(first)
        case let .readAloud(p): p.text
        case let .stressChoose(w), let .stressSay(w): w.carrier
        case let .intonation(l): l.text
        }
    }

    /// Steps that need the learner's voice (everything but the two choice steps).
    var speaks: Bool {
        switch self {
        case .pairListen, .stressChoose: false
        default: true
        }
    }

    var listenOptions: ListenOptions {
        switch self {
        case .pairSay: .drillWord
        case .readAloud: ListenOptions(silence: .seconds(2), maxDuration: .seconds(90), noSpeechTimeout: .seconds(8),
                                       addsPunctuation: false)
        default: .drillLine
        }
    }
}
