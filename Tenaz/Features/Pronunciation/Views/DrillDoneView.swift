import SwiftUI
import TenazCore

/// End of a session on mint: the local score as the hero, what counted, the words to work on, Tena whole.
struct DrillDoneView: View {
    let drill: PronunciationDrill
    let summary: PronunciationModel.Summary
    let close: () -> Void

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            VStack(alignment: .leading, spacing: Tokens.Space.m) {
                Text("\(drill.title) done")
                    .font(Typography.title)
                    .foregroundStyle(Tokens.ink.opacity(0.75))
                Text(summary.score.map { "\(Int(($0 * 100).rounded()))%" } ?? "\(summary.attempts)")
                    .font(Typography.numberHero)
                    .foregroundStyle(Tokens.ink)
                    .lineLimit(1)
                Text(summary.score == nil ? "answers, no speaking scored" : "clear, from \(summary.spoken) spoken attempts")
                    .font(Typography.title)
                    .foregroundStyle(Tokens.ink)
                Text(stats)
                    .font(Typography.body)
                    .foregroundStyle(Tokens.ink.opacity(0.8))
                if !summary.misses.isEmpty {
                    Text("Words to work on: \(summary.misses.joined(separator: ", ")). They're in your mistakes list.")
                        .font(Typography.body)
                        .foregroundStyle(Tokens.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button(action: close) {
                    HStack(spacing: Tokens.Space.s) {
                        Text("Back to Practice")
                        KeyCap("Return")
                    }
                }
                .buttonStyle(.fat)
                .keyboardShortcut(.defaultAction)
                .fixedSize()
                .padding(.top, Tokens.Space.l)
            }
            .frame(maxWidth: 560, alignment: .leading)
            Spacer(minLength: Tokens.Space.l)
            FloorlessTena(mood: .proud, size: 300, inset: 56)
        }
    }

    private var stats: String {
        var parts = ["\(summary.attempts) attempts"]
        if let wpm = summary.wpm { parts.append("\(Int(wpm.rounded())) words a minute") }
        parts.append(summary.xp > 0 ? "+\(summary.xp) xp" : summary.attempts < PracticeCredit.pronunciationAttempts
            ? "\(PracticeCredit.pronunciationAttempts) attempts count for the day" : "no xp this time")
        return parts.joined(separator: " · ")
    }
}
