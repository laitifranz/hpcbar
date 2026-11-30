import AppKit
import HPCBarCore
import SwiftUI

struct ClustersPane: View {
    let store: StatusStore
    @State private var selection: String?
    @State private var editing: ClusterEditorTarget?
    @State private var isBrowsing = false
    /// Set when the browser was left for the editor, which opens once the browser has closed.
    @State private var wantsCustomCluster = false

    var body: some View {
        VStack(spacing: 0) {
            List(selection: $selection) {
                ForEach(store.clusters) { cluster in
                    ClusterRow(
                        cluster: cluster,
                        subtitle: Phrases.subtitle(of: cluster, site: store.site(for: cluster)),
                        isShown: isShown(cluster)
                    )
                    .tag(cluster.name)
                }
                .onMove(perform: move)
            }
            .contextMenu(forSelectionType: String.self) { names in
                if let name = names.first, let cluster = store.clusters.first(where: { $0.name == name }) {
                    Button("Edit…") { edit(name) }
                    Button(cluster.isEnabled ? "Hide" : "Show") { setShown(!cluster.isEnabled, name) }
                    Divider()
                    Button("Remove", role: .destructive) { remove(name) }
                }
            } primaryAction: { names in
                if let name = names.first { edit(name) }
            }
            .overlay {
                if store.clusters.isEmpty {
                    ContentUnavailableView(
                        "No Clusters", systemImage: "server.rack",
                        description: Text("Choose the clusters you use with the + button.")
                    )
                }
            }

            Divider()

            HStack(spacing: 12) {
                Button("Add Cluster", systemImage: "plus", action: browse)
                Button("Remove Cluster", systemImage: "minus", action: removeSelection)
                    .disabled(selection == nil)
                Button("Edit…", action: editSelection)
                    .labelStyle(.titleOnly)
                    .disabled(selection == nil)

                Spacer()

                Menu("More", systemImage: "ellipsis.circle") {
                    Button("Show clusters.json in Finder", action: showConfigInFinder)
                    Button("Reload from Disk", action: reload)
                }
                .menuIndicator(.hidden)
                .fixedSize()
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .padding(Metrics.cardPadding)

            if let error = store.configError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding([.horizontal, .bottom], Metrics.cardPadding)
            }
        }
        .sheet(item: $editing) { target in
            ClusterEditor(store: store, original: target.original)
        }
        .sheet(isPresented: $isBrowsing, onDismiss: browserClosed) {
            ClusterBrowser(store: store, addCustom: wantCustomCluster)
        }
    }

    /// A custom binding because showing or hiding a cluster saves and may refresh, asynchronously.
    private func isShown(_ cluster: Cluster) -> Binding<Bool> {
        Binding {
            cluster.isEnabled
        } set: { enabled in
            setShown(enabled, cluster.name)
        }
    }

    private func setShown(_ shown: Bool, _ name: String) {
        Task { await store.setCluster(named: name, enabled: shown) }
    }

    private func move(from offsets: IndexSet, to destination: Int) {
        Task { await store.moveClusters(from: offsets, to: destination) }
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

    private func editSelection() {
        if let selection { edit(selection) }
    }

    private func edit(_ name: String) {
        guard let cluster = store.clusters.first(where: { $0.name == name }) else { return }
        editing = ClusterEditorTarget(original: cluster)
    }

    private func removeSelection() {
        if let selection { remove(selection) }
    }

    private func remove(_ name: String) {
        if selection == name { selection = nil }
        Task { await store.removeCluster(named: name) }
    }

    private func showConfigInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([store.storage.configURL])
    }

    private func reload() {
        Task { await store.reloadConfig() }
    }
}
