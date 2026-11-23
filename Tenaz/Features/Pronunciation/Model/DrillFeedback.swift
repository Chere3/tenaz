import TenazCore

/// What a finished step shows.
enum DrillFeedback: Equatable {
    /// Shadowing / read aloud: every target word with its status. `typed` = no microphone.
    case words(WordAlignment.Result, wpm: Double?, typed: Bool)
    /// Listen-and-choose: what was played and what was picked.
    case choice(correct: Bool, played: String, picked: String)
    /// Say-the-word.
    case pair(PronunciationJudge.PairVerdict, heard: String)
    case stressChoice(correct: Bool, picked: Int)
    /// Stress said: was the word recognised, and where the voice peaked (rough, nil = no pitch).
    case stressSaid(recognised: Bool, peak: Int?)
    /// Intonation: the two contours and their comparison; `modelSource` says where the model came from.
    case tune(PitchTracker.Comparison?, learner: [Double]?, model: [Double], modelSource: ModelSource, heard: String)
    /// Nothing was heard: try again.
    case nothingHeard

    enum ModelSource: String { case recording = "Tena's recording", template = "the usual tune" }

    /// Drives the flood: good / fix, or nil for "try again".
    var good: Bool? {
        switch self {
        case let .words(r, _, typed): typed ? nil : r.score >= 0.8
        case let .choice(c, _, _): c
        case let .pair(v, _): v == .unclear ? nil : v == .intended
        case let .stressChoice(c, _): c
        case let .stressSaid(r, _): r
        case let .tune(c, _, _, _, _): c.map { $0.learnerEnding == $0.modelEnding }
        case .nothingHeard: nil
        }
    }
}
