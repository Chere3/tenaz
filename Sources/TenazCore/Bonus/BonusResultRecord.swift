import Foundation
import GRDB

/// One answered bonus exercise (`bonus_result` table). Bonus exercises are not cards, so they have no
/// `review_log` row; one that was shown but never answered has only its `exposure`.
public struct BonusResultRecord: Codable, Equatable, Sendable, FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "bonus_result"

    public var id: Int64?
    public var ts: Int64
    public var exerciseId: String
    public var kind: String
    public var surface: String
    public var correct: Bool
    /// "I don't know", rather than a wrong answer.
    public var gaveUp: Bool
    public var answerText: String?
    public var durationMs: Int

    public init(_ exercise: BonusExercise, correct: Bool, gaveUp: Bool = false, answer: String?, durationMs: Int,
                surface: ReviewSurface, at date: Date) {
        ts = date.unixMilliseconds
        exerciseId = exercise.id
        kind = exercise.kind.rawValue
        self.surface = surface.rawValue
        self.correct = correct
        self.gaveUp = gaveUp
        answerText = answer
        self.durationMs = AnswerClock.clamp(durationMs)
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

public extension BonusStore {
    func record(_ result: BonusResultRecord) throws {
        try database.writer.write { db in
            var row = result
            try row.insert(db)
        }
    }
}
