import Foundation

/// An Instatus status page (https://instatus.com): one health for the whole page, open
/// incidents and scheduled maintenance. The summary has no components, so a cluster cannot
/// have a health of its own.
///
/// The site's feed is the address of the page's summary, e.g.
/// `https://status.rc.fas.harvard.edu/api/v2/summary.json`.
public struct InstatusFormat: FeedFormat {
    public let summary = String(localized: "Overall health, incidents and scheduled maintenance")
    public let matchTarget = String(localized: "the page name, and incident and maintenance titles")
    public let emptyText = String(localized: "Nothing on the page matches this cluster")

    /// Open incidents shown at most.
    public var maxNews = 3

    public init() {}

    private struct Summary: Decodable {
        var page: Page
        // Absent when the fixture was saved; the fields are assumed from the Instatus
        // documentation.
        var activeIncidents: Lenient<[Incident]>?
        var activeMaintenances: [Event]?
    }

    private struct Page: Decodable {
        var name: String
        /// `UP`, `HASISSUES` or `UNDERMAINTENANCE`.
        var status: String
    }

    private struct Incident: Decodable {
        var name: String
        var started: String?
        var status: String?
        /// E.g. `MAJOROUTAGE`.
        var impact: String?
        var updatedAt: String?
    }

    private struct Event: Decodable {
        var name: String
        var start: String
        /// `NOTSTARTEDYET`, `INPROGRESS` or `COMPLETED`.
        var status: String?
        var duration: Lenient<Minutes>?
        var url: URL?
    }

    /// A number of minutes, as a number (as in the fixture) or as text.
    private struct Minutes: Decodable {
        var value: Double

        init(from decoder: any Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let number = try? container.decode(Double.self) {
                value = number
            } else if let number = Double(try container.decode(String.self)) {
                value = number
            } else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a number of minutes")
            }
        }
    }

    public func parse(_ documents: [Data], for cluster: Cluster, now: Date) throws -> ClusterStatus {
        let summary = try JSONDecoder().decode(Summary.self, from: documents.document())
        // A cluster that matches the page name watches the whole page; any other sees only
        // the incidents and maintenance whose title mentions it.
        let wholePage = cluster.matches(summary.page.name)
        func concerns(_ title: String) -> Bool { wholePage || cluster.matches(title) }

        let incidents = (summary.activeIncidents?.value ?? []).filter { $0.status?.uppercased() != "RESOLVED" }
        var services: [ServiceStatus] = []
        // The page's word decides whether there is a health at all: "under maintenance" and
        // an unknown word give none. An open incident can only make it worse.
        if wholePage, let health = Health(keyword: summary.page.status) {
            let impacts = incidents.compactMap { $0.impact.flatMap(Health.init(keyword:)) }
            services = [ServiceStatus(name: summary.page.name, health: ([health] + impacts).max() ?? health)]
        }
        let maintenances = (summary.activeMaintenances ?? []).filter { concerns($0.name) }
            .compactMap { event -> Maintenance? in
                guard let start = parseISODate(event.start) else { return nil }
                let end = (event.duration?.value?.value).map { start.addingTimeInterval($0 * 60) }
                guard (end ?? start) > now, event.status?.uppercased() != "COMPLETED" else { return nil }
                return Maintenance(title: event.name, start: start, end: end, url: event.url)
            }
        let news = incidents.filter { concerns($0.name) }
            .compactMap { incident -> NewsItem? in
                guard let date = (incident.updatedAt ?? incident.started).flatMap(parseISODate) else { return nil }
                return NewsItem(title: incident.name, body: "", date: date)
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
