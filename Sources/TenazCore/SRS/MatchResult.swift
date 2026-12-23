import Foundation

/// How a typed answer compares with the target.
public enum MatchResult: Equatable, Sendable {
    /// Same as the target after normalization.
    case exact
    /// Same as an accepted variant.
    case accepted
    /// One letter off in a word of 6+ letters, or only an apostrophe off in a phrase.
    case nearMiss
    /// Recall phrases only: one small word is missing ("paste in the chat" for "paste it in the chat").
    case missingWord(String)
    /// Good English that fits, but not the word or phrase the card teaches.
    case otherWords
    case wrong
}
