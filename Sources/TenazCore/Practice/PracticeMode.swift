/// The two Practice modes and what each offers (docs/design/practice.md §2). Shared by the hub and
/// both builders; titles are what the hub shows.
public enum PracticeMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case conversation, pronunciation

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .conversation: "Talk with Tena"
        case .pronunciation: "Pronunciation"
        }
    }
}

/// Conversation scenarios: Tena plays the other person, by voice both ways.
public enum ConversationScenario: String, Codable, Sendable, CaseIterable, Identifiable {
    case meeting, smallTalk, interview, toeflSpeaking

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .meeting: "Work meeting"
        case .smallTalk: "Small talk"
        case .interview: "Job interview"
        case .toeflSpeaking: "TOEFL speaking"
        }
    }

    public var blurb: String {
        switch self {
        case .meeting: "Give an update, push back, ask for a decision."
        case .smallTalk: "Before the call starts, coffee, the weekend."
        case .interview: "Tell me about yourself, and the hard follow-ups."
        case .toeflSpeaking: "Timed tasks: 15 s to prepare, 45 s to answer."
        }
    }
}

/// Pronunciation drills, built around Spanish-speaker contrasts.
public enum PronunciationDrill: String, Codable, Sendable, CaseIterable, Identifiable {
    case shadowing, minimalPairs, readAloud, stressIntonation

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .shadowing: "Shadowing"
        case .minimalPairs: "Minimal pairs"
        case .readAloud: "Read aloud"
        case .stressIntonation: "Stress and intonation"
        }
    }

    public var blurb: String {
        switch self {
        case .shadowing: "Hear a line, say it right after Tena."
        case .minimalPairs: "ship / sheep, very / berry, think / sink."
        case .readAloud: "A short paragraph, word by word."
        case .stressIntonation: "PREsent or preSENT, questions that go up."
        }
    }
}
