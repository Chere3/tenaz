import Foundation

/// When a bonus exercise takes a slot: after every `cardsBetween` vocabulary cards (1 slot in 4 by
/// default), never as the first slot. Review sessions insert the bonus between cards; overlay
/// batches swap it for one card, so the batch keeps its size and its 90 s limit. The count carries
/// across overlay batches.
public struct BonusCadence: Codable, Equatable, Sendable {
    public static let defaultCardsBetween = 3

    public var cardsBetween: Int
    public private(set) var cardsSinceBonus: Int

    public init(cardsBetween: Int = BonusCadence.defaultCardsBetween, cardsSinceBonus: Int = 0) {
        self.cardsBetween = max(1, cardsBetween)
        self.cardsSinceBonus = max(0, cardsSinceBonus)
    }

    /// Review: a bonus is due before the next card.
    public var isDue: Bool { cardsSinceBonus >= cardsBetween }

    public mutating func cardShown() { cardsSinceBonus += 1 }
    public mutating func bonusShown() { cardsSinceBonus = 0 }

    /// Overlay: the slot (index into a batch of `size` cards) the bonus would replace, or nil when
    /// none is due inside this batch. Never slot 0, where the early-input guard is still running.
    public func overlaySlot(batch size: Int) -> Int? {
        guard size >= 2 else { return nil }
        let slot = max(1, cardsBetween - cardsSinceBonus)
        return slot < size ? slot : nil
    }

    /// Overlay: count the batch once it is built (`bonusAt` = the slot used, nil if none).
    public mutating func overlayBatch(size: Int, bonusAt: Int?) {
        if let bonusAt {
            cardsSinceBonus = max(0, size - 1 - bonusAt)
        } else {
            cardsSinceBonus += size
        }
    }
}
