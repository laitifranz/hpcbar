import HPCBarCore
import SwiftUI

/// The scrolling part of the menu: what is wrong with HPCBar itself, then one card per cluster.
struct ClusterList: View {
    let store: StatusStore

    private var emptyText: String {
        store.clusters.isEmpty
            ? String(localized: "No clusters yet. Add one in Settings.")
            : String(localized: "All clusters are hidden. Show one in Settings.")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.menuSpacing) {
            if store.isPaused {
                PausedBanner(text: Phrases.paused(until: store.preferences.pausedUntil), resume: store.resumeNow)
            } else if store.isOffline {
                OfflineBanner()
            }
            if let error = store.configError {
                ErrorLabel(error).font(.callout)
            }
            if let error = store.preferencesError {
                ErrorLabel(error).font(.callout)
            }
            if store.visibleClusters.isEmpty {
                Text(emptyText)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            ForEach(store.visibleClusters) { cluster in
                ClusterCard(
                    cluster: cluster,
                    status: store.statuses[cluster.name],
                    certificate: store.certificates[cluster.name],
                    emptyText: store.site(for: cluster)?.format.emptyText,
                    feedError: store.feedError(for: cluster),
                    isOutdated: store.statusIsOutdated(for: cluster),
                    jobs: store.jobs[cluster.name],
                    jobNote: store.jobNotes[cluster.name],
                    isLoadingJobs: store.clustersLoadingJobs.contains(cluster.name),
                    listedJobs: store.preferences.jobs.listedJobs,
                    showServices: store.preferences.showServices,
                    now: store.now
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
