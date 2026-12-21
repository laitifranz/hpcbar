import Foundation

/// The public maintenance announcements of a Waldur portal
/// (`/api/public-maintenance-announcements/`), as the EuroHPC allocations portal publishes them
/// for the systems it allocates: maintenance, and the health of what a running one affects.
///
/// An announcement lists the offerings it affects ("Leonardo BOOSTER", "Deucalion GPU"), and its
/// impact on each ("Full outage", "Partial outage"). While the announcement is in progress that
/// impact is the offering's health, planned or not: the portal says outright that the system
/// cannot be used. An offering no running announcement names has no health, since the portal
/// never says that a system is fine.
public struct WaldurFormat: FeedFormat {
    public let summary = String(localized: "Scheduled maintenance")
    public let matchTarget = String(localized: "system names")
    public let emptyText = String(localized: "No maintenance scheduled")

    public init() {}

    private struct Announcement: Decodable {
        var uuid: String
        var name: String
        var state: String
        var external_reference_url: String?
        var scheduled_start: String?
        var scheduled_end: String?
        var actual_start: String?
        // Always null when the fixture was saved; assumed to be a date like `actual_start`.
        var actual_end: Lenient<String>?
        var affected_offerings: [Offering]?
    }

    private struct Offering: Decodable {
        var offering_name: String
        var impact_level_display: String?
        var impact_description: String?
    }

    public func parse(_ documents: [Data], for cluster: Cluster, now: Date) throws -> ClusterStatus {
        let announcements = try JSONDecoder().decode([Announcement].self, from: documents.document())
        // One window per announcement, however many of its offerings match, and one per title and start.
        var uuids: Set<String> = []
        var ids: Set<String> = []
        var maintenances: [Maintenance] = []
        var services: [ServiceStatus] = []
        for announcement in announcements {
            guard let (maintenance, affected) = Self.window(announcement, for: cluster, now: now),
                uuids.insert(announcement.uuid).inserted, ids.insert(maintenance.id).inserted
            else { continue }
            maintenances.append(maintenance)
            // An offering named by two running announcements has the worse of the two.
            for service in affected {
                if let index = services.firstIndex(where: { $0.name == service.name }) {
                    services[index].health = max(services[index].health, service.health)
                } else {
                    services.append(service)
                }
            }
        }
        return ClusterStatus(
            services: services, maintenances: maintenances.sorted { $0.start < $1.start }, fetchedAt: now)
    }

    /// The window of an announcement that belongs to `cluster`, and the health of the offerings it
    /// affects while it is in progress.
    private static func window(
        _ announcement: Announcement, for cluster: Cluster, now: Date
    ) -> (Maintenance, [ServiceStatus])? {
        // The feed is asked for these two states only; one added later is not guessed at.
        let inProgress = announcement.state == "In progress"
        guard inProgress || announcement.state == "Scheduled" else { return nil }

        // An announcement names the systems it affects. One that names none is matched by its title.
        let offerings = announcement.affected_offerings ?? []
        let matched = offerings.filter { cluster.matches($0.offering_name) }
        guard offerings.isEmpty ? cluster.matches(announcement.name) : !matched.isEmpty else { return nil }

        guard let start = (announcement.actual_start ?? announcement.scheduled_start).flatMap(parseISODate) else {
            return nil
        }
        var end = (announcement.actual_end?.value ?? announcement.scheduled_end).flatMap(parseISODate)
        if inProgress {
            // The portal lists a window as long as it runs: being listed is what tells that it is
            // not over. Its end date can be a placeholder, so a past one says nothing.
            if let known = end, known <= now { end = nil }
        } else if (end ?? start) <= now {
            return nil
        }
        let url = announcement.external_reference_url.flatMap { $0.isEmpty ? nil : URL(string: $0) }
        // "No impact", and a level added later, are no health: an unknown word is never guessed at.
        let affected =
            inProgress
            ? matched.compactMap { offering in
                offering.impact_level_display.flatMap(Health.init(keyword:)).map {
                    ServiceStatus(name: offering.offering_name, health: $0)
                }
            } : []
        let maintenance = Maintenance(
            title: announcement.name, start: start, end: end, url: url,
            details: details(of: matched, inProgress: inProgress))
        return (maintenance, affected)
    }

    /// The matched offerings grouped by their impact: one line naming the offerings and the
    /// impact, then its description. Text from the feed, shown as it is.
    ///
    /// While the announcement is in progress the offerings and their impact are already told as
    /// health, so when they all share one impact only its description is left to tell.
    private static func details(of offerings: [Offering], inProgress: Bool) -> String? {
        var groups: [(names: [String], level: String, description: String)] = []
        for offering in offerings {
            let level = offering.impact_level_display?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let description = offering.impact_description?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if let index = groups.firstIndex(where: { $0.level == level && $0.description == description }) {
                groups[index].names.append(offering.offering_name)
            } else {
                groups.append(([offering.offering_name], level, description))
            }
        }
        if inProgress, groups.count == 1, let group = groups.first, Health(keyword: group.level) != nil {
            return group.description.isEmpty ? nil : group.description
        }
        guard !groups.isEmpty else { return nil }
        return groups.map { group in
            var lines = [group.names.joined(separator: ", ") + (group.level.isEmpty ? "" : ": \(group.level)")]
            if !group.description.isEmpty { lines.append(group.description) }
            return lines.joined(separator: "\n")
        }
        .joined(separator: "\n")
    }
}
