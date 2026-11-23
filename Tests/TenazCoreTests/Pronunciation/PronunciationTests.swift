import Foundation
import GRDB
import Testing
@testable import TenazCore

struct PronunciationTests {
    static func words(_ text: String, confidence: Double = 0.9) -> [SpokenWord] {
        WordAlignment.tokens(text).enumerated().map { SpokenWord(text: $1, confidence: confidence, start: Double($0) * 0.4, duration: 0.3) }
    }

    @Test func alignmentFindsMissedAndSubstitutedWords() {
        let r = WordAlignment.align(target: "I apologize for the delay in sending the agenda.",
                                    heard: Self.words("I apologize for delay in sending the agenda"))
        #expect(r.words.count == 9)
        #expect(r.words.filter { $0.status == .missed }.map(\.target) == ["the"])
        #expect(abs(r.score - 8.0 / 9.0) < 1e-9)

        let s = WordAlignment.align(target: "Think about the ship.", heard: Self.words("sink about the sheep"))
        #expect(s.words.map(\.status) == [.substituted, .matched, .matched, .substituted])
        #expect(PronunciationAttempt.misses(from: s).map(\.word) == ["think", "ship"])
        #expect(s.extra.isEmpty)
    }

    @Test func alignmentNormalisesAndHandlesExtrasAndLowConfidence() {
        var heard = Self.words("well I don't know really")
        heard[2].confidence = 0.2
        let r = WordAlignment.align(target: "I don’t know.", heard: heard)
        #expect(r.extra == ["well", "really"])
        #expect(r.words.map(\.status) == [.matched, .unsure, .matched])
        // A non-final result (all confidences 0) never marks words unsure.
        let z = WordAlignment.align(target: "I don't know", heard: Self.words("I don't know", confidence: 0))
        #expect(z.confidencesMissing)
        #expect(z.score == 1)
        #expect(WordAlignment.align(target: "Hello there", heard: []).words.allSatisfy { $0.status == .missed })
    }

    @Test func wordsPerMinuteFromTimings() {
        let u = SpokenUtterance(text: "a b c d e f g h i j", words: (0..<10).map {
            SpokenWord(text: "w", confidence: 0.9, start: Double($0) * 0.5, duration: 0.5)
        }, ending: .silence, duration: 6)
        #expect(abs((WordAlignment.wordsPerMinute(u) ?? 0) - 120) < 1e-6)
    }

    @Test func pairJudgeOnlyBlamesThePairWord() {
        let p = MinimalPair(a: "ship", b: "sheep")
        #expect(PronunciationJudge.pair(p, intendedFirst: false, heard: "Sheep") == .intended)
        #expect(PronunciationJudge.pair(p, intendedFirst: false, heard: "ship") == .heardPair)
        #expect(PronunciationJudge.pair(p, intendedFirst: true, heard: "chip") == .unclear)
        #expect(PronunciationJudge.pair(p, intendedFirst: true, heard: "") == .unclear)
        let y = MinimalPair(a: "Jess", b: "yes", acceptA: ["jess's"])
        #expect(PronunciationJudge.pair(y, intendedFirst: false, heard: "Yes.") == .intended)
    }

    static func sine(_ hz: (Double) -> Double, seconds: Double, rate: Double = 16000) -> [Float] {
        var phase = 0.0
        return (0 ..< Int(seconds * rate)).map { i in
            let t = Double(i) / rate
            phase += 2 * .pi * hz(t) / rate
            return Float(0.5 * sin(phase) + 0.2 * sin(2 * phase))
        }
    }

    @Test func pitchTrackerFindsF0OfAToneWithHarmonics() {
        let t = PitchTracker.track(Self.sine({ _ in 150 }, seconds: 0.5), sampleRate: 16000)
        let v = t.voiced
        #expect(v.count > 30)
        let median = v.sorted()[v.count / 2]
        #expect(abs(median - 150) < 5)
        // Silence is unvoiced.
        #expect(PitchTracker.track([Float](repeating: 0, count: 8000), sampleRate: 16000).voiced.isEmpty)
    }

    @Test func contourEndingTellsRiseFromFall() throws {
        let rise = PitchTracker.track(Self.sine({ 120 + 100 * max(0, $0 - 0.6) / 0.4 }, seconds: 1), sampleRate: 16000)
        let fall = PitchTracker.track(Self.sine({ 200 - 90 * max(0, $0 - 0.6) / 0.4 }, seconds: 1), sampleRate: 16000)
        let r = try #require(PitchTracker.contour(rise)), f = try #require(PitchTracker.contour(fall))
        #expect(PitchTracker.ending(r) == .rise)
        #expect(PitchTracker.ending(f) == .fall)
        #expect(PitchTracker.ending(PitchTracker.template(.rise)) == .rise)
        #expect(PitchTracker.ending(PitchTracker.template(.fall)) == .fall)
        let same = PitchTracker.compare(learner: r, model: PitchTracker.template(.rise))
        let wrong = PitchTracker.compare(learner: f, model: PitchTracker.template(.rise))
        #expect(same.score > 0.6)
        #expect(wrong.score < same.score - 0.3)
    }

    @Test func liveAudioKeyMatchesServePy() {
        // python: sha256("kokoro-v1.0|af_heart|0.95|Are you ready to start?")
        #expect(LiveAudioKey.fileName(text: "Are you ready to start?", voice: "af_heart") ==
                "ee333b5d359eaa9dfef697900ac5d4da8bae08a7daf999cb512f293762c97d3a.wav")
    }

    @Test func bundledContentLoadsCleanly() throws {
        let c = try PronunciationContent.load(from: ContentTests.contentRoot)
        #expect(c.problems() == [])
        #expect(c.pairSets.count >= 10)
        for id in ["ih-ee", "s-z", "th-s-t", "sh-ch", "ed", "final-clusters", "ae-uh"] {
            #expect((c.pairSets.first { $0.id == id }?.pairs.count ?? 0) >= 25, "\(id) has fewer than 25 pairs")
        }
        #expect(c.pairSets.allSatisfy { $0.pairs.contains(where: \.sayable) })
        #expect(c.passages.count >= 6)
        #expect(c.stress.count >= 25)
        #expect(Set(c.intonation.map(\.tune)) == [.rise, .fall])
    }

    @Test func sessionCreditAndLedger() throws {
        let db = try TenazDatabase.inMemory()
        var s = PronunciationSession(drill: .minimalPairs, startedAt: Date(timeIntervalSince1970: 1_000))
        for i in 0..<8 {
            s.add(PronunciationAttempt(kind: .pairSay, target: "sheep", heard: i == 0 ? "ship" : "sheep", spoken: true,
                                       score: i == 0 ? 0 : 1, correct: i != 0,
                                       misses: i == 0 ? [.init(word: "sheep", heard: "ship", reason: "/ɪ/ – /iː/")] : []))
        }
        s.add(PronunciationAttempt(kind: .pairListen, target: "ship", heard: "ship", spoken: false, correct: true))
        let row = s.record(endedAt: Date(timeIntervalSince1970: 1_100))
        #expect(row.turns == 9 && row.typedTurns == 1)
        #expect(abs((row.score ?? 0) - 7.0 / 8.0) < 1e-9)
        #expect(PracticeCredit.event(for: row) != nil)
        try PronunciationStore(database: db).finish(s, engine: nil)
        try PronunciationStore(database: db).recordMisses([.init(word: "sheep", heard: "ship", reason: "again")], now: Date())
        let ledger = try db.reader.read { try ErrorLedgerRecord.fetchAll($0) }
        #expect(ledger.count == 1)
        #expect(ledger.first?.count == 2)
        #expect(ledger.first?.example == ledger.first?.correction) // never offered as a "which is right?" bonus
        #expect(try PracticeStore(database: db).recent(.pronunciation).count == 1)

        // Choices only: no pronunciation score.
        var c = PronunciationSession(drill: .minimalPairs, startedAt: Date())
        c.add(PronunciationAttempt(kind: .pairListen, target: "ship", heard: "sheep", spoken: false, correct: false))
        #expect(c.score == nil && c.misses.isEmpty)
    }
}
