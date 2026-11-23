import Foundation
import GRDB
import Testing
@testable import TenazCore

struct ConversationTests {
    let standup = ConversationCatalog.situations(for: .meeting)[0]

    @Test func catalogCoversEveryScenario() {
        #expect(ConversationCatalog.situations(for: .meeting).map(\.id) ==
            ["meeting.standup", "meeting.disagree", "meeting.clarify", "meeting.delay"])
        for s in ConversationScenario.allCases {
            #expect(!ConversationCatalog.situations(for: s).isEmpty)
        }
        let toefl = ConversationCatalog.toeflSet(library: [], seed: 0)
        #expect(toefl.tasks.map(\.kind) == [.independent, .independent, .integrated])
        #expect(toefl.tasks.map(\.answerSeconds) == [45, 45, 60])
        #expect(toefl.tasks.allSatisfy { $0.prepSeconds == 15 })
        #expect(toefl.tasks[2].listenOptions.maxDuration == .seconds(60))
        #expect(toefl.tasks[2].listenOptions.silence == ListenOptions.toefl.silence)
        #expect(toefl.opener == toefl.tasks[0].spoken)
    }

    @Test func promptCarriesScenarioLevelAndRecentHistoryOnly() {
        var turns = [ConversationTurn(speaker: .tena, text: "first line")]
        for i in 0..<10 { turns.append(ConversationTurn(speaker: i.isMultiple(of: 2) ? .learner : .tena, text: "line \(i)", typed: i == 4)) }
        let system = ConversationPrompt.replySystem(standup)
        #expect(system.contains("Priya") && system.contains("B2, aiming for C1") && system.contains("at most 2"))
        let prompt = ConversationPrompt.replyPrompt(standup, turns: turns, closing: true)
        #expect(!prompt.contains("first line"))
        #expect(prompt.contains("Learner (typed): line 4") && prompt.contains("Learner (spoken): line 8"))
        #expect(prompt.contains("last exchange"))
        #expect(ConversationPrompt.replySchema.contains("\"maxItems\":2"))
    }

    @Test func summaryPromptIncludesMeasuredFluency() {
        let turns = [ConversationTurn(speaker: .learner, text: "a b c", speakingRate: 120, averagePause: 0.5),
                     ConversationTurn(speaker: .learner, text: "d", speakingRate: 100, averagePause: 0.3)]
        let p = ConversationPrompt.summaryPrompt(standup, turns: turns)
        #expect(p.contains("110 words per minute") && p.contains("0.40 s"))
    }

    @Test func decodesStructuredReply() throws {
        let raw = #"{"type":"result","is_error":false,"structured_output":{"reply":"Sure, go ahead.","corrections":[{"said":"I have finished it yesterday","better":"I finished it yesterday","why":"Past time takes past simple.","category":"tense"}]}}"#
        let reply = try ClaudeCLI.decodeStructured(ConversationReply.self, from: Data(raw.utf8))
        #expect(reply.reply == "Sure, go ahead.")
        #expect(reply.corrections.first?.category == "tense")
    }

    @Test func cleanDropsNoiseAndCaps() {
        let list = [
            ConversationCorrection(said: " depend of ", better: "depend on", why: "Fixed preposition.", category: "preposition"),
            ConversationCorrection(said: "teh", better: "the", why: "Typo.", category: "spelling"),
            ConversationCorrection(said: "Hello", better: "hello", why: "", category: "other"),
            ConversationCorrection(said: "Its fine", better: "It's fine.", why: "", category: "grammar-ish"),
            ConversationCorrection(said: "depend of", better: "depend on", why: "dup", category: "preposition"),
            ConversationCorrection(said: "make a meeting", better: "have a meeting", why: "Collocation.", category: "collocation"),
            ConversationCorrection(said: "more better", better: "better", why: "", category: "word-form"),
        ]
        let spoken = ConversationPrompt.clean(list, spoken: true)
        #expect(spoken.map(\.said) == ["depend of", "make a meeting"])
        let typed = ConversationPrompt.clean(list, spoken: false, limit: 5)
        #expect(typed.map(\.said) == ["depend of", "teh", "Its fine", "make a meeting", "more better"])
        #expect(typed[2].category == "other")
    }

    @Test func roleplayTurnLoop() {
        var s = ConversationState(situation: standup)
        #expect(s.phase == .tenaSpeaking)
        let r1 = s.learner("too early", typed: true)
        #expect(!r1) // half duplex
        s.tenaDone()
        #expect(s.phase == .listening)
        let r2 = s.learner("   ", typed: false)
        #expect(!r2)
        let r3 = s.learner("Yesterday I have finished the forecast.", typed: false, speakingRate: 110)
        #expect(r3)
        #expect(s.phase == .thinking(attempt: 1))
        let r4 = s.replyFailed("timed out")
        #expect(r4)
        #expect(s.phase == .thinking(attempt: 2))
        let r5 = s.replyFailed("timed out")
        #expect(!r5)
        #expect(s.phase == .failed("timed out"))
        s.retry()
        let line = s.replyArrived(ConversationReply(reply: " Great. Anything blocking you? ", corrections: [
            ConversationCorrection(said: "I have finished", better: "I finished", why: "Past time: past simple.", category: "tense"),
        ]))
        #expect(line == "Great. Anything blocking you?")
        #expect(s.turns[1].corrections.count == 1)
        #expect(s.phase == .tenaSpeaking)
        let r6 = s.replyArrived(ConversationReply(reply: "stale"))
        #expect(r6 == nil)
    }

    @Test func roleplayClosesAfterMaxTurnsThenSummarisesOnce() {
        var sit = standup
        sit.maxTurns = 2
        var s = ConversationState(situation: sit)
        for i in 0..<2 {
            s.tenaDone()
            s.learner("turn \(i) words here", typed: i == 0)
            s.replyArrived(ConversationReply(reply: "ok"))
        }
        #expect(s.closing)
        s.tenaDone()
        #expect(s.phase == .summarizing)
        let r7 = s.requestEnd()
        #expect(!r7)
        s.summaryArrived(ConversationSummary(fluency: 4, grammar: 3, vocabulary: 4, task: 5, phrases: [" I'm on track "],
                                             fixes: [], note: "Nice."))
        #expect(s.phase == .done)
        #expect(s.summary?.phrases == ["I'm on track"])
        #expect(abs((s.summary?.score ?? 0) - 0.8) < 1e-9)
        #expect(s.typedTurns == 1 && s.learnerTurns == 2)
    }

    @Test func toeflPreparesThenWalksTheTasks() {
        var s = ConversationState(situation: ConversationCatalog.toeflSet(library: [], seed: 1))
        s.tenaDone()
        #expect(s.phase == .preparing)
        let r8 = s.learner("no", typed: true)
        #expect(!r8)
        s.prepDone()
        let r9 = s.learner("I prefer teams because...", typed: false)
        #expect(r9)
        let line = s.replyArrived(ConversationReply(reply: "Clear point."))
        #expect(line?.hasPrefix("Clear point. Next question.") == true)
        #expect(s.taskIndex == 1)
        s.bargeIn() // skip Tena and the prep clock
        #expect(s.phase == .listening)
        s.learner("second", typed: false)
        let third = s.replyArrived(ConversationReply(reply: ""))
        #expect(third?.contains("Listen to part of a talk.") == true)
        s.tenaDone(); s.prepDone()
        s.learner("third", typed: false)
        s.replyArrived(ConversationReply(reply: "Good summary."))
        #expect(s.closing && s.currentTask == nil)
    }

    @Test func storeWritesLedgerAndOneSession() throws {
        let db = try TenazDatabase.inMemory()
        var s = ConversationState(situation: standup)
        for text in ["Yesterday I finished the regional forecast for the team.", "Today I will review the dashboard numbers with Ana.",
                     "Nothing is blocking me, but I depend of the data team."] {
            s.tenaDone()
            s.learner(text, typed: false)
            s.replyArrived(ConversationReply(reply: "Thanks.", corrections: text.contains("depend of")
                ? [ConversationCorrection(said: "depend of", better: "depend on", why: "Fixed preposition.", category: "preposition")] : []))
        }
        s.requestEnd()
        s.summaryArrived(ConversationSummary(fluency: 3, grammar: 3, vocabulary: 3, task: 4, phrases: [],
            fixes: [ConversationCorrection(said: "Depend of", better: "depend on", why: "x", category: "preposition")], note: ""))
        let (saved, _) = try ConversationStore(database: db).finish(s, startedAt: Date(timeIntervalSince1970: 0), engine: nil)
        #expect(saved.turns == 3 && saved.learnerWords >= 25 && saved.kind == "meeting")
        #expect(PracticeCredit.event(for: saved) != nil)
        let rows = try db.reader.read { try ErrorLedgerRecord.fetchAll($0) }
        #expect(rows.count == 1 && rows[0].example == "depend of" && rows[0].correction == "depend on")
        let detail = try JSONDecoder().decode(ConversationDetail.self, from: Data((saved.detail ?? "").utf8))
        #expect(detail.turns.count == 7 && detail.summary != nil)
    }
}
