import SwiftUI

struct PracticeEntryRow: View {
    let entry: PracticeEntry
    @State private var hovering = false

    var body: some View {
        Button(action: entry.action) {
            HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.m) {
                Text(entry.title)
                    .font(Typography.title)
                    .foregroundStyle(Tokens.ink)
                    .frame(width: 240, alignment: .leading)
                Text(entry.blurb)
                    .font(Typography.label)
                    .foregroundStyle(Tokens.brand)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Tokens.ink.opacity(hovering ? 1 : 0.4))
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 14)
            .padding(.horizontal, 8)
            .background(Tokens.ink.opacity(hovering ? 0.05 : 0))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel("\(entry.title). \(entry.blurb)")
    }
}
