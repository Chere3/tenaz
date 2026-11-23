import SwiftUI
import TenazCore

/// The target line word by word after an attempt. Every state has a mark and a word, never colour
/// alone: matched = plain ink, unsure = dotted underline, substituted = struck with what was heard
/// under it, missed = struck and faded.
struct AlignedWordsView: View {
    let result: WordAlignment.Result
    var font: Font = Typography.display(34, weight: 800)

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.m) {
            FlowLayout(spacing: 12, lineSpacing: 10) {
                ForEach(Array(result.words.enumerated()), id: \.offset) { _, w in
                    word(w)
                }
            }
            legend
        }
    }

    @ViewBuilder
    private func word(_ w: WordAlignment.Word) -> some View {
        switch w.status {
        case .matched:
            Text(w.target).font(font).foregroundStyle(Tokens.ink)
        case .unsure:
            Text(w.target).font(font).foregroundStyle(Tokens.ink)
                .underline(pattern: .dot, color: Tokens.ink)
                .accessibilityLabel("\(w.target), unclear")
        case .substituted:
            VStack(alignment: .leading, spacing: 0) {
                Text(w.target).font(font).foregroundStyle(Tokens.ink)
                    .strikethrough(color: Tokens.ink)
                Text(w.heard.map { "heard \($0)" } ?? "")
                    .font(Typography.label)
                    .foregroundStyle(Tokens.ink.opacity(0.7))
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(w.target), heard \(w.heard ?? "something else")")
        case .missed:
            Text(w.target).font(font).foregroundStyle(Tokens.ink.opacity(0.4))
                .strikethrough(color: Tokens.ink.opacity(0.6))
                .accessibilityLabel("\(w.target), not heard")
        }
    }

    private var legend: some View {
        let counts = Dictionary(grouping: result.words, by: \.status).mapValues(\.count)
        var parts = ["\(counts[.matched] ?? 0) clear"]
        if let n = counts[.unsure] { parts.append("\(n) unclear (dotted)") }
        if let n = counts[.substituted] { parts.append("\(n) heard as another word (struck)") }
        if let n = counts[.missed] { parts.append("\(n) not heard (faded)") }
        return Text(parts.joined(separator: " · "))
            .font(Typography.label)
            .foregroundStyle(Tokens.ink.opacity(0.7))
    }
}
