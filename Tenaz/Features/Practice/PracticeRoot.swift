import SwiftUI
import TenazCore

/// The Practice route: the hub, or the Conversation / Pronunciation screen it opened. Prewarms
/// Tena's voice on entry so the first reply is not a cold start. Builders replace only
/// `ConversationRoot` / `PronunciationRoot`.
struct PracticeRoot: View {
    @Environment(AppEnvironment.self) private var env
    @State private var destination: PracticeDestination = .hub

    var body: some View {
        Group {
            switch destination {
            case .hub:
                PracticeHub(open: { destination = $0 })
            case let .conversation(scenario):
                ConversationRoot(scenario: scenario, close: close)
            case let .pronunciation(drill):
                PronunciationRoot(drill: drill, close: close)
            }
        }
        .onAppear { env.voice.prepare() }
        .onDisappear { env.voice.stop() }
    }

    private func close() {
        env.voice.stop()
        destination = .hub
    }
}
