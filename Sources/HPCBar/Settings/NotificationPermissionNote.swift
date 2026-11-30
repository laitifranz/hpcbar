import AppKit
import SwiftUI

/// Explains why notifications cannot be delivered, when they cannot.
struct NotificationPermissionNote: View {
    let permission: Notifier.Permission

    var body: some View {
        switch permission {
        case .denied:
            HStack {
                Label("Notifications for HPCBar are turned off in System Settings.", systemImage: "bell.slash")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Open System Settings", action: openSystemSettings)
            }
        case .unavailable:
            Text("Notifications are available when HPCBar runs as an app bundle.")
                .font(.callout)
                .foregroundStyle(.secondary)
        case .allowed, .notAsked:
            EmptyView()
        }
    }

    private func openSystemSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}
