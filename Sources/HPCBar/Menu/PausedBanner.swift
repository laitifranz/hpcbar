import SwiftUI

/// Shown at the top of the menu while updates are paused.
struct PausedBanner: View {
    let text: String
    let resume: () -> Void

    var body: some View {
        HStack {
            Label(text, systemImage: "pause.circle.fill")
                .font(.callout)
            Spacer()
            Button("Resume", action: resume)
                .controlSize(.small)
        }
        .padding(Metrics.cardPadding)
        .background(.orange.opacity(0.18), in: .rect(cornerRadius: Metrics.cardCornerRadius))
    }
}
