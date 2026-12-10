import Foundation

/// A Statuspal status page (https://statuspal.io), used by several European sites: a tree of
/// services with health, incidents, maintenance and notices.
///
/// The site's feed is `https://statuspal.eu/api/v2/status_pages/<subdomain>/summary`.
/// Statuspal gives times without a zone; they are UTC.
public struct StatuspalFormat: FeedFormat {
    public let summary = String(localized: "Service health, incidents and maintenance")
    public let matchTarget = String(localized: "service names")
    public let emptyText = String(localized: "No service matches this cluster")

    /// Incidents and notices shown at most.
    public var maxNews = 3

    public init() {}

    private struct Summary: Decodable {
        var services: [Service]
        var incidents: [Notice]?
        var maintenances: [Notice]?
        var upcoming_maintenances: [Notice]?
        var info_notices: [Notice]?
    }

    private struct Service: Decodable {
        var id: Int
        var name: String
        var current_incident_type: String?
        var children: [Service]?
    }

    private struct Notice: Decodable {
        struct Update: Decodable {
            var description: String?
        }

        struct Translation: Decodable {
            var title: String?
        }

        var title: String
        var type: String?
        var url: String?
        var starts_at: String?
        var ends_at: String?
        var featured_from: String?
        var updates: [Update]?
        var service_ids: [Int]?
        var translations: [String: Translation]?

        /// The English title when the page has one; some pages write in their own language.
        var englishTitle: String { translations?["en"]?.title ?? title }
    }

    public func parse(_ documents: [Data], for cluster: Cluster, now: Date) throws -> ClusterStatus {
        let page = try JSONDecoder().decode(Summary.self, from: documents.document())

        // A service belongs to the cluster by its own name or by an ancestor's, so that
        // "Emmy" selects each Emmy partition and a matching parent brings its children.
        var matched: [Service] = []
        func collect(_ service: Service, inherited: Bool) {
            let belongs = inherited || cluster.matches(service.name)
            if belongs { matched.append(service) }
            for child in service.children ?? [] { collect(child, inherited: belongs) }
        }
        for service in page.services { collect(service, inherited: false) }
        let ids = Set(matched.map(\.id))
        func concerns(_ notice: Notice) -> Bool {
            (notice.service_ids ?? []).contains { ids.contains($0) }
        }

        let services = matched.compactMap { service -> ServiceStatus? in
            // No incident means the service is fine; "scheduled" is maintenance, not a health level.
            let health = service.current_incident_type.map { Health(keyword: $0) } ?? .ok
            return health.map { ServiceStatus(name: service.name, health: $0) }
        }

        func maintenance(_ notice: Notice, running: Bool) -> Maintenance? {
            guard let start = notice.starts_at.flatMap(parseUTCDate) else { return nil }
            let end = notice.ends_at.flatMap(parseUTCDate)
            // A running window often has no end yet; an upcoming one is over once it has passed.
            guard (end ?? (running ? .distantFuture : start)) > now else { return nil }
            return Maintenance(title: notice.englishTitle, start: start, end: end, url: notice.url.flatMap(URL.init))
        }
        var seen: Set<String> = []
        let maintenances =
            ((page.maintenances ?? []).filter(concerns).compactMap { maintenance($0, running: true) }
            + (page.upcoming_maintenances ?? []).filter(concerns).compactMap { maintenance($0, running: false) })
            .filter { seen.insert($0.id).inserted }

        let incidents = (page.incidents ?? []).filter { $0.type != "scheduled" && $0.type != "maintenance" }
        let news = (incidents + (page.info_notices ?? [])).filter(concerns)
            .compactMap { notice -> NewsItem? in
                guard let date = (notice.starts_at ?? notice.featured_from).flatMap(parseUTCDate) else { return nil }
                return NewsItem(title: notice.englishTitle, body: notice.updates?.first?.description ?? "", date: date)
            }
            .sorted { $0.date > $1.date }
        return ClusterStatus(
            services: services,
            maintenances: maintenances.sorted { $0.start < $1.start },
            news: Array(news.prefix(maxNews)),
            fetchedAt: now
        )
    }
}
