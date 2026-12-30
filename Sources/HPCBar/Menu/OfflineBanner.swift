import SwiftUI

/// Shown at the top of the menu while this Mac has no network, when nothing is checked.
struct OfflineBanner: View {
    var body: some View {
        Label("This Mac is offline", systemImage: "wifi.slash")
            .font(.callout)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Metrics.cardPadding)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: Metrics.cardCornerRadius))
    }
}
