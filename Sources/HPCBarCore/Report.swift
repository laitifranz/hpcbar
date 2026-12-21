import Foundation

extension Health {
    /// The word for this level in the command-line tool's output. Scripts read these;
    /// do not rename them.
    public var key: String {
        switch self {
        case .ok: "ok"
        case .degraded: "degraded"
        case .major: "major"
        case .down: "down"
        }
    }
}

/// What the `hpcbar` command-line tool prints: the state of the user's clusters as the app
/// last saved it. Built from files only, so making one costs no request.
///
/// The JSON form is something scripts and agents rely on. Add fields freely; rename or
/// remove one only together with a new `version`.
public struct StatusReport: Codable, Sendable, Equatable {
    public static let currentVersion = 1

    public struct Window: Codable, Sendable, Equatable {
        public var title: String
        public var start: Date
        /// Absent when the site does not publish when the maintenance ends.
        public var end: Date?
        public var url: URL?
        /// What the window affects and how, as the site words it. Absent when it says nothing more.
        public var details: String? = nil
    }

    public struct Announcement: Codable, Sendable, Equatable {
        public var title: String
        public var date: Date
    }

    public struct JobCounts: Codable, Sendable, Equatable {
        public var running: Int
        public var pending: Int
        /// Jobs are read only when the menu is opened, so this can be hours old.
        public var checkedAt: Date
    }

    public struct Entry: Codable, Sendable, Equatable {
        public var name: String
        /// The `Site.id`; absent for a cluster without a status page.
        public var site: String?
        /// `ok`, `degraded`, `major` or `down`; absent when the site reports no health.
        public var health: String?
        public var maintenanceInProgress: Bool
        public var nextMaintenance: Window?
        public var announcements: [Announcement]
        public var jobs: JobCounts?
        /// When the site's feed was last read; absent if it never was.
        public var updatedAt: Date?
        /// True when the status is too old to act on: never read, older than twice the
        /// refresh interval, or updates are paused.
        public var stale: Bool
    }

    public var version = StatusReport.currentVersion
    public var generatedAt: Date
    /// Whether the user has paused updates in the app.
    public var paused: Bool
    public var clusters: [Entry]

    /// The report for the clusters the user shows, in menu order.
    public init(clusters: [Cluster], cache: Cache, preferences: Preferences, now: Date) {
        let paused = preferences.isPaused(at: now)
        let policy = preferences.refreshPolicy
        generatedAt = now
        self.paused = paused
        self.clusters = clusters.filter(\.isEnabled).map { cluster in
            let status = cache.statuses[cluster.name]
            let jobs = cache.jobs[cluster.name]
            let outdated = status.map { policy.isOutdated($0.fetchedAt, now: now) } ?? true
            return Entry(
                name: cluster.name,
                site: cluster.site,
                health: status?.health?.key,
                maintenanceInProgress: status?.isInMaintenance(at: now) ?? false,
                nextMaintenance: status?.nextMaintenance.map {
                    Window(title: $0.title, start: $0.start, end: $0.end, url: $0.url, details: $0.details)
                },
                announcements: (status?.news ?? []).map { Announcement(title: $0.title, date: $0.date) },
                jobs: jobs.map { JobCounts(running: $0.running, pending: $0.pending, checkedAt: $0.fetchedAt) },
                updatedAt: status?.fetchedAt,
                // A cluster without a status page has no status that could be out of date.
                stale: cluster.site != nil && (paused || outdated)
            )
        }
    }

    public func entry(named name: String) -> Entry? {
        clusters.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }
}

/// The answer of `hpcbar check`: whether it is a good moment to submit work to a cluster.
public enum ClusterCheck: Sendable, Equatable {
    case ready
    /// The cluster is degraded or worse.
    case unhealthy(String)
    /// Maintenance is running, or starts within the window that was asked about.
    case maintenance(String)
    /// The status is unknown or too old to trust.
    case unknown(String)

    /// What a script tests. These numbers are a promise; do not change them.
    public var exitCode: Int32 {
        switch self {
        case .ready: 0
        case .unhealthy: 1
        case .maintenance: 2
        case .unknown: 3
        }
    }

    public var message: String {
        switch self {
        case .ready: "ready"
        case .unhealthy(let text), .maintenance(let text), .unknown(let text): text
        }
    }

    /// Stale data is reported first, because nothing else in it can be trusted; then health,
    /// which is about now; then maintenance, which may be about later.
    public init(_ entry: StatusReport.Entry, maintenanceWithin window: TimeInterval, now: Date) {
        if entry.stale {
            self = .unknown("status of \(entry.name) is out of date; is HPCBar running and not paused?")
        } else if let health = entry.health, health != Health.ok.key {
            self = .unhealthy("\(entry.name) is \(health)")
        } else if entry.maintenanceInProgress {
            self = .maintenance("\(entry.name) is in maintenance")
        } else if let next = entry.nextMaintenance, next.start > now, next.start.timeIntervalSince(now) <= window {
            let start = next.start.formatted(.iso8601)
            self = .maintenance("maintenance of \(entry.name) starts at \(start): \(next.title)")
        } else {
            self = .ready
        }
    }
}
