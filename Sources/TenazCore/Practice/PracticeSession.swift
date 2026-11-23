import Foundation
import GRDB

/// One finished Practice session (`practice_session` table). Shared by both modes; each mode keeps
/// its own per-turn or per-attempt data as JSON in `detail` (format owned by that mode). Transcripts
/// stay in this local database only.
public struct PracticeSessionRecord: Codable, Equatable, Sendable, FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "practice_session"

    public var id: Int64?
    /// `PracticeMode` raw value.
    public var mode: String
    /// `ConversationScenario` or `PronunciationDrill` raw value.
    public var kind: String
    public var startedAt: Int64
    public var endedAt: Int64
    /// Learner turns (conversation) or attempts (pronunciation).
    public var turns: Int
    /// Of those, how many were typed instead of spoken.
    public var typedTurns: Int
    /// Words the learner produced (spoken or typed).
    public var learnerWords: Int
    /// 0...1: Claude's rubric (conversation) or the local accuracy (pronunciation); nil = not scored.
    public var score: Double?
    /// XP the session earned (filled by `PracticeStore.finish`).
    public var xp: Int
    /// Mode-specific JSON (turns, attempts, feedback).
    public var detail: String?

    public init(mode: PracticeMode, kind: String, startedAt: Date, endedAt: Date, turns: Int, typedTurns: Int = 0,
                learnerWords: Int, score: Double? = nil, detail: String? = nil) {
        self.mode = mode.rawValue
        self.kind = kind
        self.startedAt = startedAt.unixMilliseconds
        self.endedAt = endedAt.unixMilliseconds
        self.turns = turns
        self.typedTurns = typedTurns
        self.learnerWords = learnerWords
        self.score = score
        xp = 0
        self.detail = detail
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

/// v-practice: the shared session table.
enum PracticeSchema {
    static func register(_ m: inout DatabaseMigrator) {
        m.registerMigration("practice_v1") { db in
            try db.create(table: "practice_session") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("mode", .text).notNull()
                t.column("kind", .text).notNull()
                t.column("startedAt", .integer).notNull()
                t.column("endedAt", .integer).notNull()
                t.column("turns", .integer).notNull()
                t.column("typedTurns", .integer).notNull().defaults(to: 0)
                t.column("learnerWords", .integer).notNull()
                t.column("score", .double)
                t.column("xp", .integer).notNull().defaults(to: 0)
                t.column("detail", .text)
            }
            try db.create(index: "practice_session_mode", on: "practice_session", columns: ["mode", "kind", "startedAt"])
        }
    }
}

/// How a finished session counts (docs/design/practice.md §5). A session that clears the floor is one
/// production for the daily minimum; it never adds correct retrievals, so it cannot qualify a day alone.
public enum PracticeCredit {
    /// Conversation: at least this many learner turns and words.
    public static let conversationTurns = 3
    public static let conversationWords = 25
    /// Pronunciation: at least this many attempts.
    public static let pronunciationAttempts = 8
    /// Quality when the session has no score (Claude down): the local floor, like Write.
    public static let unscoredQuality = 0.5

    /// Anti-farming key: XP for the same mode + kind shrinks with each repeat the same day.
    public static func refId(_ s: PracticeSessionRecord) -> String { "practice.\(s.mode).\(s.kind)" }

    /// The gamification event for the session, or nil when it is below the floor.
    public static func event(for s: PracticeSessionRecord) -> GamificationEvent? {
        let mode = PracticeMode(rawValue: s.mode)
        let clears = switch mode {
        case .conversation: s.turns >= conversationTurns && s.learnerWords >= conversationWords
        case .pronunciation: s.turns >= pronunciationAttempts
        case nil: false
        }
        guard clears else { return nil }
        let quality = min(1, max(0, s.score ?? unscoredQuality))
        let kind: Production.Kind = s.typedTurns * 2 > s.turns ? .written : .spoken
        return .productionDone(Production(refId: refId(s), quality: quality, words: s.learnerWords, kind: kind))
    }
}

/// Saves sessions and applies their credit. Builders call `finish` once per session and never call
/// `GamificationEngine.handle` themselves.
public struct PracticeStore: Sendable {
    public let database: TenazDatabase

    public init(database: TenazDatabase) { self.database = database }

    /// Applies the credit (if any), stores the session with its XP and returns the saved row and the effects.
    @discardableResult
    public func finish(_ session: PracticeSessionRecord, engine: GamificationEngine?) throws
        -> (session: PracticeSessionRecord, effects: GamificationEffects?) {
        var row = session
        var effects: GamificationEffects?
        if let engine, let event = PracticeCredit.event(for: session) {
            effects = try engine.handle(event)
            row.xp = effects?.xp ?? 0
        }
        try database.writer.write { db in try row.insert(db) }
        return (row, effects)
    }

    /// Sessions of one mode, newest first.
    public func recent(_ mode: PracticeMode, limit: Int = 50) throws -> [PracticeSessionRecord] {
        try database.reader.read { db in
            try PracticeSessionRecord.filter(Column("mode") == mode.rawValue)
                .order(Column("startedAt").desc).limit(limit).fetchAll(db)
        }
    }
}
