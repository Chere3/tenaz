import Foundation
import Testing
@testable import TenazCore

/// Bonus exercises between vocabulary cards: cadence, picking, exposure and grading.
struct BonusTests {
    static let now = Date(timeIntervalSince1970: 1_793_000_000)
    static let day: TimeInterval = 86_400

    static func grammar(_ id: String, cefr: String = "B2", group: String? = nil, sentence: String = "She is interested ____ data.") -> ExamItem {
        let g = group.map { ", \"group\": \"\($0)\"" } ?? ""
        return try! ExamFixtures.item("""
            {"id": "\(id)", "type": "grammarMC", "cefr": "\(cefr)", "sentence": "\(sentence)",
             "options": ["in", "on", "at", "for"], "answer": 0, "explanation": "interested in", "pattern": "preposition"\(g)}
            """)
    }

    static func order(_ id: String, chunks: Int = 5) -> ExamItem {
        let words = (1 ... chunks).map { "w\($0)" }
        let list = words.map { "\"\($0)\"" }.joined(separator: ", ")
        return try! ExamFixtures.item("""
            {"id": "\(id)", "type": "buildSentence", "cefr": "B1", "context": "Are you free?", "chunks": [\(list)],
             "answer": "\(words.joined(separator: " "))", "accepted": []}
            """)
    }

    static func listen(_ id: String, prompt: String = "Is this for pickup or delivery?") -> ExamItem {
        try! ExamFixtures.item("""
            {"id": "\(id)", "type": "listenResponse", "cefr": "B1", "voice": "female", "prompt": "\(prompt)",
             "options": ["a", "b", "c", "I will pick it up."], "answer": 3, "explanation": "pickup"}
            """)
    }

    static func mistake(_ id: Int64, count: Int = 1, example: String = "I am agree.", correction: String = "I agree.") -> ErrorLedgerRecord {
        ErrorLedgerRecord(id: id, category: "verb", example: example, correction: correction, ruleShort: "agree is a verb",
                          count: count, firstSeen: 0, lastSeen: 0, noteId: nil)
    }

    static func picker(_ library: [ExamItem], history: [ExposureRecord] = [], errors: [ErrorLedgerRecord] = [], compact: Bool = false,
                       reserved: Set<String> = [], cached: Bool = true) -> BonusPicker {
        BonusPicker(library: library, history: history, errors: errors, now: now, compact: compact, reserved: reserved) { _, _ in cached }
    }

    // MARK: Cadence

    @Test func reviewCadenceIsOneSlotInFourAndNeverFirst() {
        var cadence = BonusCadence()
        var slots: [Bool] = []
        for _ in 0 ..< 12 {
            if cadence.isDue {
                cadence.bonusShown()
                slots.append(true)
            } else {
                cadence.cardShown()
                slots.append(false)
            }
        }
        #expect(slots.first == false)
        #expect(slots == [false, false, false, true, false, false, false, true, false, false, false, true])
    }

    @Test func overlayCadenceReplacesACardAndCarriesAcrossBatches() {
        var cadence = BonusCadence()
        var placed: [Int?] = []
        for _ in 0 ..< 4 {
            let slot = cadence.overlaySlot(batch: 3)
            placed.append(slot)
            cadence.overlayBatch(size: 3, bonusAt: slot)
        }
        // 3 cards, then a bonus in slot 1 (after 3 more cards in all), then slot 2, then none.
        #expect(placed == [nil, 1, 2, nil])
        #expect(placed.allSatisfy { $0 != 0 })
        #expect(BonusCadence(cardsSinceBonus: 9).overlaySlot(batch: 3) == 1)
        #expect(BonusCadence(cardsSinceBonus: 9).overlaySlot(batch: 1) == nil)
    }

    // MARK: Picking

    @Test func skipsItemsAndGroupsShownInTheExamCooldown() {
        let library = [Self.grammar("g1", group: "x"), Self.grammar("g2", group: "x"), Self.grammar("g3")]
        let history = [ExposureRecord(itemId: "g1", groupId: "x", surface: .exam, at: Self.now.addingTimeInterval(-30 * Self.day))]
        let picker = Self.picker(library, history: history)
        var rng = SeededRandom(seed: 7)
        for _ in 0 ..< 20 { #expect(picker.pick(after: nil, rng: &rng)?.id == "g3") }
    }

    @Test func neverRepeatsTheLastExerciseEvenInATinyPool() {
        var rng = SeededRandom(seed: 5)
        #expect(Self.picker([Self.grammar("g1")]).pick(after: .grammar, lastId: "g1", rng: &rng) == nil)
        let two = Self.picker([Self.grammar("g1"), Self.grammar("g2")])
        for _ in 0 ..< 20 { #expect(two.pick(after: nil, lastId: "g1", rng: &rng)?.id == "g2") }
        let fixes = Self.picker([], errors: [Self.mistake(1), Self.mistake(2)])
        for _ in 0 ..< 20 { #expect(fixes.pick(after: nil, lastId: "ledger:1", rng: &rng)?.id == "ledger:2") }
    }

    @Test func reservedIdsAreNeverPicked() {
        let picker = Self.picker([Self.grammar("g1"), Self.grammar("g2")], reserved: ["g1"])
        var rng = SeededRandom(seed: 3)
        for _ in 0 ..< 20 { #expect(picker.pick(after: nil, rng: &rng)?.id == "g2") }
    }

    @Test func listeningNeedsCachedAudio() {
        #expect(Self.picker([Self.listen("l1")], cached: false).availableKinds.isEmpty)
        #expect(Self.picker([Self.listen("l1")], cached: true).availableKinds == [.listen])
    }

    @Test func compactKeepsOnlyQuickOnes() {
        let long = Self.grammar("g-long", sentence: "This is a very long sentence that keeps going and going well past what fits ____ an overlay card.")
        let picker = Self.picker([long, Self.order("o-long", chunks: 8), Self.order("o-short", chunks: 5)], compact: true)
        var rng = SeededRandom(seed: 1)
        #expect(picker.availableKinds == [.order])
        for _ in 0 ..< 10 { #expect(picker.pick(after: nil, rng: &rng)?.id == "o-short") }
        #expect(Self.picker([long, Self.order("o-long", chunks: 8)]).availableKinds == [.grammar, .order])
    }

    @Test func prefersLevelsNearTheLearner() {
        let picker = Self.picker([Self.grammar("g-c2", cefr: "C2"), Self.grammar("g-b2", cefr: "B2")])
        var rng = SeededRandom(seed: 5)
        for _ in 0 ..< 20 { #expect(picker.pick(after: nil, rng: &rng)?.id == "g-b2") }
    }

    @Test func kindsRotate() {
        let picker = Self.picker([Self.grammar("g1"), Self.order("o1")], errors: [Self.mistake(1)])
        var rng = SeededRandom(seed: 11)
        var last: BonusKind?
        for _ in 0 ..< 30 {
            let kind = picker.pick(after: last, rng: &rng)?.kind
            #expect(kind != nil && kind != last)
            last = kind
        }
    }

    @Test func mistakesComeFromTheLedger() throws {
        let errors = [Self.mistake(1, count: 1), Self.mistake(2, count: 5, example: "He don't know.", correction: "He doesn't know."),
                      Self.mistake(3, count: 9, example: "Same.", correction: "same.")]
        let picker = Self.picker([], errors: errors)
        var rng = SeededRandom(seed: 2)
        let fix = try #require(picker.pick(after: nil, rng: &rng))
        // #3 is no mistake (only case differs); #2 is the most frequent.
        #expect(fix.kind == .fix && fix.id == "ledger:2")
        #expect(fix.answerText == "He doesn't know." && Set(fix.options) == ["He don't know.", "He doesn't know."])
        #expect(fix.isCorrect(choice: fix.correctOption ?? -1))
        let shown = [ExposureRecord(itemId: "ledger:2", surface: .review, at: Self.now.addingTimeInterval(-Self.day))]
        #expect(Self.picker([], history: shown, errors: errors).pick(after: nil, rng: &rng)?.id == "ledger:1")
    }

    @Test func pickingIsDeterministicForASeed() {
        let library = (1 ... 30).map { Self.grammar("g\($0)") } + (1 ... 30).map { Self.order("o\($0)") }
        let picker = Self.picker(library, errors: [Self.mistake(1)])
        func run() -> [String] {
            var rng = SeededRandom(seed: 99)
            var last: BonusKind?
            return (0 ..< 10).compactMap { _ in
                let e = picker.pick(after: last, rng: &rng)
                last = e?.kind
                return e?.id
            }
        }
        #expect(run() == run())
    }

    @Test func nothingQuickMeansNil() {
        var rng = SeededRandom(seed: 1)
        #expect(Self.picker([]).pick(after: nil, rng: &rng) == nil)
    }

    // MARK: Grading and exposure

    @Test func gradesOrderAndChoice() throws {
        var rng = SeededRandom(seed: 4)
        let order = try #require(Self.picker([Self.order("o1", chunks: 3)]).pick(after: nil, rng: &rng))
        #expect(order.isCorrect(order: ["w1", "w2", "w3"]))
        #expect(!order.isCorrect(order: ["w2", "w1", "w3"]))
        let grammar = try #require(Self.picker([Self.grammar("g1")]).pick(after: nil, rng: &rng))
        #expect(grammar.isCorrect(choice: 0) && !grammar.isCorrect(choice: 1) && grammar.answerText == "in")
    }

    @Test func exposureKeepsTheGroupSoExamsExcludeIt() throws {
        let library = [Self.grammar("g1", group: "x"), Self.grammar("g2", group: "x")]
        var rng = SeededRandom(seed: 4)
        let bonus = try #require(Self.picker(library).pick(after: nil, rng: &rng))
        let row = bonus.exposure(at: Self.now)
        #expect(row.surface == "review" && row.groupId == "x")
        let exam = ExposurePicker(surface: .exam, library: library, history: [row], now: Self.now.addingTimeInterval(Self.day))
        #expect(exam.excludedIds(library) == ["g1", "g2"])
    }

    @Test func storeRecordsAndReadsBack() throws {
        let db = try TenazDatabase.inMemory()
        let store = BonusStore(database: db)
        var rng = SeededRandom(seed: 4)
        let bonus = try #require(Self.picker([Self.grammar("g1")]).pick(after: nil, rng: &rng))
        try store.shown(bonus, at: Self.now)
        #expect(try store.history().map(\.itemId) == ["g1"])
        #expect(try store.mistakes().isEmpty)
    }
}
