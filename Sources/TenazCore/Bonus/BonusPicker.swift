import Foundation
import GRDB

/// Picks the next bonus exercise. Pure: the bank, the exposure history, the error ledger and the
/// audio cache check come in.
///
/// - Bank items go through `ExposurePicker(surface: .review)`: nothing shown (by id or group) in the
///   last 180 days, the same cooldown exams use, so a bonus never repeats soon and exams skip it.
/// - Kinds rotate: never the kind of the previous bonus when another kind has candidates.
/// - Listening is offered only for lines whose neural audio is already cached.
/// - `compact` (overlays) keeps only quick ones: short sentences, few chunks.
public struct BonusPicker: Sendable {
    /// Levels near the learner (B1+ → B2/C1); the rest only when none of these is left.
    public static let levels: Set<String> = ["B1", "B1+", "B2", "B2+"]
    public static let compactWords = 16
    public static let compactChunks = 6
    public static let compactFixLength = 110
    /// The error ledger rows the picker looks at (most frequent first).
    public static let ledgerLimit = 200

    public let now: Date
    public let compact: Bool
    private let exposure: ExposurePicker
    private let pools: [BonusKind: [ExamItem]]
    private let mistakes: [ErrorLedgerRecord]

    /// - Parameters:
    ///   - reserved: item ids exams pin by id (never used as a bonus).
    ///   - isCached: whether a spoken line (text, voice) has cached neural audio.
    public init(library: [ExamItem], history: [ExposureRecord], errors: [ErrorLedgerRecord], now: Date, compact: Bool,
                reserved: Set<String> = [], isCached: (String, String?) -> Bool) {
        self.now = now
        self.compact = compact
        exposure = ExposurePicker(surface: .review, library: library, history: history, now: now)
        func short(_ s: String?) -> Bool {
            guard let s, !s.isEmpty else { return false }
            return !compact || s.split(whereSeparator: \.isWhitespace).count <= Self.compactWords
        }
        func fourOptions(_ item: ExamItem) -> Bool {
            guard let options = item.options, options.count == 4, let i = item.answer?.index else { return false }
            return options.indices.contains(i)
        }
        var pools: [BonusKind: [ExamItem]] = [:]
        for item in library where !reserved.contains(item.id) {
            switch item.type {
            case .grammarMC where fourOptions(item) && short(item.sentence) && (item.sentence ?? "").contains("____"):
                pools[.grammar, default: []].append(item)
            case .buildSentence where item.answer?.text != nil:
                let count = item.chunks?.count ?? 0
                if count >= 2, count <= (compact ? Self.compactChunks : 8) { pools[.order, default: []].append(item) }
            case .listenResponse where fourOptions(item) && short(item.prompt) && isCached(item.prompt ?? "", item.voice):
                pools[.listen, default: []].append(item)
            default:
                break
            }
        }
        for (kind, pool) in pools {
            let near = pool.filter { Self.levels.contains($0.cefr) }
            pools[kind] = near.isEmpty ? pool : near
        }
        self.pools = pools

        let cutoff = now.addingTimeInterval(-ExposurePicker.examCooldown).unixMilliseconds
        let recent = Set(history.filter { $0.ts >= cutoff }.map(\.itemId))
        mistakes = errors.filter { row in
            let wrong = row.example.trimmingCharacters(in: .whitespacesAndNewlines)
            let right = row.correction.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !wrong.isEmpty, !right.isEmpty, wrong.caseInsensitiveCompare(right) != .orderedSame else { return false }
            guard !compact || max(wrong.count, right.count) <= Self.compactFixLength else { return false }
            return row.id.map { !recent.contains(Self.ledgerId($0)) } ?? false
        }
    }

    public static func ledgerId(_ id: Int64) -> String { "ledger:\(id)" }

    /// Kinds with something left to show, in rotation order.
    public var availableKinds: [BonusKind] {
        BonusKind.allCases.filter { $0 == .fix ? !mistakes.isEmpty : !(pools[$0] ?? []).isEmpty }
    }

    /// The next exercise, or nil when the bank has nothing quick to offer.
    /// `lastId` is the exercise shown just before: never picked again, even when the pool is down to it.
    public func pick(after last: BonusKind?, lastId: String? = nil, rng: inout SeededRandom) -> BonusExercise? {
        let kinds = availableKinds
        guard !kinds.isEmpty else { return nil }
        let fresh = kinds.filter { $0 != last }
        let choices = fresh.isEmpty ? kinds : fresh
        let kind = choices[Int.random(in: 0 ..< choices.count, using: &rng)]
        if kind == .fix { return fix(avoiding: lastId, rng: &rng) }
        guard let item = exposure.pick((pools[kind] ?? []).filter { $0.id != lastId }, rng: &rng) else { return nil }
        return Self.exercise(item, kind: kind)
    }

    static func exercise(_ item: ExamItem, kind: BonusKind) -> BonusExercise {
        switch kind {
        case .grammar:
            return BonusExercise(id: item.id, kind: .grammar, text: item.sentence ?? "", options: item.options ?? [],
                                 correctOption: item.answer?.index, explanation: item.explanation, item: item)
        case .order:
            let answers = [item.answer?.text].compactMap { $0 } + (item.accepted ?? [])
            return BonusExercise(id: item.id, kind: .order, text: item.context ?? "", chunks: item.chunks ?? [], answers: answers,
                                 explanation: item.explanation, item: item)
        case .listen:
            return BonusExercise(id: item.id, kind: .listen, text: item.prompt ?? "", detail: item.voice, options: item.options ?? [],
                                 correctOption: item.answer?.index, explanation: item.explanation, item: item)
        case .fix:
            preconditionFailure("mistakes are not bank items")
        }
    }

    /// The most frequent mistake not shown in 180 days; ties broken at random. Two versions, shuffled.
    private func fix(avoiding lastId: String?, rng: inout SeededRandom) -> BonusExercise? {
        let rows = mistakes.filter { $0.id.map(Self.ledgerId) != lastId }
        guard let top = rows.map(\.count).max() else { return nil }
        let tied = rows.filter { $0.count == top }
        let row = tied[Int.random(in: 0 ..< tied.count, using: &rng)]
        let right = row.correction.trimmingCharacters(in: .whitespacesAndNewlines)
        let wrong = row.example.trimmingCharacters(in: .whitespacesAndNewlines)
        let rightFirst = Bool.random(using: &rng)
        return BonusExercise(id: Self.ledgerId(row.id ?? 0), kind: .fix, text: "Which one is right?", detail: row.ruleShort,
                             options: rightFirst ? [right, wrong] : [wrong, right], correctOption: rightFirst ? 0 : 1,
                             explanation: row.ruleShort)
    }
}

/// Reads what the picker needs from the database and logs what was shown.
public struct BonusStore: Sendable {
    public let database: TenazDatabase

    public init(database: TenazDatabase) { self.database = database }

    public func mistakes(limit: Int = BonusPicker.ledgerLimit) throws -> [ErrorLedgerRecord] {
        try database.reader.read { db in
            try ErrorLedgerRecord.order(Column("count").desc, Column("lastSeen").desc).limit(limit).fetchAll(db)
        }
    }

    public func history() throws -> [ExposureRecord] { try ExposureStore(database: database).all() }

    public func shown(_ exercise: BonusExercise, at date: Date) throws {
        try ExposureStore(database: database).record(exercise.exposure(at: date))
    }
}
