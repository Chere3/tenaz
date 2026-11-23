import SwiftUI
import TenazCore

/// Conversation mode's root (owned by the Conversation builder; replace the body freely).
/// Services: `env.voice` (Tena speaks), `env.makeTranscriber()` (one per screen), `env.claude`,
/// `PracticeStore(database:).finish(_:engine:)` once per session. `close()` returns to the hub.
struct ConversationRoot: View {
    let scenario: ConversationScenario
    let close: () -> Void

    var body: some View {
        PracticePlaceholder(title: scenario.title, line: scenario.blurb, close: close)
    }
}
