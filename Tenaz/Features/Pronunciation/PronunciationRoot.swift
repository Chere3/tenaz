import SwiftUI
import TenazCore

/// Pronunciation mode's root (owned by the Pronunciation builder; replace the body freely).
/// Services: `env.voice` (model lines), `env.makeTranscriber()` (one per screen, `ListenOptions.drillWord`
/// / `.drillLine`), `PracticeStore(database:).finish(_:engine:)` once per session. `close()` returns to the hub.
struct PronunciationRoot: View {
    let drill: PronunciationDrill
    let close: () -> Void

    var body: some View {
        PracticePlaceholder(title: drill.title, line: drill.blurb, close: close)
    }
}
