import SwiftUI

/// Pronunciation's snapshots (merged into SnapshotRegistry; add entries here, not there).
enum PronunciationSnapshots {
    static func screens(_ env: AppEnvironment) -> [String: SnapshotEntry] {
        [
            "pronunciation-placeholder": SnapshotEntry(view: AnyView(PronunciationRoot(drill: .minimalPairs, close: {})),
                                                       size: CGSize(width: 980, height: 760)),
        ]
    }
}
