import Foundation
import Testing
@testable import TenazCore

struct PracticeTests {
    @Test func endOfUtteranceWaitsForSilenceAfterSpeech() {
        let opts = ListenOptions(silence: .milliseconds(1500), maxDuration: .seconds(30), noSpeechTimeout: .seconds(5))
        var e = EndOfUtterance(options: opts, now: 0)
        #expect(e.check(at: 4.9) == nil)
        e.heard("so", at: 1)
        e.heard("so I think", at: 2)
        #expect(e.check(at: 3.4) == nil)
        e.heard("so I think", at: 3.4) // same partial again is not speech
        #expect(e.check(at: 3.6) == .silence)
    }

    @Test func endOfUtteranceNoSpeechAndLimit() {
        var e = EndOfUtterance(options: .drillWord, now: 10)
        #expect(e.check(at: 15) == .noSpeech)
        e = EndOfUtterance(options: .toefl, now: 0)
        for t in stride(from: 1.0, to: 46, by: 1) { e.heard("word \(t)", at: t) }
        #expect(e.check(at: 45) == .limit)
        e = EndOfUtterance(options: .conversation, now: 0)
        e.heard("   ", at: 1)
        #expect(e.lastSpeech == nil)
    }

    @Test func chunksSentences() {
        #expect(SentenceChunker.chunks("Sure. That sounds like a plan. What's the main risk, e.g. for Dr. Lee?") ==
                ["Sure. That sounds like a plan.", "What's the main risk, e.g. for Dr. Lee?"])
        #expect(SentenceChunker.chunks("Okay!") == ["Okay!"])
        #expect(SentenceChunker.chunks("Tell me about your weekend. Fine.") == ["Tell me about your weekend. Fine."])
        #expect(SentenceChunker.chunks("") == [])
    }

    func session(_ mode: PracticeMode, kind: String, turns: Int, words: Int, typed: Int = 0, score: Double? = nil) -> PracticeSessionRecord {
        PracticeSessionRecord(mode: mode, kind: kind, startedAt: Date(timeIntervalSince1970: 1000), endedAt: Date(timeIntervalSince1970: 1300),
                              turns: turns, typedTurns: typed, learnerWords: words, score: score)
    }

    @Test func creditFloorsAndKind() {
        #expect(PracticeCredit.event(for: session(.conversation, kind: "meeting", turns: 2, words: 80)) == nil)
        #expect(PracticeCredit.event(for: session(.conversation, kind: "meeting", turns: 4, words: 20)) == nil)
        #expect(PracticeCredit.event(for: session(.conversation, kind: "meeting", turns: 4, words: 60, score: 0.8)) ==
                .productionDone(Production(refId: "practice.conversation.meeting", quality: 0.8, words: 60, kind: .spoken)))
        #expect(PracticeCredit.event(for: session(.conversation, kind: "interview", turns: 4, words: 60, typed: 3)) ==
                .productionDone(Production(refId: "practice.conversation.interview", quality: 0.5, words: 60, kind: .written)))
        #expect(PracticeCredit.event(for: session(.pronunciation, kind: "minimalPairs", turns: 7, words: 7)) == nil)
        #expect(PracticeCredit.event(for: session(.pronunciation, kind: "minimalPairs", turns: 8, words: 8, score: 1.4)) ==
                .productionDone(Production(refId: "practice.pronunciation.minimalPairs", quality: 1, words: 8, kind: .spoken)))
    }

    @Test func storeSavesAndCountsAProduction() throws {
        let db = try TenazDatabase.inMemory()
        let engine = try GamificationEngine.bundled(database: db, contentRoot: ContentTests.contentRoot)
        let store = PracticeStore(database: db)
        let (saved, effects) = try store.finish(session(.conversation, kind: "smallTalk", turns: 5, words: 70, score: 0.7), engine: engine)
        #expect(saved.id != nil)
        #expect((effects?.xp ?? 0) > 0)
        #expect(saved.xp == effects?.xp)
        let below = try store.finish(session(.pronunciation, kind: "readAloud", turns: 2, words: 30), engine: engine)
        #expect(below.effects == nil && below.session.xp == 0)
        #expect(try store.recent(.conversation).count == 1)
        #expect(try store.recent(.pronunciation).count == 1)
        let productions = try db.reader.read { try Int.fetchOne($0, sql: "SELECT SUM(productions) FROM day_stat") }
        #expect(productions == 1)
    }
}
