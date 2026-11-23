import SwiftUI
import TenazCore

/// Conversation's snapshots (merged into SnapshotRegistry; add entries here, not there).
enum ConversationSnapshots {
    static let size = CGSize(width: 980, height: 760)

    static func screens(_ env: AppEnvironment) -> [String: SnapshotEntry] {
        func entry(_ preset: ConversationModel?, _ scenario: ConversationScenario = .meeting) -> SnapshotEntry {
            SnapshotEntry(view: AnyView(ConversationRoot(scenario: scenario, close: {}, preset: preset).environment(env)), size: size)
        }
        return [
            "conversation-scenarios": entry(nil),
            "conversation-live": entry(model(live(), draft: "", micOpen: true, partial: "I think the main risk is the data from the", env: env)),
            "conversation-toefl": entry(model(toefl(), secondsLeft: 11, env: env), .toeflSpeaking),
            "conversation-summary": entry(model(summary(), xp: 32, env: env)),
        ]
    }

    private static func model(_ state: ConversationState, draft: String = "", micOpen: Bool = false, partial: String = "",
                              secondsLeft: Int? = nil, xp: Int? = nil, env: AppEnvironment) -> ConversationModel {
        let stt = ScriptedTranscriber()
        stt.partial = partial
        return ConversationModel(preset: state, draft: draft, micOpen: micOpen, secondsLeft: secondsLeft, xp: xp,
                                 voice: SilentTenaVoice(), transcriber: stt)
    }

    static let standup = ConversationCatalog.situations(for: .meeting)[0]

    /// Two exchanges in, with a recast on the second turn, the learner talking again.
    static func live() -> ConversationState {
        var s = ConversationState(situation: standup)
        s.tenaDone()
        s.learner("Yesterday I finished the regional forecast and I sent it to Joanne.", typed: false)
        s.replyArrived(ConversationReply(reply: "Nice, thanks. And what's on your plate today?"))
        s.tenaDone()
        s.learner("Today I will review the dashboard, but I depend of the data team for the numbers.", typed: false)
        s.replyArrived(ConversationReply(reply: "Got it. How long do you think the data team will take? Is that a risk for Friday?",
                                         corrections: [ConversationCorrection(said: "depend of", better: "depend on",
                                                                              why: "Depend always takes on.", category: "preposition")]))
        s.tenaDone()
        return s
    }

    static func toefl() -> ConversationState {
        var s = ConversationState(situation: ConversationCatalog.toeflSet(library: [], seed: 0))
        s.tenaDone()
        return s
    }

    static func summary() -> ConversationState {
        var s = live()
        s.learner("It could take two days, so I will tell you on Thursday if Friday is not possible.", typed: true)
        s.requestEnd()
        s.summaryArrived(ConversationSummary(
            fluency: 3, grammar: 4, vocabulary: 3, task: 4,
            phrases: ["I'm waiting on the data team for that.", "I'll flag it by Thursday if Friday slips."],
            fixes: [ConversationCorrection(said: "I will tell you on Thursday", better: "I'll let you know by Thursday",
                                           why: "By = no later than; let you know is natural.", category: "collocation")],
            note: "Clear update with a concrete date. Next time, name the risk earlier."))
        return s
    }
}
