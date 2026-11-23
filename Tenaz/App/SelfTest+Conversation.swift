import Foundation
import TenazCore

extension SelfTest {
    /// `--tenaz-selftest conversation`: a scripted stand-up (End after three spoken turns) and a full
    /// TOEFL set (prep and answer clocks at 1 ms a second) through `ConversationModel` on an in-memory
    /// database, with a canned replier: no microphone, no audio, no `claude`. Checks the session row,
    /// the credit and the error ledger.
    static func conversation(environment env: AppEnvironment) async -> Int32 {
        do {
            let db = try TenazDatabase.inMemory()
            guard let root = Bundle.main.resourceURL?.appendingPathComponent("Content") else { return 1 }
            let engine = try GamificationEngine.bundled(database: db, contentRoot: root)
            let store = ConversationStore(database: db)
            var failed = false

            func run(_ situation: ConversationSituation, _ lines: [String], endAfter: Bool) async -> (ConversationModel, Int?) {
                let stt = ScriptedTranscriber(script: lines.map {
                    SpokenUtterance(text: $0, ending: .silence, duration: 6, speakingRate: 118, averagePause: 0.42)
                })
                let model = ConversationModel(situation: situation, voice: SilentTenaVoice(), transcriber: stt,
                                              replier: CannedReplier(), tick: .milliseconds(1)) { state, started in
                    (try? store.finish(state, startedAt: started, engine: engine))?.session.xp
                }
                model.begin()
                let clock = ContinuousClock(), began = clock.now
                while model.state.phase != .done, clock.now - began < .seconds(10) {
                    if endAfter, model.state.phase == .listening, model.state.learnerTurns == lines.count, !model.micOpen { model.end() }
                    try? await Task.sleep(for: .milliseconds(5))
                }
                return (model, model.xp)
            }

            let meeting = ConversationCatalog.situations(for: .meeting)[0]
            let (m1, xp1) = await run(meeting, [
                "Yesterday I finished the regional forecast and sent it to the supply team.",
                "Today I will review the dashboard numbers, but I depend of the data team.",
                "Nothing else is blocking me, so I think we are on track for Friday.",
            ], endAfter: true)
            print("meeting: phase \(m1.state.phase) turns \(m1.state.learnerTurns) words \(m1.state.learnerWords) score \(m1.state.summary?.score ?? -1) xp \(xp1 ?? -1)")
            failed = failed || m1.state.phase != .done || m1.state.learnerTurns != 3 || (xp1 ?? 0) <= 0

            let toefl = ConversationCatalog.toeflSet(library: env.content.items, seed: 3)
            let (m2, xp2) = await run(toefl, [
                "I prefer working in a team because I learn faster from other people and the results are usually better.",
                "A skill I learned outside school is cooking, which taught me to plan and to stay calm under pressure.",
                "The speaker says attention is limited, so companies should sort items by value and focus on the important ones.",
            ], endAfter: false)
            print("toefl: phase \(m2.state.phase) tasks \(m2.state.taskIndex)/\(toefl.tasks.count) turns \(m2.state.learnerTurns) xp \(xp2 ?? -1)")
            failed = failed || m2.state.phase != .done || m2.state.taskIndex != 3 || m2.state.summary == nil

            let rows = try await db.reader.read { try ErrorLedgerRecord.fetchAll($0) }
            let sessions = try PracticeStore(database: db).recent(.conversation)
            print("ledger \(rows.map { "\($0.example) -> \($0.correction)" }) sessions \(sessions.count)")
            failed = failed || !rows.contains { $0.example == "depend of" } || sessions.count != 2
            return failed ? 1 : 0
        } catch {
            print("conversation: \(error)")
            return 1
        }
    }
}

/// Answers every turn at once with a short line and, when it sees "depend of", one recast.
private struct CannedReplier: ConversationReplying {
    func reply(_ situation: ConversationSituation, turns: [ConversationTurn], closing: Bool) async throws -> ConversationReply {
        let last = turns.last?.text ?? ""
        let fix = last.contains("depend of")
            ? [ConversationCorrection(said: "depend of", better: "depend on", why: "Depend takes on.", category: "preposition")] : []
        return ConversationReply(reply: closing ? "Thanks, that's all for today." : "Thanks. Tell me more.", corrections: fix)
    }

    func summarize(_ situation: ConversationSituation, turns: [ConversationTurn]) async throws -> ConversationSummary {
        ConversationSummary(fluency: 4, grammar: 3, vocabulary: 4, task: 4, phrases: ["I'm on track for Friday."], fixes: [], note: "Clear.")
    }
}
