import Foundation

/// An Atlassian Statuspage (https://www.atlassian.com/software/statuspage), used by many
/// sites: health per component, open incidents and scheduled maintenance.
///
/// The site's feed is the address of its status page, e.g. `https://status.pawsey.org.au`.
public struct StatuspageFormat: FeedFormat {
    public let summary = String(localized: "Service health, incidents and scheduled maintenance")
    public let matchTarget = String(localized: "component names")
    public let emptyText = String(localized: "No component matches this cluster")

    /// Open incidents shown at most.
    public var maxNews = 3

    public init() {}

    public func requests(for feed: URL) -> [URL] {
        [feed.appending(path: "api/v2/summary.json")]
    }

    private struct Summary: Decodable {
        var components: [Component]
        var incidents: [Event]?
        var scheduled_maintenances: [Event]?
    }

    private struct Component: Decodable {
        var id: String
        var name: String
        var status: String
        var group_id: String?
    }

    private struct Event: Decodable {
        struct Update: Decodable {
            var body: String?
        }

        struct Reference: Decodable {
            var id: String
        }

        var name: String
        var status: String?
        var scheduled_for: String?
        var scheduled_until: String?
        var started_at: String?
        var updated_at: String?
        var shortlink: String?
        var incident_updates: [Update]?
        var components: [Reference]?
    }

    public func parse(_ documents: [Data], for cluster: Cluster, now: Date) throws -> ClusterStatus {
        let page = try JSONDecoder().decode(Summary.self, from: documents.document())
        let names = Dictionary(page.components.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        // A component belongs to the cluster by its own name or by its group's, so that
        // "Setonix" also selects the login nodes and partitions listed under it.
        let components = page.components.filter { component in
            cluster.matches(component.name) || component.group_id.flatMap { names[$0] }.map(cluster.matches) == true
        }
        let ids = Set(components.map(\.id))
        // An event with no component listed concerns the whole site.
        func concerns(_ event: Event) -> Bool {
            let affected = event.components ?? []
            return affected.isEmpty || affected.contains { ids.contains($0.id) } || cluster.matches(event.name)
        }

        let services = components.compactMap { component in
            Health(keyword: component.status).map { ServiceStatus(name: component.name, health: $0) }
        }
        let maintenances = (page.scheduled_maintenances ?? []).filter(concerns)
            .compactMap { event -> Maintenance? in
                guard let start = event.scheduled_for.flatMap(parseISODate) else { return nil }
                let end = event.scheduled_until.flatMap(parseISODate)
                guard (end ?? start) > now, event.status != "completed" else { return nil }
                return Maintenance(title: event.name, start: start, end: end, url: event.shortlink.flatMap(URL.init))
            }
        let news = (page.incidents ?? []).filter(concerns)
            .compactMap { event -> NewsItem? in
                guard event.status != "resolved", event.status != "postmortem",
                    let date = (event.updated_at ?? event.started_at).flatMap(parseISODate)
                else { return nil }
                return NewsItem(title: event.name, body: event.incident_updates?.first?.body ?? "", date: date)
            }
            .sorted { $0.date > $1.date }
        return ClusterStatus(
            services: services.sorted { $0.name < $1.name },
            maintenances: maintenances.sorted { $0.start < $1.start },
            news: Array(news.prefix(maxNews)),
            fetchedAt: now
        )
    }
}
