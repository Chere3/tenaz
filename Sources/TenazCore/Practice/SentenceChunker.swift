import Foundation

/// Splits a reply into sentences so speech can start on the first one while the rest is synthesised.
/// Very short fragments ("Sure.") join the next sentence; a sentence never splits mid-abbreviation
/// for the common ones (Mr., Dr., e.g., i.e., vs.).
public enum SentenceChunker {
    static let abbreviations: Set<String> = ["mr.", "mrs.", "ms.", "dr.", "e.g.", "i.e.", "vs.", "etc.", "st."]
    static let minimumCharacters = 12

    public static func chunks(_ text: String) -> [String] {
        var sentences: [String] = []
        var current = ""
        for word in text.split(whereSeparator: \.isWhitespace).map(String.init) {
            current += current.isEmpty ? word : " " + word
            let ender = word.last.map { ".!?".contains($0) } ?? false
            if ender, !abbreviations.contains(word.lowercased()), current.count >= minimumCharacters {
                sentences.append(current)
                current = ""
            }
        }
        if !current.isEmpty {
            if current.count < minimumCharacters, let last = sentences.popLast() {
                sentences.append(last + " " + current)
            } else {
                sentences.append(current)
            }
        }
        return sentences
    }
}
