import HPCBarCore
import SwiftUI

struct NotificationsPane: View {
    @Bindable var store: StatusStore
    @State private var permission = Notifier.Permission.allowed

    private var settings: Binding<NotificationPreferences> { $store.preferences.notifications }

    var body: some View {
        Form {
            SaveErrorSection(error: store.preferencesError)

            Section {
                Toggle("Allow notifications", isOn: settings.enabled)
                    .onChange(of: store.preferences.notifications.enabled) { _, enabled in
                        if enabled { requestPermission() }
                    }
                NotificationPermissionNote(permission: permission)
            }

            Section("Notify me about") {
                ForEach(NotificationPreferences.switchableKinds) { kind in
                    Toggle(isOn: settings[notifiesAbout: kind]) {
                        Text(kind.title)
                        Text(kind.detail)
                    }
                }
                Picker(selection: settings.certificateWarningMinutes) {
                    Text("Never").tag(0)
                    Divider()
                    Text("15 minutes before").tag(15)
                    Text("30 minutes before").tag(30)
                    Text("1 hour before").tag(60)
                    Text("2 hours before").tag(120)
                } label: {
                    Text("SSH certificate expiring")
                    Text("Warn before a certificate expires")
                }
            }
            .disabled(!store.preferences.notifications.enabled)

            if !store.visibleClusters.isEmpty {
                Section("Clusters") {
                    ForEach(store.visibleClusters) { cluster in
                        Toggle(cluster.name, isOn: settings[notifiesAboutCluster: cluster.name])
                    }
                }
                .disabled(!store.preferences.notifications.enabled)
            }

            Section {
                Button("Send Test Notification", action: sendTest)
                    .disabled(permission != .allowed)
            }
        }
        .formStyle(.grouped)
        .task { permission = await store.notifier.permission() }
    }

    /// Shows the system prompt the first time, then reads back what the user chose.
    private func requestPermission() {
        Task {
            await store.notifier.requestPermission()
            permission = await store.notifier.permission()
        }
    }

    private func sendTest() {
        store.notifier.sendTest()
    }
}
