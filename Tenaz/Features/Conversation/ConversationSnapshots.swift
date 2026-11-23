import SwiftUI

/// Conversation's snapshots (merged into SnapshotRegistry; add entries here, not there).
enum ConversationSnapshots {
    static func screens(_ env: AppEnvironment) -> [String: SnapshotEntry] {
        [
            "conversation-placeholder": SnapshotEntry(view: AnyView(ConversationRoot(scenario: .meeting, close: {})),
                                                      size: CGSize(width: 980, height: 760)),
        ]
    }
}
