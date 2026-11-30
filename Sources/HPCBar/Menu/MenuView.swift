import HPCBarCore
import SwiftUI

struct MenuView: View {
    let store: StatusStore
    /// The tallest the list of clusters may grow before it scrolls.
    var maxListHeight = MenuView.listHeight(fitting: NSScreen.main)
    let openSettings: () -> Void
    /// The height the clusters need, measured so the popover is no taller than its content.
    @State private var listHeight: CGFloat = 0

    /// Room for the list on `screen`, leaving space for the footer and the popover's own margins.
    static func listHeight(fitting screen: NSScreen?) -> CGFloat {
        max(200, (screen?.visibleFrame.height ?? 800) - 110)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.menuSpacing) {
            // With many clusters the list scrolls and the footer stays in reach.
            ScrollView {
                ClusterList(store: store)
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.height
                    } action: {
                        listHeight = $0
                    }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(listHeight, maxListHeight))
            Divider()
            MenuFooter(store: store, openSettings: openSettings)
        }
        .padding(Metrics.menuPadding)
        .frame(width: Metrics.menuWidth)
    }
}
