import Foundation

/// The public maintenance announcements of a Waldur portal
/// (`/api/public-maintenance-announcements/`), as the EuroHPC allocations portal publishes them
/// for the systems it allocates: scheduled maintenance only, no per-service health.
///
/// An announcement lists the offerings it affects ("Leonardo BOOSTER", "Deucalion GPU"), and its
/// impact on each ("Full outage", "Partial outage"). That impact describes the window, not the
/// health of a service, so it is not read as health.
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
        for announcement in announcements {
            guard let maintenance = Self.maintenance(announcement, for: cluster, now: now),
                uuids.insert(announcement.uuid).inserted, ids.insert(maintenance.id).inserted
            else { continue }
            maintenances.append(maintenance)
        }
        return ClusterStatus(maintenances: maintenances.sorted { $0.start < $1.start }, fetchedAt: now)
    }

    private static func maintenance(_ announcement: Announcement, for cluster: Cluster, now: Date) -> Maintenance? {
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
        return Maintenance(
            title: announcement.name, start: start, end: end, url: url, details: details(of: matched))
    }

    /// The matched offerings grouped by their impact: one line naming the offerings and the
    /// impact, then its description. Text from the feed, shown as it is.
    private static func details(of offerings: [Offering]) -> String? {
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
        guard !groups.isEmpty else { return nil }
        return groups.map { group in
            var lines = [group.names.joined(separator: ", ") + (group.level.isEmpty ? "" : ": \(group.level)")]
            if !group.description.isEmpty { lines.append(group.description) }
            return lines.joined(separator: "\n")
        }
        .joined(separator: "\n")
    }
}
