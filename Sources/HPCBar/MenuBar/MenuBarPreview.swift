import SwiftUI

/// The item as it looks in the menu bar now, on a strip that stands in for the bar.
struct MenuBarPreview: View {
    let content: MenuBarContent

    var body: some View {
        let image = content.image
        HStack(spacing: 5) {
            if let image { Image(nsImage: image) }
            if !content.text.isEmpty {
                Text(content.text)
                    .font(Font(MenuBarContent.font))
                    .foregroundStyle(content.textIsStale ? .secondary : .primary)
            }
        }
        .opacity(content.isPaused ? 0.45 : 1)
        .padding(.horizontal, 10)
        .frame(height: 24)
        .background(.quaternary, in: .rect(cornerRadius: 6))
        .accessibilityLabel(image?.accessibilityDescription ?? "HPCBar")
    }
}
