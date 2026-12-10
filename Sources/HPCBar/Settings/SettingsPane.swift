import SwiftUI

/// The panes of the settings window, in toolbar order. The window and the snapshots both take
/// each pane's size from here, so a snapshot shows the pane as large as the window does.
enum SettingsPane: CaseIterable {
    case general, menuBar, clusters, jobs, notifications, about

    var title: String {
        switch self {
        case .general: String(localized: "General")
        case .menuBar: String(localized: "Menu Bar")
        case .clusters: String(localized: "Clusters")
        case .jobs: String(localized: "Jobs")
        case .notifications: String(localized: "Notifications")
        case .about: String(localized: "About")
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .menuBar: "menubar.rectangle"
        case .clusters: "server.rack"
        case .jobs: "square.stack.3d.up"
        case .notifications: "bell.badge"
        case .about: "info.circle"
        }
    }

    var size: CGSize {
        let height: Double =
            switch self {
            case .general: 450
            case .menuBar: 520
            case .clusters: 400
            case .jobs: 480
            case .notifications: 520
            case .about: 500
            }
        return CGSize(width: Metrics.paneWidth, height: height)
    }

    @MainActor @ViewBuilder
    func view(store: StatusStore) -> some View {
        switch self {
        case .general: GeneralPane(store: store)
        case .menuBar: MenuBarPane(store: store)
        case .clusters: ClustersPane(store: store)
        case .jobs: JobsPane(store: store)
        case .notifications: NotificationsPane(store: store)
        case .about: AboutPane(store: store)
        }
    }
}
