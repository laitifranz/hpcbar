import HPCBarCore
import SwiftUI

/// One of the user's clusters in the Clusters pane, with the switch that shows or hides it.
struct ClusterRow: View {
    let cluster: Cluster
    let subtitle: String
    @Binding var isShown: Bool

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(cluster.name)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .opacity(cluster.isEnabled ? 1 : 0.5)
            Spacer()
            Toggle("Show \(cluster.name) in menu", isOn: $isShown)
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
                .help(
                    cluster.isEnabled
                        ? Text("Shown in the menu") : Text("Hidden: not shown, checked or notified about"))
        }
        .padding(.vertical, 2)
    }
}
