import SwiftUI
import TenazCore

/// A paper rest screen: back link, the scenario as title, its situations as rows on hairline rules,
/// and one line on how Tena will hear you (mic or typing).
struct ConversationPicker: View {
    let scenario: ConversationScenario
    let situations: [ConversationSituation]
    let start: (ConversationSituation) -> Void
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.l) {
            Button("Practice", systemImage: "chevron.left", action: close)
                .buttonStyle(.ink)
                .keyboardShortcut(.cancelAction)
            VStack(alignment: .leading, spacing: Tokens.Space.xs) {
                Text(scenario.title)
                    .font(Typography.displayL)
                    .foregroundStyle(Tokens.ink)
                Text(scenario.blurb)
                    .font(Typography.body)
                    .foregroundStyle(Tokens.brand)
            }
            VStack(spacing: 0) {
                ForEach(situations) { s in
                    Rectangle().fill(Tokens.ink.opacity(0.12)).frame(height: 1)
                    PracticeEntryRow(entry: PracticeEntry(id: s.id, title: s.title, blurb: s.blurb) { start(s) })
                }
                Rectangle().fill(Tokens.ink.opacity(0.12)).frame(height: 1)
            }
            ConversationMicLine()
            Spacer(minLength: 0)
        }
        .frame(maxWidth: 760, alignment: .leading)
        .padding(.horizontal, Tokens.Space.xl)
        .padding(.vertical, 56)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .paperBackground()
    }
}

/// "Tena talks out loud and listens" or, without the mic, the typed path plus a button to allow it.
private struct ConversationMicLine: View {
    @Environment(AppEnvironment.self) private var env
    @State private var transcriber: (any LiveTranscribing)?

    var body: some View {
        let status = transcriber?.status ?? .notAsked
        HStack(spacing: Tokens.Space.s) {
            Image(systemName: status == .ready ? "mic" : "keyboard")
                .foregroundStyle(Tokens.ink)
                .accessibilityHidden(true)
            Text(Self.line(status))
                .font(Typography.label)
                .foregroundStyle(Tokens.brand)
            if status == .notAsked {
                Button("Allow the microphone") { Task { await transcriber?.requestAccess() } }
                    .buttonStyle(.ink)
            }
        }
        .onAppear { if transcriber == nil { transcriber = env.makeTranscriber() } }
    }

    static func line(_ status: SpeechRecorder.Status) -> String {
        switch status {
        case .ready, .recording: "Tena speaks out loud and listens. Silence ends your turn; you can always type."
        case .notAsked, .asking: "Without the microphone you type your turns. Tena still speaks."
        case .denied: "The microphone is off for Tenaz (System Settings › Privacy). You can type your turns."
        case let .unavailable(why): "\(why) You can type your turns."
        }
    }
}
