import Foundation

/// The ACCESS operations API (https://operations.access-ci.org/infrastructure_news): the
/// outages that are current at the resources of ACCESS, each with the resources it affects.
///
/// The feed lists outages, not resources, so it carries no health: a cluster that matches
/// nothing has no outage reported, which is not the same as being known to work.
public struct ACCESSFormat: FeedFormat {
    public let summary = String(localized: "Current outages")
    public let matchTarget = String(localized: "resource IDs")
    public let emptyText = String(localized: "No outage reported")

    /// Outages without a window shown at most.
    public var maxNews = 3

    public init() {}

    private struct Response: Decodable {
        var results: [Outage]
    }

    private struct Outage: Decodable {
        struct Resource: Decodable {
            var ResourceID: String
        }

        var Subject: String
        var Content: String?
        var OutageStart: String
        var OutageEnd: String?
        /// `Full`, `Partial`, `Degraded`, `Reconfiguration` or `Retirement`.
        var OutageType: String?
        var AffectedResources: [Resource]?
    }

    /// Types that announce a change rather than a time when the resource cannot be used.
    static let notices: Set<String> = ["reconfiguration", "retirement"]

    public func parse(_ documents: [Data], for cluster: Cluster, now: Date) throws -> ClusterStatus {
        var maintenances: [Maintenance] = []
        var news: [NewsItem] = []
        for outage in try JSONDecoder().decode(Response.self, from: documents.document()).results {
            let resources = (outage.AffectedResources ?? []).map(\.ResourceID)
            // ACCESS is many sites, so an outage that names no resource belongs to no cluster.
            guard cluster.match.isEmpty || resources.contains(where: cluster.matches),
                let start = parseISODate(outage.OutageStart)
            else { continue }
            let end = outage.OutageEnd.flatMap(parseISODate)
            if let end, end <= now { continue }
            let title = outage.Subject.trimmingCharacters(in: .whitespacesAndNewlines)
            let isNotice = Self.notices.contains((outage.OutageType ?? "").lowercased())
            // A window needs an end, or it would vanish the moment it starts. An outage that
            // has begun with no end in sight, and a notice, are shown with their text instead.
            if isNotice || (end == nil && start <= now) {
                news.append(NewsItem(title: title, body: plainText(html: outage.Content ?? ""), date: start))
            } else {
                maintenances.append(Maintenance(title: title, start: start, end: end))
            }
        }
        // The feed holds only what is current, so there is no limit by age.
        return ClusterStatus(
            maintenances: maintenances.sorted { $0.start < $1.start },
            news: Array(news.sorted { $0.date > $1.date }.prefix(maxNews)),
            fetchedAt: now
        )
    }
}
