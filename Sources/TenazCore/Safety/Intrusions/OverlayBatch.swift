/// The word overlay's batch (F1): up to 3 auto-scorable cards (recognition, cloze, recall,
/// collocation), interleaved like the review queue so types do not repeat back to back; never production (that needs Claude) or spelling (needs audio).
public enum OverlayBatch {
    public static let size = 3
    public static let types: Set<CardType> = [.recognition, .cloze, .recall, .collocation]

    public static func pick(_ items: [SessionItem], size: Int = OverlayBatch.size) -> [SessionItem] {
        let pool = items.filter { types.contains($0.card.type) }
        return Array(ReviewQueue.interleave(pool, card: \.card, topic: \.note.topic, maxRun: QueueLimits.standard.maxSameInARow).prefix(size))
    }
}
