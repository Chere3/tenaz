import Foundation
import GRDB

/// One scheduled card (`card` table). Times are Unix milliseconds; `buriedUntilDay` is a `yyyymmdd`
/// learning day through which the card is hidden (sibling burying).
public struct CardRecord: Codable, Equatable, Sendable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "card"

    public var id: String
    public var noteId: String
    public var type: CardType
    public var state: CardStatus
    public var step: Int?
    public var due: Int64
    public var stability: Double?
    public var difficulty: Double?
    public var reps: Int
    public var lapses: Int
    public var lastReview: Int64?
    public var desiredRetention: Double
    public var leech: Bool
    public var buriedUntilDay: Int?
    /// Misses in any state since the card was last remembered from review (corrected grades).
    public var misses = 0
    /// Misses on `missDay` (`yyyymmdd` learning day), across sessions and overlays.
    public var missesToday = 0
    public var missDay: Int?
    /// Show the easier format (`CardPrompt.eased`) before asking to type it again.
    public var easeNext = false

    /// Misses at which a card is a leech. FSRS lapses only count misses after graduating, so a card
    /// that never leaves its learning steps would never be caught by them.
    public static let leechMisses = 8
    /// Misses in one day that stop the card until tomorrow.
    public static let missesPerDay = 3

    public static func id(noteId: String, type: CardType) -> String { "\(noteId):\(type.rawValue)" }

    /// A never-reviewed card, due immediately.
    public init(noteId: String, type: CardType, desiredRetention: Double, now: Date) {
        id = Self.id(noteId: noteId, type: type)
        self.noteId = noteId
        self.type = type
        state = .new
        step = 0
        due = now.unixMilliseconds
        reps = 0
        lapses = 0
        self.desiredRetention = desiredRetention
        leech = false
    }

    /// The scheduler's view of this card.
    public var memory: MemoryState {
        let cardState: TenazCore.CardState = switch state {
        case .new, .learning: .learning
        case .review: .review
        case .relearning: .relearning
        }
        return MemoryState(
            stability: stability, difficulty: difficulty, state: cardState,
            due: Date(unixMilliseconds: due), lastReview: lastReview.map(Date.init(unixMilliseconds:)),
            reps: reps, lapses: lapses, step: state == .review ? nil : (step ?? 0)
        )
    }

    /// Copies a scheduler result back into the record.
    public mutating func apply(_ m: MemoryState) {
        state = CardStatus(m)
        step = m.step
        due = (m.due ?? Date()).unixMilliseconds
        stability = m.stability
        difficulty = m.difficulty
        reps = m.reps
        lapses = m.lapses
        lastReview = m.lastReview?.unixMilliseconds
    }

    /// The stop and leech rules, after an answer that found the card in `stateBefore`. Three misses in a
    /// day bury the card until tomorrow; a stopped card or a leech comes back in the easier format until
    /// one right answer. A Good from review (remembered a day or more later) clears the leech.
    public mutating func countAnswer(_ rating: Rating, stateBefore: CardStatus, day: Int) {
        if missDay != day { missesToday = 0 }
        missDay = day
        guard rating == .again else {
            easeNext = false
            if rating != .hard, stateBefore == .review {
                misses = 0
                leech = false
            }
            return
        }
        misses += 1
        missesToday += 1
        if misses >= Self.leechMisses { leech = true }
        if missesToday >= Self.missesPerDay { buriedUntilDay = max(buriedUntilDay ?? 0, day) }
        if leech || missesToday >= Self.missesPerDay { easeNext = true }
    }

    /// Missed too often on `day`: not shown again until the next learning day.
    public func isStopped(on day: Int) -> Bool { missDay == day && missesToday >= Self.missesPerDay }

    public var dueDate: Date { Date(unixMilliseconds: due) }
}
