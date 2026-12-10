import HPCBarCore
import SwiftUI

/// The rows of a card about the user's jobs on the cluster.
struct ClusterJobs: View {
    let jobs: JobSnapshot?
    /// Why the jobs shown are missing or not current.
    let note: String?
    /// The login node is being asked right now.
    let isLoading: Bool
    /// How many jobs are listed before the rest is summarised.
    let listed: Int
    let now: Date

    var body: some View {
        if let jobs {
            HStack(spacing: 6) {
                Label(Phrases.jobsSummary(jobs, now: now), systemImage: "square.stack.3d.up")
                    .font(.callout)
                if isLoading {
                    ProgressView()
                        .controlSize(.mini)
                        .accessibilityLabel("Checking jobs")
                }
            }
            ForEach(jobs.jobs.prefix(listed)) { job in
                HStack(spacing: 8) {
                    Text(job.name).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(Phrases.detail(of: job, now: now)).foregroundStyle(.secondary).lineLimit(1)
                }
                .font(.caption)
                .padding(.leading, Metrics.jobIndent)
                .help("\(job.id) · \(job.partition) · \(job.state.capitalized)")
            }
            if jobs.jobs.count > listed {
                Text(jobs.jobs.count - listed == 1 ? "and 1 more" : "and \(jobs.jobs.count - listed) more")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.leading, Metrics.jobIndent)
            }
        }
        if let note, !(isLoading && jobs == nil) {
            Label(note, systemImage: "bolt.horizontal.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else if jobs == nil {
            Label(Phrases.jobsPlaceholder(loading: isLoading), systemImage: "square.stack.3d.up")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}
