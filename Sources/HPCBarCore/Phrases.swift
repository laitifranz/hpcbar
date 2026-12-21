import Foundation

/// The sentences the menu and the settings build from the model. Pure: `now` is an argument.
public enum Phrases {
    /// "in 9 days", "8 minutes ago".
    public static func relative(_ date: Date, to now: Date) -> String {
        if abs(date.timeIntervalSince(now)) < 60 { return String(localized: "just now") }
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
        guard let until, until != .distantFuture else { return String(localized: "Updates paused") }
        return String(localized: "Updates paused until \(until.formatted(date: .omitted, time: .shortened))")
    }

    /// Shown when refresh was pressed too soon after the last one to contact anything.
    public static func refreshTooSoon(next: Date, now: Date) -> String {
        let seconds = max(1, Int(next.timeIntervalSince(now).rounded(.up)))
        // Whole minutes above one, so it never reads "1 minute, 12 seconds".
        let rounded = seconds > 60 ? Int((Double(seconds) / 60).rounded(.up)) * 60 : seconds
        return String(localized: "Just checked. Refresh again in \(duration(seconds: rounded)).")
    }

    /// The line at the bottom of the menu and its tooltip: when the status feeds were last
    /// read, when the jobs were last checked, and how many clusters that reading left behind.
    /// The jobs get their own time because they are checked each time the menu opens and the
    /// feeds only once per interval: one time for both read as if opening the menu changed
    /// nothing. A count of clusters behind takes the place of the jobs time, which then moves to
    /// the tooltip, so the line stays short enough for one line in every language. A number and
    /// no names, so the line is as long with ten clusters behind as with one; each card says
    /// what is wrong with its own.
    /// - Parameters:
    ///   - newest: when the most recent status shown was read. Nil when there is none yet.
    ///   - jobs: when the jobs were last checked. Nil when they never were, or no cluster has
    ///     an SSH host.
    ///   - notCurrent: how many clusters show a status older than that, or none at all.
    ///   - total: how many clusters have a status feed.
    public static func updated(
        newest: Date?, jobs: Date?, notCurrent: Int, of total: Int, now: Date
    ) -> (line: String, tooltip: String?) {
        let jobsChecked = jobs.map { String(localized: "Jobs checked \(relative($0, to: now))") }
        guard let newest else { return (String(localized: "Status not checked yet"), jobsChecked) }
        let status = relative(newest, to: now)
        // With every cluster behind, the time alone already says so.
        guard notCurrent > 0, notCurrent < total else {
            guard let jobs else { return (String(localized: "Status \(status)"), nil) }
            return (String(localized: "Status \(status) · Jobs \(relative(jobs, to: now))"), nil)
        }
        let line =
            notCurrent == 1
            ? String(localized: "Status \(status) · 1 not current")
            : String(localized: "Status \(status) · \(notCurrent) not current")
        return (line, jobsChecked)
    }

    /// A cluster's health in words. An outdated one says how old it is, so that it is not
    /// read as the state of the cluster now.
    public static func health(_ health: Health, fetchedAt: Date, outdated: Bool, now: Date) -> String {
        outdated ? "\(health.label) · \(relative(fetchedAt, to: now))" : health.label
    }

    /// What a refresh is waiting for: a line for the feeds, then one for the login nodes.
    /// The footer shows the first in place of the update time and all of them on hover, so it
    /// keeps one line and the menu does not change size. Each name leaves as its request
    /// answers, so what stays is the slow one. Empty when nothing is pending.
    public static func activity(_ activity: RefreshActivity) -> [String] {
        var lines: [String] = []
        if !activity.feeds.isEmpty {
            lines.append(
                activity.feeds.count <= listedWaits
                    ? String(localized: "Reading the status of \(names(activity.feeds))…")
                    : String(localized: "Reading the status of \(activity.feeds.count) sites…"))
        }
        if !activity.jobs.isEmpty {
            lines.append(
                activity.jobs.count <= listedWaits
                    ? String(localized: "Asking \(names(activity.jobs)) for jobs…")
                    : String(localized: "Asking \(activity.jobs.count) clusters for jobs…"))
        }
        return lines
    }

    /// Up to this many requests are named; more are counted, so the line stays short.
    private static let listedWaits = 3

    /// "CINECA", "CINECA and NERSC", "CINECA, NERSC and LUMI" in the user's language.
    private static func names(_ waiting: [RefreshActivity.Waiting]) -> String {
        waiting.map(\.name).formatted(.list(type: .and))
    }

    /// In place of the jobs of a cluster that has none read yet.
    public static func jobsPlaceholder(loading: Bool) -> String {
        loading ? String(localized: "Checking jobs…") : String(localized: "Jobs not loaded yet")
    }

    /// The line under a cluster's name in the settings: where its status comes from.
    public static func subtitle(of cluster: Cluster, site: Site?) -> String {
        if let site {
            return ([site.name] + (cluster.match.isEmpty ? [] : [cluster.match.joined(separator: ", ")]))
                .joined(separator: " · ")
        }
        if let unknown = cluster.site { return String(localized: "Unknown site “\(unknown)”") }
        return "\(String(localized: "Jobs only")) · \(cluster.sshHost ?? String(localized: "no SSH host"))"
    }

    public static func jobsSummary(_ jobs: JobSnapshot, now: Date) -> String {
        let counts =
            jobs.jobs.isEmpty
            ? String(localized: "No jobs") : String(localized: "\(jobs.running) running, \(jobs.pending) pending")
        return "\(counts) · \(relative(jobs.fetchedAt, to: now))"
    }

    /// What one job is waiting for or how long it has left.
    public static func detail(of job: Job, now: Date) -> String {
        if job.isRunning {
            guard let end = job.end else { return String(localized: "Running") }
            return end > now ? String(localized: "ends \(relative(end, to: now))") : String(localized: "ending")
        }
        if job.isPending {
            if let start = job.start, start > now { return String(localized: "starts \(relative(start, to: now))") }
            return job.reason.map { String(localized: "Pending (\($0))") } ?? String(localized: "Pending")
        }
        return job.state.capitalized
    }

    public static func maintenance(_ maintenance: Maintenance, now: Date) -> String {
        if maintenance.start <= now {
            guard let end = maintenance.end else { return String(localized: "Maintenance in progress") }
            // The day is left out only when the window ends today.
            let until =
                Calendar.current.isDate(end, inSameDayAs: now)
                ? end.formatted(date: .omitted, time: .shortened) : dayAndTime(end)
            return String(localized: "Maintenance in progress until \(until)")
        }
        let day = dayAndTime(maintenance.start)
        return "\(String(localized: "Maintenance \(day)")) · \(relative(maintenance.start, to: now))"
    }

    private static func dayAndTime(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
    }

    /// The hover text of a maintenance window: its title, then what the feed says it affects.
    public static func maintenanceHelp(_ maintenance: Maintenance) -> String {
        [maintenance.title, maintenance.details].compactMap(\.self).joined(separator: "\n\n")
    }
}
