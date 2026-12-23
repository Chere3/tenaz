import Foundation

/// Time spent on one answer, without the time away from it: a gap with no input counts for at most
/// `idleGap`, and the total for at most `maxAnswer`.
public struct AnswerClock: Equatable, Sendable {
    public static let idleGap: TimeInterval = 30
    public static let maxAnswer: TimeInterval = 5 * 60

    private var last: Date
    private var active: TimeInterval = 0

    public init(start: Date) { last = start }

    /// The learner did something (a keystroke, a tap).
    public mutating func touch(at now: Date) {
        active += gap(now)
        last = max(last, now)
    }

    public func elapsedMs(at now: Date) -> Int { Self.clamp(Int((active + gap(now)) * 1000)) }

    /// The cap alone, for callers that only know start and end.
    public static func clamp(_ ms: Int) -> Int { min(max(0, ms), Int(maxAnswer * 1000)) }

    private func gap(_ now: Date) -> TimeInterval { min(max(0, now.timeIntervalSince(last)), Self.idleGap) }
}
