import Foundation

/// The LUMI status page (https://status.lumi.csc.fi): health per component, maintenance and
/// incidents, on three endpoints under one address.
public struct LUMIFormat: FeedFormat {
    public let summary = String(localized: "Service health, incidents and maintenance")
    public let matchTarget = String(localized: "component names")
    public let emptyText = String(localized: "No component matches this cluster")

    public init() {}

    public func requests(for feed: URL) -> [URL] {
        ["status", "maintenance", "incidents"].map { feed.appending(path: $0) }
    }

    private struct Status: Decodable {
        struct Group: Decodable {
            var components: [Component]
        }

        struct Component: Decodable {
            var id: String
            var name: String
            var status: String
        }

        var groups: [Group]
    }

    /// Incidents and maintenance entries look alike.
    private struct Event: Decodable {
        var title: String
        var description: String?
        var component_ids: [String]?
        var start_time: String?
        var end_time: String?
        var status: String?
    }

    private struct Maintenances: Decodable {
        // The list was empty when the fixture was saved, so its entries are assumed to look
        // like incidents and are skipped rather than trusted if they do not.
        var maintenance: Lenient<[Event]>?
    }

    private struct Incidents: Decodable {
        var incidents: [Event]
    }

    public func parse(_ documents: [Data], for cluster: Cluster, now: Date) throws -> ClusterStatus {
        let decoder = JSONDecoder()
        let components = try decoder.decode(Status.self, from: documents.document(0)).groups
            .flatMap(\.components)
            .filter { cluster.matches($0.name) }
        let planned = try decoder.decode(Maintenances.self, from: documents.document(1)).maintenance?.value ?? []
        let incidents = try decoder.decode(Incidents.self, from: documents.document(2)).incidents
        let ids = Set(components.map(\.id))
        // An event with no component listed concerns the whole site.
        func concerns(_ event: Event) -> Bool {
            let affected = event.component_ids ?? []
            return affected.isEmpty || affected.contains { ids.contains($0) }
        }

        let services = components.compactMap { component in
            Health(keyword: component.status).map { ServiceStatus(name: component.name, health: $0) }
        }
        let maintenances = planned.filter(concerns).compactMap { event -> Maintenance? in
            guard let start = event.start_time.flatMap(parseISODate) else { return nil }
            let end = event.end_time.flatMap(parseISODate)
            guard (end ?? start) > now else { return nil }
            return Maintenance(title: event.title, start: start, end: end)
        }
        let news = incidents.filter(concerns).compactMap { event -> NewsItem? in
            guard event.status != "resolved", let date = event.start_time.flatMap(parseISODate) else { return nil }
            if let end = event.end_time.flatMap(parseISODate), end <= now { return nil }
            return NewsItem(title: event.title, body: event.description ?? "", date: date)
        }
        return ClusterStatus(
            services: services,
            maintenances: maintenances.sorted { $0.start < $1.start },
            news: news.sorted { $0.date > $1.date },
            fetchedAt: now
        )
    }
}
