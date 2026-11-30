import HPCBarCore
import SwiftUI

/// One cluster in the welcome window: marked when it is one of the examples HPCBar starts with,
/// and removable in one click.
struct WelcomeClusterRow: View {
    let cluster: Cluster
    let subtitle: String
    let isExample: Bool
    let remove: () -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(cluster.name)
                    if isExample {
                        Text("Example")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(.quaternary, in: Capsule())
                    }
                }
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Remove", action: remove)
                .controlSize(.small)
                .accessibilityLabel("Remove \(cluster.name)")
        }
        .padding(.vertical, 2)
    }
}
