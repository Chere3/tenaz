import Foundation
import GRDB
import Testing
@testable import TenazCore

/// Lenient phrase grading, the stop and leech rules, the easier format, answer times and regrading.
struct GradingSignalTests {
    typealias F = QueueFixture

    static let vocab = (try? ContentLibrary.load(from: ContentTests.contentRoot))?.vocab ?? []
    static func entry(_ id: String) throws -> VocabEntry { try #require(vocab.first { $0.id == id }) }
    static func prompt(_ id: String, _ type: CardType) throws -> CardPrompt { CardPrompt.make(entry: try entry(id), type: type, glossPool: []) }

    // MARK: Matching real entries

    @Test(arguments: [
        ("that-makes-sense", "makes sense", Rating.good),
        ("let-me-think-about-that", "let me think about it", .good),
        ("could-you-give-me-an-example", "can you give me an example", .good),
        ("could-you-slow-down-a-little", "could you slow down a bit?", .good),
        ("youre-on-mute", "you are on mute", .good),
        ("ill-keep-it-short", "I´ll keep it short", .good),
        ("ill-keep-it-short", "ill keep it short", .hard),
        ("paste-it-in-the-chat", "paste in the chat", .hard),
        ("paste-it-in-the-chat", "paste into the chat", .hard),
        ("can-i-add-something-here", "can i add something?", .hard),
        ("any-questions-so-far", "any question so far?", .hard),
        ("could-you-say-that-again", "could you repeat that?", .hard),
        ("sounds-good-to-me", "looks good to me", .hard),
        ("lets-get-started", "let's start", .hard),
        ("what-do-you-mean-by", "what do you mean with", .again),
        ("could-you-slow-down-a-little", "could you slow a little?", .again),
        ("paste-it-in-the-chat", "paste it", .again),
        ("ill-keep-it-short", "i'll be short", .again),
        ("that-makes-sense", "makes", .again),
        ("that-makes-sense", "that has sense", .again),
        ("can-everyone-see-my-screen", "anyone can see my screen", .again),
    ])
    func recallPhrases(id: String, typed: String, rating: Rating) throws {
        let prompt = try Self.prompt("meeting-phrases-\(id)", .recall)
        #expect(Grader.rating(for: prompt, answer: .typed(typed), durationMs: 1000) == rating)
    }

    @Test(arguments: [
        ("error-pattern-have-started", "started"), ("error-pattern-have-started", "have"),
        ("error-pattern-want-you-to", "to"), ("error-pattern-evaluation-of", "on"),
    ])
    func gapsStayStrict(id: String, typed: String) throws {
        #expect(AnswerMatcher.match(typed, prompt: try Self.prompt(id, .cloze)) == .wrong)
    }

    @Test func aSynonymInAGapIsAlmostRight() throws {
        #expect(AnswerMatcher.match("track", prompt: try Self.prompt("error-pattern-monitor", .cloze)) == .otherWords)
        #expect(AnswerMatcher.match("big", prompt: try Self.prompt("false-friends-large", .cloze)) == .otherWords)
        #expect(AnswerMatcher.match("make", prompt: try Self.prompt("false-friends-monitor", .collocation)) == .wrong)
    }

    @Test func saysWhichWordWasMissing() throws {
        #expect(AnswerMatcher.match("paste in the chat", prompt: try Self.prompt("meeting-phrases-paste-it-in-the-chat", .recall)) == .missingWord("it"))
        #expect(AnswerMatcher.match("paste in the chat", expected: "paste it in the chat") == .wrong, "only recall cards are lenient")
    }

    @Test func bundledVariantsAreValid() {
        #expect(Self.vocab.filter { $0.accepted != nil }.count >= 15)
        for e in Self.vocab where e.accepted != nil || e.almost != nil { #expect(ContentValidator.problems(in: e) == []) }
    }

    // MARK: Stop and leech rules

    func item(_ card: CardRecord, eased: Bool = true) throws -> SessionItem {
        let entry = try Self.entry("error-pattern-have-started")
        let full = CardPrompt.make(entry: entry, type: .cloze, glossPool: [])
        return SessionItem(card: card, note: F.note(card.noteId), prompt: full,
                           eased: eased ? CardPrompt.eased(full, entry: entry, mistakes: ["started"], seed: 1) : nil)
    }

    @Test func threeMissesStopTheCardForTheDay() throws {
        var session = ReviewSession(items: [try item(F.newCard("a", .cloze))], surface: .session)
        var now = F.now
        var last: ReviewOutcome?
        for _ in 0 ..< 3 {
            _ = session.next(now: now)
            last = try session.submit(.typed("started"), durationMs: 1000, inputMode: .typed, at: now)
            now += 61
        }
        let outcome = try #require(last)
        #expect(outcome.comesBackAt == nil)
        #expect(session.isFinished)
        #expect(outcome.after.buriedUntilDay == F.day)
        #expect(outcome.after.easeNext)
        #expect(!outcome.after.leech)
    }

    /// Each overlay batch is a new session, so the count has to live on the card.
    @Test func missesAddUpAcrossOverlays() throws {
        var card = F.newCard("a", .cloze)
        for i in 0 ..< 3 {
            var session = ReviewSession(items: [try item(card)], surface: .overlay)
            let now = F.now.addingTimeInterval(Double(i) * 600)
            _ = session.next(now: now)
            card = try session.submit(.typed("started"), durationMs: 1000, inputMode: .typed, at: now).after
        }
        #expect(card.isStopped(on: F.day))
        card.countAnswer(.again, stateBefore: .learning, day: F.day + 1)
        #expect(card.missesToday == 1, "a new day starts from zero")
        #expect(card.misses == 4)
    }

    /// The missed card used to come back after a minute and take the next card's answer.
    @Test func overlayNeverRequeues() throws {
        var session = ReviewSession(items: [try item(F.newCard("a", .cloze)), try item(F.newCard("b", .cloze))], surface: .overlay)
        _ = session.next(now: F.now)
        _ = try session.submit(.typed("started"), durationMs: 1000, inputMode: .typed, at: F.now)
        let next = session.next(now: F.now.addingTimeInterval(80))
        #expect(next?.card.id == "b:C")
    }

    @Test func learningMissesMakeALeechAndRememberingClearsIt() {
        var card = F.newCard("a", .recall)
        for i in 0 ..< 8 { card.countAnswer(.again, stateBefore: .learning, day: F.day + i) }
        #expect(card.lapses == 0)
        #expect(card.leech && card.easeNext)
        card.countAnswer(.good, stateBefore: .learning, day: F.day + 9)
        #expect(card.leech && !card.easeNext)
        card.countAnswer(.good, stateBefore: .review, day: F.day + 12)
        #expect(!card.leech && card.misses == 0)
    }

    // MARK: Easier format

    @Test func easedCardAsksForAChoiceThenTypingAgain() throws {
        var card = F.newCard("a", .cloze)
        card.easeNext = true
        var session = ReviewSession(items: [try item(card)], surface: .session)
        let shownNext = session.next(now: F.now)
        let shown = try #require(shownNext)
        #expect(shown.prompt.isEased)
        #expect(shown.prompt.options.contains("started"), "the learner's own mistake is one of the options")
        #expect(throws: ReviewSessionError.answerDoesNotFitCard) {
            try session.submit(.typed("have started"), durationMs: 1, inputMode: .typed, at: F.now)
        }
        let outcome = try session.submit(.choice(try #require(shown.prompt.correctOption)), durationMs: 1000, inputMode: .choice, at: F.now)
        #expect(outcome.rating == .hard, "picking is not recall")
        let backNext = session.next(now: F.now.addingTimeInterval(400))
        let back = try #require(backNext)
        #expect(!back.prompt.isEased)
    }

    @Test func easedOptionsAreNeverRightAnswers() throws {
        var built = 0
        for e in Self.vocab {
            for type in [CardType.cloze, .recall, .collocation] {
                let full = CardPrompt.make(entry: e, type: type, glossPool: [])
                guard let eased = CardPrompt.eased(full, entry: e, mistakes: [], seed: 7) else { continue }
                built += 1
                let right = eased.options.filter { AnswerMatcher.match($0, prompt: full) != .wrong }
                #expect(right == [full.expected], "\(e.id) \(type)")
            }
        }
        #expect(built > 3000)
        let large = try Self.entry("false-friends-large")
        let full = CardPrompt.make(entry: large, type: .cloze, glossPool: [])
        let eased = try #require(CardPrompt.eased(full, entry: large, mistakes: ["big"], seed: 0))
        #expect(!eased.options.contains("big"), "a synonym fits the gap too")
    }

    // MARK: Times

    @Test func clockIgnoresTimeAway() {
        var clock = AnswerClock(start: F.now)
        #expect(clock.elapsedMs(at: F.now.addingTimeInterval(4)) == 4000)
        #expect(clock.elapsedMs(at: F.now.addingTimeInterval(6 * 3600)) == 30_000)
        clock.touch(at: F.now.addingTimeInterval(3600))
        #expect(clock.elapsedMs(at: F.now.addingTimeInterval(3605)) == 35_000)
        #expect(AnswerClock.clamp(22_000_000) == 300_000)
        #expect(AnswerClock.clamp(-5) == 0)
    }

    // MARK: Stored results

    @Test func savesBonusResults() throws {
        let db = try TenazDatabase.inMemory()
        let bonus = BonusExercise(id: "gm-1", kind: .grammar, text: "x ____", options: ["a", "b"], correctOption: 0)
        try BonusStore(database: db).record(BonusResultRecord(bonus, correct: false, answer: "b", durationMs: 99_999_999, surface: .overlay, at: F.now))
        let row = try #require(try db.reader.read { try BonusResultRecord.fetchOne($0) })
        #expect(row.exerciseId == "gm-1" && row.kind == "grammar" && row.surface == "overlay" && !row.correct && row.answerText == "b")
        #expect(row.durationMs == 300_000)
    }

    @Test func regradesOldAnswersWithoutTouchingTheOriginals() throws {
        let db = try TenazDatabase.inMemory()
        let vocab = try ["meeting-phrases-that-makes-sense", "error-pattern-have-started"].map(Self.entry)
        try ContentImporter.importVocab(vocab, into: db, now: F.now)
        func answer(_ cardId: String, _ text: String, _ i: Int, _ rating: Rating = .again) throws {
            try db.writer.write { db in
                let card = try #require(try CardRecord.fetchOne(db, key: cardId))
                var log = ReviewLogRecord(before: card, after: card, rating: rating, at: F.now.addingTimeInterval(Double(i) * 86400), durationMs: 1,
                                          inputMode: .typed, surface: .session, answerText: text)
                try log.insert(db)
            }
        }
        for i in 0 ..< 10 {
            try answer("meeting-phrases-that-makes-sense:L", "makes sense", i)
            try answer("error-pattern-have-started:C", "started", i)
        }
        try answer("error-pattern-have-started:C", "have started", 10, .good) // right last time, still a leech
        let report = try #require(try Regrader.run(vocab: vocab, in: db))
        #expect(report == Regrader.Report(checked: 21, corrected: 10, leeches: 1))
        try db.reader.read { (db: Database) throws in
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM review_log WHERE rating = 1") == 20)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM review_log WHERE regraded = 3 AND answerText = 'makes sense'") == 10)
            let fine = try #require(try CardRecord.fetchOne(db, key: "meeting-phrases-that-makes-sense:L"))
            #expect(fine.misses == 0 && !fine.leech)
            let leech = try #require(try CardRecord.fetchOne(db, key: "error-pattern-have-started:C"))
            #expect(leech.misses == 10 && leech.leech && leech.easeNext)
        }
        #expect(try Regrader.run(vocab: vocab, in: db) == nil, "nothing changed")
        var edited = vocab
        edited[0].accepted = nil
        #expect(try Regrader.run(vocab: edited, in: db)?.corrected == 0, "runs again when the vocabulary changes")
        #expect(try db.reader.read { try Int.fetchOne($0, sql: "SELECT COUNT(regraded) FROM review_log") } == 0)
    }
}
