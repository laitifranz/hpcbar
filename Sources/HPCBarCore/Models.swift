import Foundation

/// Severity of a service, ordered from best to worst.
public enum Health: Int, Codable, Sendable, Comparable, CaseIterable {
    case ok, degraded, major, down

    public static func < (lhs: Health, rhs: Health) -> Bool { lhs.rawValue < rhs.rawValue }

    public var label: String {
        switch self {
        case .ok: "Operational"
        case .degraded: "Degraded"
        case .major: "Major incident"
        case .down: "Unavailable"
        }
    }
}

public struct ServiceStatus: Codable, Sendable, Equatable, Identifiable {
    public var name: String
    public var health: Health
    public var id: String { name }

    public init(name: String, health: Health) {
        self.name = name
        self.health = health
    }
}

public struct Maintenance: Codable, Sendable, Equatable, Identifiable {
    public var title: String
    public var start: Date
    public var end: Date?
    public var url: URL?
    public var id: String { "\(title)|\(Int(start.timeIntervalSince1970))" }

    public init(title: String, start: Date, end: Date? = nil, url: URL? = nil) {
        self.title = title
        self.start = start
        self.end = end
        self.url = url
    }
}

public struct NewsItem: Codable, Sendable, Equatable, Identifiable {
    public var title: String
    public var body: String
    public var date: Date
    public var id: String { "\(title)|\(Int(date.timeIntervalSince1970))" }

    public init(title: String, body: String, date: Date) {
        self.title = title
        self.body = body
        self.date = date
    }
}

/// Everything one feed told us about one cluster.
public struct ClusterStatus: Codable, Sendable, Equatable {
    public var services: [ServiceStatus]
    public var maintenances: [Maintenance]
    public var news: [NewsItem]
    public var fetchedAt: Date

    public init(
        services: [ServiceStatus] = [],
        maintenances: [Maintenance] = [],
        news: [NewsItem] = [],
        fetchedAt: Date
    ) {
        self.services = services
        self.maintenances = maintenances
        self.news = news
        self.fetchedAt = fetchedAt
    }

    /// Worst health among the watched services; nil when the feed reports no health at all.
    public var health: Health? { services.map(\.health).max() }

    public var nextMaintenance: Maintenance? { maintenances.min { $0.start < $1.start } }

    /// Whether a maintenance window with a known end is running at `now`.
    public func isInMaintenance(at now: Date) -> Bool {
        maintenances.contains { window in
            guard let end = window.end else { return false }
            return window.start <= now && now < end
        }
    }
}

/// What the menu bar icon reports: the single most important thing across all shown clusters.
public enum MenuBarState: Sendable, Equatable, CaseIterable {
    /// No shown cluster reports health or is in maintenance.
    case unknown
    case ok, maintenance, degraded, major, down
    /// Updates are paused, so nothing shown is current.
    case paused

    /// Pause wins, then the worst health; a running maintenance window outranks "operational"
    /// only, because some sites publish maintenance and no health at all.
    public static func summarize(_ statuses: [ClusterStatus], paused: Bool, now: Date) -> MenuBarState {
        if paused { return .paused }
        switch statuses.compactMap(\.health).max() {
        case .down: return .down
        case .major: return .major
        case .degraded: return .degraded
        case let health:
            if statuses.contains(where: { $0.isInMaintenance(at: now) }) { return .maintenance }
            return health == nil ? .unknown : .ok
        }
    }

    public var label: String {
        switch self {
        case .unknown: "no health information"
        case .ok: Health.ok.label
        case .maintenance: "Maintenance in progress"
        case .degraded: Health.degraded.label
        case .major: Health.major.label
        case .down: Health.down.label
        case .paused: "updates paused"
        }
    }
}

/// The feed formats HPCBar understands.
public enum Source: String, Codable, Sendable, CaseIterable, Identifiable {
    case jsc, naiss, cineca
    /// A cluster with no status page: only its jobs and certificate are shown.
    /// (Not called `none`, which would read as an absent optional.)
    case jobsOnly = "none"

    public var id: String { rawValue }

    /// The sources that have a status feed to read.
    public static let feeds = allCases.filter(\.hasFeed)

    public var hasFeed: Bool { self != .jobsOnly }

    public var displayName: String {
        switch self {
        case .jsc: "JSC (Jülich)"
        case .naiss: "NAISS"
        case .cineca: "CINECA"
        case .jobsOnly: "None (jobs only)"
        }
    }

    /// What this feed can tell us.
    public var summary: String {
        switch self {
        case .jsc: "Service health and next maintenance"
        case .naiss: "Announcements from the last 14 days"
        case .cineca: "Scheduled maintenance"
        case .jobsOnly: "No status page; only your jobs and certificate"
        }
    }

    /// Explains what the `match` patterns are compared against.
    public var matchHint: String {
        switch self {
        case .jsc: "Matched against service names, e.g. JUPITER, JUWELS Booster, $SCRATCH."
        case .naiss: "Matched against announcement categories and titles, e.g. Arrhenius, Dardel."
        case .cineca: "Matched against maintenance titles, e.g. Leonardo, Pitagora."
        case .jobsOnly: ""
        }
    }

    public var defaultStatusPage: URL? {
        switch self {
        case .jsc: URL(string: "https://status.jsc.fz-juelich.de/")
        case .naiss: URL(string: "https://user.naiss.se/basics/system_status/")
        case .cineca: URL(string: "https://www.hpc.cineca.it/user-support/maintenance-calendar/")
        case .jobsOnly: nil
        }
    }
}

/// One entry of the user's `clusters.json`.
public struct Cluster: Codable, Sendable, Equatable, Identifiable {
    public var name: String
    public var source: Source
    /// Case-insensitive substrings selecting which services / news / events belong to this cluster.
    public var match: [String]
    public var statusPage: URL?
    /// Optional SSH certificate whose expiry should be shown: a path to a `…-cert.pub` file,
    /// or `agent:<text>` for a certificate held by the SSH agent.
    public var certificate: String?
    /// Optional alias from `~/.ssh/config`. When set, HPCBar reads the user's jobs from it.
    public var sshHost: String?
    /// A hidden cluster stays in the list but is not shown, fetched or notified about.
    public var isEnabled: Bool
    public var id: String { name }

    public init(
        name: String, source: Source, match: [String], statusPage: URL? = nil, certificate: String? = nil,
        sshHost: String? = nil, isEnabled: Bool = true
    ) {
        self.name = name
        self.source = source
        self.match = match
        self.statusPage = statusPage
        self.certificate = certificate
        self.sshHost = sshHost
        self.isEnabled = isEnabled
    }

    private enum CodingKeys: String, CodingKey {
        case name, source, match, statusPage, certificate, sshHost
        case isEnabled = "enabled"
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        name = try values.decode(String.self, forKey: .name)
        source = try values.decode(Source.self, forKey: .source)
        match = try values.decodeIfPresent([String].self, forKey: .match) ?? []
        statusPage = try values.decodeIfPresent(URL.self, forKey: .statusPage)
        certificate = try values.decodeIfPresent(String.self, forKey: .certificate)
        sshHost = try values.decodeIfPresent(String.self, forKey: .sshHost)
        isEnabled = try values.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
    }

    public func matches(_ text: String) -> Bool {
        match.isEmpty || match.contains { text.localizedCaseInsensitiveContains($0) }
    }

    public static let defaults: [Cluster] = [
        Cluster(name: "JUPITER", source: .jsc, match: ["JUPITER"], statusPage: Source.jsc.defaultStatusPage),
        Cluster(name: "Arrhenius", source: .naiss, match: ["Arrhenius"], statusPage: Source.naiss.defaultStatusPage),
        Cluster(name: "Leonardo", source: .cineca, match: ["Leonardo"], statusPage: Source.cineca.defaultStatusPage),
    ]
}
