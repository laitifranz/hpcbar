import HPCBarCore
import SwiftUI

/// Everything the menu shows about one cluster.
struct ClusterCard: View {
    let cluster: Cluster
    let status: ClusterStatus?
    let certificate: CertificateValidity?
    /// What to say when the feed has nothing for this cluster. Nil for a cluster without a feed.
    let emptyText: String?
    let feedError: String?
    let jobs: JobSnapshot?
    let jobNote: String?
    let listedJobs: Int
    let showServices: Bool
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                HealthDot(health: status?.health)
                Text(cluster.name).font(.headline)
                Spacer()
                if let health = status?.health {
                    Text(health.label).font(.callout).foregroundStyle(.secondary)
                }
                if let page = cluster.statusPage {
                    Link(destination: page) {
                        Label("Open status page", systemImage: "arrow.up.right.square")
                            .labelStyle(.iconOnly)
                    }
                    .help("Open status page")
                }
            }

            if let status {
                ClusterStatusDetails(status: status, showServices: showServices, emptyText: emptyText, now: now)
            } else if feedError == nil, emptyText != nil {
                Text("Waiting for first update…").font(.callout).foregroundStyle(.secondary)
            }

            if let feedError {
                Label("Feed unavailable: \(feedError)", systemImage: "wifi.exclamationmark")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if cluster.sshHost != nil {
                ClusterJobs(jobs: jobs, note: jobNote, listed: listedJobs, now: now)
            }
            if cluster.certificate != nil {
                CertificateRow(certificate: certificate, now: now)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Metrics.cardPadding)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: Metrics.cardCornerRadius))
    }
}
