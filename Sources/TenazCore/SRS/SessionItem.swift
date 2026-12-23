import Foundation

/// One card in a review session, with its note and what it shows.
public struct SessionItem: Equatable, Sendable {
    public var card: CardRecord
    public var note: NoteRecord
    /// What is on screen: `full`, or `eased` while the card asks for the easier format.
    public private(set) var prompt: CardPrompt
    private let full: CardPrompt
    private let eased: CardPrompt?

    public init(card: CardRecord, note: NoteRecord, prompt: CardPrompt, eased: CardPrompt? = nil) {
        self.card = card
        self.note = note
        full = prompt
        self.eased = eased
        self.prompt = card.easeNext ? eased ?? prompt : prompt
    }

    /// The same item after an answer changed its card.
    func with(card: CardRecord) -> SessionItem {
        SessionItem(card: card, note: note, prompt: full, eased: eased)
    }
}
