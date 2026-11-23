import SwiftUI
import TenazCore

/// End of session on `.good`: the score as hero (or "Saved" when Claude could not score), the four
/// criteria, phrases to keep, and the fixes that went into your reviews. One pill: Done.
struct ConversationSummaryView: View {
    let state: ConversationState
    let xp: Int?
    let stage: TenaStage
    let close: () -> Void

    static let column: CGFloat = 560

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.l) {
            VStack(alignment: .leading, spacing: Tokens.Space.xs) {
                Text(state.situation.title)
                    .font(Typography.label)
                    .foregroundStyle(Tokens.ink)
                Text(hero)
                    .font(Typography.displayL)
                    .foregroundStyle(Tokens.ink)
                Text(subline)
                    .font(Typography.body)
                    .foregroundStyle(Tokens.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let s = state.summary {
                HStack(spacing: Tokens.Space.l) {
                    criterion("Fluency", s.fluency)
                    criterion("Grammar", s.grammar)
                    criterion("Vocabulary", s.vocabulary)
                    criterion("Task", s.task)
                }
                if !s.phrases.isEmpty {
                    section("Phrases to keep") {
                        ForEach(s.phrases, id: \.self) { p in
                            Text("“\(p)”").font(Typography.title).foregroundStyle(Tokens.ink)
                        }
                    }
                }
            }
            let fixes = Array(state.allCorrections.prefix(4))
            if !fixes.isEmpty {
                section("Fixes added to your reviews") {
                    ForEach(fixes, id: \.self) { c in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.said).font(Typography.label).strikethrough().foregroundStyle(Tokens.ink.opacity(0.7))
                            ConversationRecast(correction: c)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
            Button(action: close) {
                HStack(spacing: Tokens.Space.s) {
                    Text("Done")
                    KeyCap("Return")
                }
            }
            .buttonStyle(.fat)
            .frame(width: 280)
            .keyboardShortcut(.defaultAction)
        }
        .frame(width: Self.column, alignment: .leading)
        .padding(.leading, 56)
        .padding(.vertical, 44)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            BleedTena(mood: .proud, stage: stage, corner: .bottomTrailing, heightShare: 0.6, textEdge: 56 + Self.column)
        }
        .clipped()
        .flood(.good)
    }

    private var hero: String {
        guard let s = state.summary else { return state.learnerTurns == 0 ? "Nothing yet" : "Saved" }
        return "\(Int((s.score * 100).rounded()))%"
    }

    private var subline: String {
        var parts: [String] = []
        if state.learnerTurns == 0 { return "You ended before your first turn, so nothing was saved." }
        if let note = state.summary?.note, !note.isEmpty { parts.append(note) } else if state.summary == nil {
            parts.append("Claude couldn't score this one, but your turns count.")
        }
        parts.append("\(state.learnerTurns) turns, \(state.learnerWords) words\(xp.map { $0 > 0 ? ", +\($0) XP" : "" } ?? "").")
        return parts.joined(separator: " ")
    }

    private func criterion(_ name: String, _ value: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)/5").font(Typography.numeric(26)).foregroundStyle(Tokens.ink)
            Text(name).font(Typography.label).foregroundStyle(Tokens.ink)
        }
        .accessibilityElement(children: .combine)
    }

    private func section(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Tokens.Space.xs) {
            Text(title).font(Typography.label).foregroundStyle(Tokens.ink.opacity(0.75))
            Rectangle().fill(Tokens.ink.opacity(0.12)).frame(height: 1)
            content()
        }
    }
}
