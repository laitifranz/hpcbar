import Foundation

/// The sentences the menu and the settings build from the model. Pure: `now` is an argument.
public enum Phrases {
    /// "in 9 days", "8 minutes ago".
    public static func relative(_ date: Date, to now: Date) -> String {
        if abs(date.timeIntervalSince(now)) < 60 { return "just now" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: now)
    }

    /// "30 seconds", "2 minutes", "1 hour".
    public static func duration(seconds: Int) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
    }

    /// The banner shown while updates are paused. `.distantFuture` means "until resumed".
    public static func paused(until: Date?) -> String {
        guard let until, until != .distantFuture else { return "Updates paused" }
        return "Updates paused until \(until.formatted(date: .omitted, time: .shortened))"
    }

    /// The line under a cluster's name in the settings: where its status comes from.
    public static func subtitle(of cluster: Cluster, site: Site?) -> String {
        if let site {
            return ([site.name] + (cluster.match.isEmpty ? [] : [cluster.match.joined(separator: ", ")]))
                .joined(separator: " · ")
        }
        if let unknown = cluster.site { return "Unknown site “\(unknown)”" }
        return "Jobs only · \(cluster.sshHost ?? "no SSH host")"
    }

    public static func jobsSummary(_ jobs: JobSnapshot, now: Date) -> String {
        let counts = jobs.jobs.isEmpty ? "No jobs" : "\(jobs.running) running, \(jobs.pending) pending"
        return "\(counts) · \(relative(jobs.fetchedAt, to: now))"
    }

    /// What one job is waiting for or how long it has left.
    public static func detail(of job: Job, now: Date) -> String {
        if job.isRunning {
            guard let end = job.end else { return "Running" }
            return end > now ? "ends \(relative(end, to: now))" : "ending"
        }
        if job.isPending {
            if let start = job.start, start > now { return "starts \(relative(start, to: now))" }
            return job.reason.map { "Pending (\($0))" } ?? "Pending"
        }
        return job.state.capitalized
    }

    public static func maintenance(_ maintenance: Maintenance, now: Date) -> String {
        if maintenance.start <= now {
            guard let end = maintenance.end else { return "Maintenance in progress" }
            return "Maintenance in progress until \(end.formatted(date: .omitted, time: .shortened))"
        }
        let day = maintenance.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
        return "Maintenance \(day) · \(relative(maintenance.start, to: now))"
    }
}
