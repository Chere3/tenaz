import SwiftUI

/// Temporary body of a mode screen until its builder lands: back link, title, one line.
struct PracticePlaceholder: View {
    let title: String
    let line: String
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.m) {
            Button("Practice", systemImage: "chevron.left", action: close)
                .buttonStyle(.ink)
                .keyboardShortcut(.cancelAction)
            Text(title)
                .font(Typography.displayL)
                .foregroundStyle(Tokens.ink)
            Text(line)
                .font(Typography.body)
                .foregroundStyle(Tokens.brand)
            Spacer()
        }
        .padding(56)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .paperBackground()
    }
}
