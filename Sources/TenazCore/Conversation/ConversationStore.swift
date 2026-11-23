import Foundation
import GRDB

/// The `detail` JSON of a conversation `practice_session` row.
public struct ConversationDetail: Codable, Equatable, Sendable {
    public var situation: String
    public var turns: [ConversationTurn]
    public var summary: ConversationSummary?
}

/// Saves a finished conversation: corrections into `error_ledger` (they feed reviews and the bonus
/// "fix" exercise), then the session through `PracticeStore.finish` (credit, XP).
public struct ConversationStore {
    public let database: TenazDatabase

    public init(database: TenazDatabase) { self.database = database }

    public static func record(_ state: ConversationState, startedAt: Date, endedAt: Date) -> PracticeSessionRecord {
        let detail = ConversationDetail(situation: state.situation.id, turns: state.turns, summary: state.summary)
        let json = (try? JSONEncoder().encode(detail)).map { String(decoding: $0, as: UTF8.self) }
        return PracticeSessionRecord(mode: .conversation, kind: state.situation.scenario.rawValue, startedAt: startedAt,
                                     endedAt: endedAt, turns: state.learnerTurns, typedTurns: state.typedTurns,
                                     learnerWords: state.learnerWords, score: state.summary?.score, detail: json)
    }

    @discardableResult
    public func finish(_ state: ConversationState, startedAt: Date, endedAt: Date = Date(), engine: GamificationEngine?) throws
        -> (session: PracticeSessionRecord, effects: GamificationEffects?) {
        try saveCorrections(state.allCorrections, at: endedAt)
        return try PracticeStore(database: database).finish(Self.record(state, startedAt: startedAt, endedAt: endedAt), engine: engine)
    }

    /// Same upsert as exam grading: unique by category + lowercased example; repeats bump the count.
    public func saveCorrections(_ list: [ConversationCorrection], at date: Date) throws {
        let now = date.unixMilliseconds
        try database.writer.write { db in
            for c in list {
                let example = c.said.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard !example.isEmpty else { continue }
                try db.execute(sql: """
                    INSERT INTO error_ledger (category, example, correction, ruleShort, count, firstSeen, lastSeen)
                    VALUES (?, ?, ?, ?, 1, ?, ?)
                    ON CONFLICT(category, example) DO UPDATE SET count = count + 1, lastSeen = excluded.lastSeen,
                        correction = excluded.correction, ruleShort = excluded.ruleShort
                    """, arguments: [c.category, example, c.better, c.why, now, now])
            }
        }
    }
}

/// Talks to Claude for a conversation. Behind a protocol so snapshots, tests and the self-test never
/// spawn `claude`.
public protocol ConversationReplying: Sendable {
    func reply(_ situation: ConversationSituation, turns: [ConversationTurn], closing: Bool) async throws -> ConversationReply
    func summarize(_ situation: ConversationSituation, turns: [ConversationTurn]) async throws -> ConversationSummary
}

/// The real one: slim `claude -p` calls with a short timeout (the app retries once, then asks).
public struct ClaudeConversationReplier: ConversationReplying {
    public static let replyTimeout: Duration = .seconds(25)
    public static let summaryTimeout: Duration = .seconds(60)
    public let cli: ClaudeCLI

    public init(cli: ClaudeCLI) { self.cli = cli }

    public func reply(_ situation: ConversationSituation, turns: [ConversationTurn], closing: Bool) async throws -> ConversationReply {
        try await cli.structured(ConversationReply.self, prompt: ConversationPrompt.replyPrompt(situation, turns: turns, closing: closing),
                                 system: ConversationPrompt.replySystem(situation), schema: ConversationPrompt.replySchema,
                                 timeout: Self.replyTimeout)
    }

    public func summarize(_ situation: ConversationSituation, turns: [ConversationTurn]) async throws -> ConversationSummary {
        try await cli.structured(ConversationSummary.self, prompt: ConversationPrompt.summaryPrompt(situation, turns: turns),
                                 system: ConversationPrompt.summarySystem(situation), schema: ConversationPrompt.summarySchema,
                                 timeout: Self.summaryTimeout)
    }
}
