import Foundation

/// The kinds of notification the user can switch on and off individually.
public enum NotificationKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case healthWorsened, healthRecovered, maintenanceScheduled, announcement, certificateExpiring

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .healthWorsened: "Incidents"
        case .healthRecovered: "Recovery"
        case .maintenanceScheduled: "New maintenance"
        case .announcement: "Announcements"
        case .certificateExpiring: "SSH certificate expiring"
        }
    }

    public var detail: String {
        switch self {
        case .healthWorsened: "A watched service becomes degraded or unavailable"
        case .healthRecovered: "A cluster is operational again"
        case .maintenanceScheduled: "A maintenance window is announced"
        case .announcement: "The site publishes a new announcement"
        case .certificateExpiring: "A certificate is about to expire"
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
    public var enabled = true
    public var disabledKinds: Set<NotificationKind> = []
    public var mutedClusters: Set<String> = []
    /// How long before expiry the certificate warning is sent.
    public var certificateLeadMinutes = 60

    public init() {}

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try values.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        disabledKinds = try values.decodeIfPresent(Set<NotificationKind>.self, forKey: .disabledKinds) ?? []
        mutedClusters = try values.decodeIfPresent(Set<String>.self, forKey: .mutedClusters) ?? []
        certificateLeadMinutes = try values.decodeIfPresent(Int.self, forKey: .certificateLeadMinutes) ?? 60
    }

    public func allows(_ event: NotificationEvent) -> Bool {
        enabled && !disabledKinds.contains(event.kind) && !mutedClusters.contains(event.cluster)
    }
}

/// Everything the Settings window edits, stored in `settings.json`.
public struct Preferences: Codable, Sendable, Equatable {
    public static let refreshChoices = [10, 15, 30, 60]

    /// Minutes between automatic requests of one feed.
    public var refreshMinutes = 15
    /// Whether the menu lists each watched service or only the cluster summary.
    public var showServices = true
    /// While this is in the future, HPCBar makes no requests at all. `.distantFuture` means
    /// "until resumed".
    public var pausedUntil: Date?
    public var notifications = NotificationPreferences()

    public init() {}

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let minutes = try values.decodeIfPresent(Int.self, forKey: .refreshMinutes) ?? 15
        // A hand-edited file must not be able to turn HPCBar into a fast poller.
        refreshMinutes = max(minutes, Self.refreshChoices[0])
        showServices = try values.decodeIfPresent(Bool.self, forKey: .showServices) ?? true
        pausedUntil = try values.decodeIfPresent(Date.self, forKey: .pausedUntil)
        notifications = try values.decodeIfPresent(NotificationPreferences.self, forKey: .notifications)
            ?? NotificationPreferences()
    }

    public func isPaused(at now: Date) -> Bool {
        pausedUntil.map { $0 > now } ?? false
    }

    public var refreshPolicy: RefreshPolicy {
        RefreshPolicy(interval: TimeInterval(refreshMinutes) * 60)
    }
}

/// Works out what is worth telling the user after a refresh.
public enum StatusDiff {
    public static func events(for cluster: Cluster, from old: ClusterStatus?, to new: ClusterStatus) -> [NotificationEvent] {
        // No previous status means first launch or a newly added cluster: stay quiet.
        guard let old else { return [] }
        var events: [NotificationEvent] = []

        let before = old.health ?? .ok
        if let after = new.health, after > before {
            let affected = new.services.filter { $0.health > .ok }.map(\.name).joined(separator: ", ")
            events.append(.init(
                kind: .healthWorsened, cluster: cluster.name, title: "\(cluster.name): \(after.label)", body: affected
            ))
        } else if before > .ok, new.health == .ok {
            events.append(.init(
                kind: .healthRecovered, cluster: cluster.name, title: "\(cluster.name) is operational again"
            ))
        }

        let knownMaintenances = Set(old.maintenances.map(\.id))
        for maintenance in new.maintenances where !knownMaintenances.contains(maintenance.id) {
            events.append(.init(
                kind: .maintenanceScheduled, cluster: cluster.name,
                title: "\(cluster.name): maintenance scheduled",
                body: "\(maintenance.title) — \(maintenance.start.formatted(date: .abbreviated, time: .shortened))"
            ))
        }

        let knownNews = Set(old.news.map(\.id))
        for item in new.news where !knownNews.contains(item.id) {
            events.append(.init(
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
            title: "\(cluster): SSH certificate expires soon",
            body: "Valid until \(expiry.formatted(date: .omitted, time: .shortened))."
        )
    }
}
