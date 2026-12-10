import Foundation

/// The kinds of notification the user can switch on and off individually.
public enum NotificationKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case healthWorsened, healthRecovered, maintenanceScheduled, announcement, certificateExpiring

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .healthWorsened: String(localized: "Incidents")
        case .healthRecovered: String(localized: "Recovery")
        case .maintenanceScheduled: String(localized: "New maintenance")
        case .announcement: String(localized: "Announcements")
        case .certificateExpiring: String(localized: "SSH certificate expiring")
        }
    }

    public var detail: String {
        switch self {
        case .healthWorsened: String(localized: "A watched service becomes degraded or unavailable")
        case .healthRecovered: String(localized: "A cluster is operational again")
        case .maintenanceScheduled: String(localized: "A maintenance window is announced")
        case .announcement: String(localized: "The site publishes a new announcement")
        case .certificateExpiring: String(localized: "A certificate is about to expire")
        }
    }
}

public struct NotificationEvent: Sendable, Equatable {
    public var kind: NotificationKind
    public var cluster: String
    public var title: String
    public var body: String

    public init(kind: NotificationKind, cluster: String, title: String, body: String = "") {
        self.kind = kind
        self.cluster = cluster
        self.title = title
        self.body = body
    }
}

public struct NotificationPreferences: Codable, Sendable, Equatable {
    /// Off until the user switches it on, which is also when macOS asks for permission.
    public var enabled = false
    /// The certificate warning starts off, shown as "Never" with the lead time kept.
    public var disabledKinds: Set<NotificationKind> = [.certificateExpiring]
    public var mutedClusters: Set<String> = []
    /// How long before expiry the certificate warning is sent.
    public var certificateLeadMinutes = 60

    public init() {}

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = NotificationPreferences()
        enabled = try values.decodeIfPresent(Bool.self, forKey: .enabled) ?? defaults.enabled
        disabledKinds =
            try values.decodeIfPresent(Set<NotificationKind>.self, forKey: .disabledKinds) ?? defaults.disabledKinds
        mutedClusters = try values.decodeIfPresent(Set<String>.self, forKey: .mutedClusters) ?? []
        certificateLeadMinutes = try values.decodeIfPresent(Int.self, forKey: .certificateLeadMinutes) ?? 60
    }

    public func allows(_ event: NotificationEvent) -> Bool {
        enabled && !disabledKinds.contains(event.kind) && !mutedClusters.contains(event.cluster)
    }

    /// The kinds with a plain on/off switch. The certificate warning has a lead time instead.
    public static let switchableKinds = NotificationKind.allCases.filter { $0 != .certificateExpiring }

    /// Whether notifications of `kind` are on.
    public subscript(notifiesAbout kind: NotificationKind) -> Bool {
        get { !disabledKinds.contains(kind) }
        set {
            if newValue {
                disabledKinds.remove(kind)
            } else {
                disabledKinds.insert(kind)
            }
        }
    }

    /// Whether notifications about the cluster called `cluster` are on.
    public subscript(notifiesAboutCluster cluster: String) -> Bool {
        get { !mutedClusters.contains(cluster) }
        set {
            if newValue {
                mutedClusters.remove(cluster)
            } else {
                mutedClusters.insert(cluster)
            }
        }
    }

    /// Minutes before expiry to warn about a certificate, with 0 meaning never. Setting 0
    /// keeps the lead time, so switching the warning back on restores it.
    public var certificateWarningMinutes: Int {
        get { self[notifiesAbout: .certificateExpiring] ? certificateLeadMinutes : 0 }
        set {
            self[notifiesAbout: .certificateExpiring] = newValue != 0
            if newValue != 0 { certificateLeadMinutes = newValue }
        }
    }
}

/// How the optional jobs check over SSH behaves. The defaults are deliberately gentle on login nodes.
public struct JobPreferences: Codable, Sendable, Equatable {
    public static let checkChoices = [2, 5, 10, 15, 30, 60]
    /// 135 minutes stays clear of login helpers that renew a certificate below 2 hours.
    public static let certificateMarginChoices = [0, 30, 60, 135, 240]
    public static let listedChoices = [3, 4, 6, 10, 20]
    public static let connectTimeoutChoices = [5, 10, 20, 30]

    /// Minutes between checks of one cluster when the menu is opened.
    public var checkMinutes = 10
    /// HPCBar connects only while the certificate has at least this many minutes left.
    public var certificateMarginMinutes = 135
    /// How many jobs a cluster's card lists before summarising the rest.
    public var listedJobs = 4
    /// Seconds `ssh` waits for a connection.
    public var connectTimeoutSeconds = 10

    public init() {}

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = JobPreferences()
        // Hand edits are clamped to the range the Settings window offers.
        func clamped(_ key: CodingKeys, _ fallback: Int, _ choices: [Int]) throws -> Int {
            let value = try values.decodeIfPresent(Int.self, forKey: key) ?? fallback
            return min(max(value, choices[0]), choices[choices.count - 1])
        }
        checkMinutes = try clamped(.checkMinutes, defaults.checkMinutes, Self.checkChoices)
        certificateMarginMinutes = try clamped(
            .certificateMarginMinutes, defaults.certificateMarginMinutes, Self.certificateMarginChoices
        )
        listedJobs = try clamped(.listedJobs, defaults.listedJobs, Self.listedChoices)
        connectTimeoutSeconds = try clamped(
            .connectTimeoutSeconds, defaults.connectTimeoutSeconds, Self.connectTimeoutChoices
        )
    }

    public var certificateMargin: TimeInterval { TimeInterval(certificateMarginMinutes) * 60 }
}

/// Everything the Settings window edits, stored in `settings.json`.
public struct Preferences: Codable, Sendable, Equatable {
    public static let refreshChoices = [10, 15, 30, 60]
    public static let manualRefreshChoices = [30, 60, 120, 300]

    /// Minutes between automatic requests of one feed.
    public var refreshMinutes = 30
    /// Whether the menu lists each watched service or only the cluster summary.
    public var showServices = true
    public var menuBar = MenuBarPreferences()
    /// Shortest gap, in seconds, between requests caused by the refresh button. Applies to
    /// status feeds and to login nodes.
    public var manualRefreshSeconds = 120
    public var jobs = JobPreferences()
    /// While this is in the future, HPCBar makes no requests at all. `.distantFuture` means
    /// "until resumed".
    public var pausedUntil: Date?
    public var notifications = NotificationPreferences()

    public init() {}

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let minutes = try values.decodeIfPresent(Int.self, forKey: .refreshMinutes) ?? 30
        // A hand-edited file must not be able to turn HPCBar into a fast poller.
        refreshMinutes = max(minutes, Self.refreshChoices[0])
        showServices = try values.decodeIfPresent(Bool.self, forKey: .showServices) ?? true
        menuBar = try values.decodeIfPresent(MenuBarPreferences.self, forKey: .menuBar) ?? MenuBarPreferences()
        pausedUntil = try values.decodeIfPresent(Date.self, forKey: .pausedUntil)
        let manual = try values.decodeIfPresent(Int.self, forKey: .manualRefreshSeconds) ?? 120
        manualRefreshSeconds = max(manual, Self.manualRefreshChoices[0])
        jobs = try values.decodeIfPresent(JobPreferences.self, forKey: .jobs) ?? JobPreferences()
        notifications =
            try values.decodeIfPresent(NotificationPreferences.self, forKey: .notifications)
            ?? NotificationPreferences()
    }

    public func isPaused(at now: Date) -> Bool {
        pausedUntil.map { $0 > now } ?? false
    }

    public var refreshPolicy: RefreshPolicy {
        RefreshPolicy(interval: TimeInterval(refreshMinutes) * 60, manualMinimum: TimeInterval(manualRefreshSeconds))
    }

    /// Per-cluster limits for the jobs check. After failures the wait doubles, up to an hour.
    public var jobsPolicy: RefreshPolicy {
        RefreshPolicy(
            interval: TimeInterval(jobs.checkMinutes) * 60,
            manualMinimum: TimeInterval(manualRefreshSeconds),
            maxBackoff: 3600
        )
    }
}

/// Works out what is worth telling the user after a refresh.
public enum StatusDiff {
    public static func events(for cluster: Cluster, from old: ClusterStatus?, to new: ClusterStatus)
        -> [NotificationEvent]
    {
        // No previous status means first launch or a newly added cluster: stay quiet.
        guard let old else { return [] }
        var events: [NotificationEvent] = []

        let before = old.health ?? .ok
        if let after = new.health, after > before {
            let affected = new.services.filter { $0.health > .ok }.map(\.name).joined(separator: ", ")
            events.append(
                .init(
                    kind: .healthWorsened, cluster: cluster.name, title: "\(cluster.name): \(after.label)",
                    body: affected
                ))
        } else if before > .ok, new.health == .ok {
            events.append(
                .init(
                    kind: .healthRecovered, cluster: cluster.name,
                    title: String(localized: "\(cluster.name) is operational again")
                ))
        }

        let knownMaintenances = Set(old.maintenances.map(\.id))
        for maintenance in new.maintenances where !knownMaintenances.contains(maintenance.id) {
            events.append(
                .init(
                    kind: .maintenanceScheduled, cluster: cluster.name,
                    title: String(localized: "\(cluster.name): maintenance scheduled"),
                    body: "\(maintenance.title) — \(maintenance.start.formatted(date: .abbreviated, time: .shortened))"
                ))
        }

        let knownNews = Set(old.news.map(\.id))
        for item in new.news where !knownNews.contains(item.id) {
            events.append(
                .init(
                    kind: .announcement, cluster: cluster.name, title: "\(cluster.name): \(item.title)", body: item.body
                ))
        }
        return events
    }

    /// An event when the certificate is still valid but expires within `leadTime`.
    public static func certificateEvent(
        cluster: String, validity: CertificateValidity, now: Date, leadTime: TimeInterval
    ) -> NotificationEvent? {
        guard case .until(let expiry) = validity else { return nil }
        let remaining = expiry.timeIntervalSince(now)
        guard remaining > 0, remaining <= leadTime else { return nil }
        return NotificationEvent(
            kind: .certificateExpiring, cluster: cluster,
            title: String(localized: "\(cluster): SSH certificate expires soon"),
            body: String(localized: "Valid until \(expiry.formatted(date: .omitted, time: .shortened)).")
        )
    }
}
