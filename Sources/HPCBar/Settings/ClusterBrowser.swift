import HPCBarCore
import SwiftUI

/// Every cluster in the catalog, to switch on or off. Opened by the + button, so the
/// Clusters pane itself only lists what the user chose.
struct ClusterBrowser: View {
    let store: StatusStore
    /// Called when the user wants a cluster that is not listed.
    let addCustom: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    var body: some View {
        let results = store.catalog.search(search)
        VStack(spacing: 0) {
            TextField("Search", text: $search, prompt: Text("Search clusters, sites or countries"))
                .textFieldStyle(.roundedBorder)
                .padding(Metrics.barPadding)

            Divider()

            List {
                ForEach(results) { result in
                    Section {
                        ForEach(result.rows) { row in
                            Toggle(row.known.name, isOn: isShown(row.known, at: row.site))
                        }
                    } header: {
                        Text(verbatim: "\(result.group.name) · \(result.group.countryName)")
                    } footer: {
                        Text(result.summary)
                    }
                }
            }
            .overlay {
                if results.isEmpty {
                    ContentUnavailableView(
                        "No Match", systemImage: "magnifyingglass",
                        description: Text("A cluster that is not listed can still be added as a custom cluster.")
                    )
                }
            }

            Divider()

            HStack {
                Button("Custom Cluster…", action: addCustomCluster)
                    .help("Add a cluster that is not listed, or one with only jobs and no status page")
                Spacer()
                Button("Done", action: close)
                    .keyboardShortcut(.defaultAction)
            }
            .padding(Metrics.barPadding)
        }
        .frame(width: Metrics.sheetWidth, height: 560)
    }

    /// A custom binding because switching a cluster on or off saves and may refresh, asynchronously.
    private func isShown(_ known: KnownCluster, at site: Site) -> Binding<Bool> {
        Binding {
            store.isShown(known)
        } set: { shown in
            Task { await store.setKnownCluster(known, at: site, shown: shown) }
        }
    }

    private func addCustomCluster() {
        addCustom()
        dismiss()
    }

    private func close() {
        dismiss()
    }
}
