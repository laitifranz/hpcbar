import HPCBarCore
import SwiftUI

/// The rows of a card about the user's jobs on the cluster.
struct ClusterJobs: View {
    let jobs: JobSnapshot?
    /// Why the jobs shown are missing or not current.
    let note: String?
    /// How many jobs are listed before the rest is summarised.
    let listed: Int
    let now: Date

    var body: some View {
        if let jobs {
            Label(Phrases.jobsSummary(jobs, now: now), systemImage: "square.stack.3d.up")
                .font(.callout)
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
                Text("and \(jobs.jobs.count - listed) more")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.leading, Metrics.jobIndent)
            }
        }
        if let note {
            Label(note, systemImage: "bolt.horizontal.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else if jobs == nil {
            Label("Jobs not loaded yet", systemImage: "square.stack.3d.up")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}
