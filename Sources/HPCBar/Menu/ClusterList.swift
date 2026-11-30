import HPCBarCore
import SwiftUI

/// The scrolling part of the menu: what is wrong with HPCBar itself, then one card per cluster.
struct ClusterList: View {
    let store: StatusStore

    private var emptyText: String {
        store.clusters.isEmpty
            ? "No clusters yet. Add one in Settings." : "All clusters are hidden. Show one in Settings."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.menuSpacing) {
            if store.isPaused {
                PausedBanner(text: Phrases.paused(until: store.preferences.pausedUntil), resume: resume)
            }
            if let error = store.configError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .font(.callout)
            }
            if let error = store.preferencesError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .font(.callout)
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
                    jobs: store.jobs[cluster.name],
                    jobNote: store.jobNotes[cluster.name],
                    listedJobs: store.preferences.jobs.listedJobs,
                    showServices: store.preferences.showServices,
                    now: store.now
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func resume() {
        Task { await store.resume() }
    }
}
