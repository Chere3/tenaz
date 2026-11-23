import SwiftUI
import TenazCore

/// The Practice hub, a paper rest screen: a title, then each mode as a heading over its four entries
/// (title + one line), separated by hairline rules. No tiles, no cards (full-bleed.md).
struct PracticeHub: View {
    var open: (PracticeDestination) -> Void = { _ in }

    var body: some View {
        // Snapshots cannot draw a ScrollView, so it only wraps the content when the window is too short.
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .paperBackground()
    }

    private var content: some View {
            VStack(alignment: .leading, spacing: Tokens.Space.l) {
                VStack(alignment: .leading, spacing: Tokens.Space.xs) {
                    Text("Practice")
                        .font(Typography.displayL)
                        .foregroundStyle(Tokens.ink)
                    Text("Speak out loud with Tena. You can always type instead.")
                        .font(Typography.body)
                        .foregroundStyle(Tokens.brand)
                }
                PracticeModeSection(title: PracticeMode.conversation.title, symbol: "bubble.left.and.bubble.right",
                                    entries: ConversationScenario.allCases.map { s in
                                        PracticeEntry(id: s.rawValue, title: s.title, blurb: s.blurb) { open(.conversation(s)) }
                                    })
                PracticeModeSection(title: PracticeMode.pronunciation.title, symbol: "waveform",
                                    entries: PronunciationDrill.allCases.map { d in
                                        PracticeEntry(id: d.rawValue, title: d.title, blurb: d.blurb) { open(.pronunciation(d)) }
                                    })
                Text("Transcripts stay on this Mac. Only text is sent to Claude for feedback.")
                    .font(Typography.caption)
                    .foregroundStyle(Tokens.brand)
            }
            .frame(maxWidth: 760, alignment: .leading)
            .padding(.horizontal, Tokens.Space.xl)
            .padding(.vertical, 56)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
