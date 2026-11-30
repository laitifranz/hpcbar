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
    /// The status is too old to be read as the state of the cluster now.
    let isOutdated: Bool
    let jobs: JobSnapshot?
    let jobNote: String?
    let isLoadingJobs: Bool
    let listedJobs: Int
    let showServices: Bool
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                HealthDot(health: status?.health, isOutdated: isOutdated)
                Text(cluster.name).font(.headline)
                Spacer()
                if let status, let health = status.health {
                    Text(Phrases.health(health, fetchedAt: status.fetchedAt, outdated: isOutdated, now: now))
                        .font(.callout)
                        .foregroundStyle(.secondary)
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
                ClusterStatusDetails(
                    status: status, showServices: showServices, isOutdated: isOutdated, emptyText: emptyText, now: now
                )
            } else if feedError == nil, emptyText != nil {
                Text("Waiting for first update…").font(.callout).foregroundStyle(.secondary)
            }

            if let feedError {
                Label("Feed unavailable: \(feedError)", systemImage: "wifi.exclamationmark")
                    .font(.caption)
                    // Once the status shown is old, the failure is why, and must not be missed.
                    .foregroundStyle(isOutdated ? Color.orange : Color.secondary)
            }
            if cluster.sshHost != nil {
                ClusterJobs(jobs: jobs, note: jobNote, isLoading: isLoadingJobs, listed: listedJobs, now: now)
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
