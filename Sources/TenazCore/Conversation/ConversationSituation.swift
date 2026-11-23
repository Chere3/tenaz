import Foundation

/// One role-play Tena can run inside a scenario: who she plays, what the learner must do, and her
/// first line. TOEFL speaking has no role: it is a set of timed tasks (`ToeflTask`).
public struct ConversationSituation: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var scenario: ConversationScenario
    public var title: String
    /// One line for the picker.
    public var blurb: String
    /// Who Tena plays and the setting, for Claude.
    public var brief: String
    /// What the learner should practise, for Claude and the summary.
    public var goal: String
    /// Tena's first line (spoken without a Claude call so the session starts at once).
    public var opener: String
    /// Learner turns before Tena wraps up.
    public var maxTurns: Int
    /// TOEFL only: the timed tasks, in order.
    public var tasks: [ToeflTask]

    public init(id: String, scenario: ConversationScenario, title: String, blurb: String, brief: String, goal: String,
                opener: String, maxTurns: Int = 6, tasks: [ToeflTask] = []) {
        self.id = id
        self.scenario = scenario
        self.title = title
        self.blurb = blurb
        self.brief = brief
        self.goal = goal
        self.opener = opener
        self.maxTurns = maxTurns
        self.tasks = tasks
    }

    public var isTOEFL: Bool { scenario == .toeflSpeaking }
}

/// A TOEFL-style speaking task: Tena reads the passage (integrated) and the question, the learner
/// prepares in silence, then answers against the clock.
public struct ToeflTask: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case independent, integrated }
    public var kind: Kind
    public var question: String
    /// Integrated: the short talk Tena reads aloud first.
    public var passage: String?
    public var prepSeconds: Int
    public var answerSeconds: Int

    public init(kind: Kind, question: String, passage: String? = nil, prepSeconds: Int = 15, answerSeconds: Int? = nil) {
        self.kind = kind
        self.question = question
        self.passage = passage
        self.prepSeconds = prepSeconds
        self.answerSeconds = answerSeconds ?? (kind == .integrated ? 60 : 45)
    }

    /// What Tena says out loud for this task.
    public var spoken: String {
        if let passage { return "Listen to part of a talk. \(passage) Now, \(question)" }
        return question
    }

    /// The listen preset: `.toefl` with this task's answer time as the cap.
    public var listenOptions: ListenOptions {
        var o = ListenOptions.toefl
        o.maxDuration = .seconds(answerSeconds)
        return o
    }
}

public enum ConversationCatalog {
    public static func situations(for scenario: ConversationScenario, library: [ExamItem] = [], seed: Int = 0) -> [ConversationSituation] {
        switch scenario {
        case .meeting: meeting
        case .smallTalk: smallTalk
        case .interview: interview
        case .toeflSpeaking: [toeflSet(library: library, seed: seed)]
        }
    }

    static let meeting: [ConversationSituation] = [
        .init(id: "meeting.standup", scenario: .meeting, title: "Stand-up update",
              blurb: "Say what you did, what is next and what blocks you.",
              brief: "Tena is Priya, the team lead running a short daily stand-up on a video call at a pharma company.",
              goal: "Give a clear, short status update: done, next, blockers.",
              opener: "Morning, everyone. Let's go round quickly. What did you get done yesterday, and is anything blocking you?"),
        .init(id: "meeting.disagree", scenario: .meeting, title: "Disagree politely",
              blurb: "Push back on a plan without sounding rude.",
              brief: "Tena is Mark, a senior colleague who wants to move the dashboard launch two weeks earlier and skip user testing.",
              goal: "Disagree politely, give a reason and propose an alternative.",
              opener: "So I think we should launch the dashboard on the first, two weeks early. We can skip the user testing, it's mostly fine. Everyone okay with that?"),
        .init(id: "meeting.clarify", scenario: .meeting, title: "Ask for clarification",
              blurb: "Tena talks fast and vague; ask what she means.",
              brief: "Tena is Joanne from the supply team. She speaks fast, uses jargon and vague requests about a forecast change.",
              goal: "Ask clarifying questions, paraphrase to check understanding, confirm next steps.",
              opener: "Right, so basically we need the forecast re-cut by region, with the new phasing, ideally before the QBR, yeah? Can you own that?"),
        .init(id: "meeting.delay", scenario: .meeting, title: "Present a delay",
              blurb: "Tell your manager the report will be late, and why.",
              brief: "Tena is Daniel, the learner's manager. The monthly report was due on Friday and he is asking for it.",
              goal: "Announce a delay honestly, explain the cause, give a new date and a mitigation.",
              opener: "Hi, quick one. Is the monthly report still on track for Friday? The directors want it for Monday's review."),
    ]

    static let smallTalk: [ConversationSituation] = [
        .init(id: "smalltalk.before-call", scenario: .smallTalk, title: "Before the call starts",
              blurb: "Two minutes of chat while others join.",
              brief: "Tena is Sophie, a friendly colleague from the UK office, chatting while they wait for others to join a call.",
              goal: "Keep light small talk going: answer, add a detail, ask a question back.",
              opener: "Hi! We're a bit early, the others are still joining. How's your week going so far?"),
        .init(id: "smalltalk.weekend", scenario: .smallTalk, title: "After the weekend",
              blurb: "Talk about your weekend and plans.",
              brief: "Tena is Tom, a colleague, at the coffee machine on a Monday morning.",
              goal: "Describe past events with detail and react to the other person's news.",
              opener: "Morning! Did you do anything fun this weekend? I finally tried that new ramen place."),
    ]

    static let interview: [ConversationSituation] = [
        .init(id: "interview.behavioral", scenario: .interview, title: "Behavioral questions",
              blurb: "Tell real stories; Tena asks follow-ups.",
              brief: "Tena is Rachel, a hiring manager for a data analyst role, running a behavioral interview. Ask one question at a time and probe with follow-ups (what exactly did you do, what was the result, what would you change).",
              goal: "Answer with STAR stories: situation, task, action, result, with specific details.",
              opener: "Thanks for joining. Let's start with a classic: tell me about a time you had to deal with a difficult stakeholder."),
        .init(id: "interview.about-you", scenario: .interview, title: "Tell me about yourself",
              blurb: "Your pitch, your strengths, why this job.",
              brief: "Tena is Rachel, a hiring manager for a data analyst role. Ask about background, strengths, a weakness and motivation, one at a time, with follow-ups.",
              goal: "Give a concise, confident pitch and support claims with examples.",
              opener: "Great to meet you. To start, could you walk me through your background and what brought you here?"),
    ]

    static let fallbackIndependent = [
        "Some people prefer to work in a team, others alone. Which do you prefer, and why? Give specific reasons and examples.",
        "Describe a skill you learned outside school that has been useful at work. Explain why it matters.",
        "Do you agree or disagree: it is better to finish a task early than to take time to make it perfect? Explain your view.",
    ]

    /// Two independent questions (from the interview items when available) and one integrated talk.
    public static func toeflSet(library: [ExamItem], seed: Int) -> ConversationSituation {
        let questions = library.filter { $0.type == .interview }.compactMap { $0.interviewQuestions?.first }
        let pool = questions.isEmpty ? fallbackIndependent : questions
        let first = pool[abs(seed) % pool.count]
        let second = pool[abs(seed + 1) % pool.count]
        let talks = library.filter { $0.type == .listenTalk }.compactMap { item -> String? in
            guard case let .monologue(text)? = item.script, text.count <= 1400 else { return nil }
            return text
        }
        let passage = talks.isEmpty
            ? "Many companies now let staff choose their hours. The speaker's firm tried it for a year. Output stayed the same, but people took fewer sick days, and meetings had to move to a shared core window from ten to two."
            : talks[abs(seed) % talks.count]
        let tasks = [
            ToeflTask(kind: .independent, question: first),
            ToeflTask(kind: .independent, question: second),
            ToeflTask(kind: .integrated, question: "summarise the talk. Explain the main point and the example the speaker uses to support it.",
                      passage: passage),
        ]
        return ConversationSituation(
            id: "toefl.set", scenario: .toeflSpeaking, title: "Speaking set",
            blurb: "Two opinion questions and one talk to summarise. 15 s to prepare, 45-60 s to answer.",
            brief: "Tena is a TOEFL speaking coach giving timed tasks.",
            goal: "Answer on topic within the time, with a clear point, reasons and an example.",
            opener: tasks[0].spoken, maxTurns: tasks.count, tasks: tasks)
    }
}
