import SwiftUI

/// The hub's snapshots (merged into SnapshotRegistry).
enum PracticeSnapshots {
    static func screens(_ env: AppEnvironment) -> [String: SnapshotEntry] {
        [
            "practice": SnapshotEntry(view: AnyView(PracticeHub()), size: CGSize(width: 980, height: 1080)),
            "main-practice": SnapshotEntry(view: AnyView(HStack(spacing: 0) {
                SidebarView(selection: .constant(.practice), summary: .sample); PracticeHub()
            }), size: CGSize(width: 1220, height: 1080)),
        ]
    }
}
