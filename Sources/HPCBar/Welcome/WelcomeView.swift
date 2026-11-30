import HPCBarCore
import SwiftUI

/// The content of the welcome window: where HPCBar is, the clusters it starts with, and the
/// two switches a new user should know about. Everything here is also in Settings.
struct WelcomeView: View {
    @Bindable var store: StatusStore
    /// Called by the Done button.
    let done: () -> Void
    @State private var permission = Notifier.Permission.notAsked
    @State private var isBrowsing = false
    @State private var editing: ClusterEditorTarget?
    /// Set when the browser was left for the editor, which opens once the browser has closed.
    @State private var wantsCustomCluster = false

    var body: some View {
        let hasOwnClusters = Welcome.hasOwnClusters(store.clusters)
        VStack(spacing: 0) {
            header
                .padding(.top, 4)
                .padding(.horizontal, 32)

            Form {
                Section {
                    ForEach(store.clusters) { cluster in
                        WelcomeClusterRow(
                            cluster: cluster,
                            subtitle: Phrases.subtitle(of: cluster, site: store.site(for: cluster)),
                            isExample: Welcome.isExample(cluster)
                        ) {
                            remove(cluster.name)
                        }
                    }
                    HStack {
                        Spacer()
                        // The obvious next step until the list holds a cluster of the user's own.
                        Button("Add Clusters…", action: browse)
                            .keyboardShortcut(hasOwnClusters ? nil : .defaultAction)
                    }
                } header: {
                    Text("Your clusters")
                } footer: {
                    Text(Welcome.note(for: store.clusters))
                        .sectionFooter()
                }

                Section {
                    LaunchAtLoginToggle()
                    Toggle(isOn: $store.preferences.notifications.enabled) {
                        Text("Notifications")
                        Text(
                            "When a cluster has a problem, recovers or plans maintenance. macOS asks for permission when you switch this on."
                        )
                    }
                    .onChange(of: store.preferences.notifications.enabled) { _, enabled in
                        if enabled { requestPermission() }
                    }
                    NotificationPermissionNote(permission: permission)
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack {
                Text("You can change all of this later in Settings, from ⋯ in the menu.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Done", action: done)
                    .keyboardShortcut(hasOwnClusters ? .defaultAction : nil)
            }
            .padding(Metrics.barPadding)
        }
        .frame(width: Metrics.paneWidth, height: 630)
        .sheet(isPresented: $isBrowsing, onDismiss: browserClosed) {
            ClusterBrowser(store: store, addCustom: wantCustomCluster)
        }
        .sheet(item: $editing) { target in
            ClusterEditor(store: store, original: target.original)
        }
        .task { permission = await store.notifier.permission() }
    }

    private var header: some View {
        VStack(spacing: 8) {
            AppIcon(size: 64)
                .accessibilityHidden(true)
            Text("Welcome to HPCBar")
                .font(.title2.bold())
            menuBarNote
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Shows the icon exactly as it looks in the menu bar now.
    private var menuBarNote: Text {
        let note = Text("HPCBar lives in the menu bar and has no Dock icon. Click ")
        let end = Text(" at the top of your screen to see your clusters.")
        guard let image = MenuBarContent(store: store).image else { return note + Text("its icon") + end }
        return note + Text(Image(nsImage: image).renderingMode(.template)) + end
    }

    private func remove(_ name: String) {
        Task { await store.removeCluster(named: name) }
    }

    private func browse() {
        isBrowsing = true
    }

    private func wantCustomCluster() {
        wantsCustomCluster = true
    }

    private func browserClosed() {
        guard wantsCustomCluster else { return }
        wantsCustomCluster = false
        editing = ClusterEditorTarget()
    }

    /// Shows the system prompt the first time, then reads back what the user chose.
    private func requestPermission() {
        Task {
            await store.notifier.requestPermission()
            permission = await store.notifier.permission()
        }
    }
}
