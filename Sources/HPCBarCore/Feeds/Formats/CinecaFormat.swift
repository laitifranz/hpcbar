import Foundation

/// The CINECA maintenance calendar (https://www.hpc.cineca.it/user-support/maintenance-calendar/),
/// served by the WordPress plugin "The Events Calendar": scheduled maintenance only,
/// no per-service health.
public struct CinecaFormat: FeedFormat {
    public let summary = String(localized: "Scheduled maintenance")
    public let matchTarget = String(localized: "maintenance titles")
    public let emptyText = String(localized: "No maintenance scheduled")

    public init() {}

    private struct Response: Decodable {
        var events: [Event]
    }

    private struct Event: Decodable {
        var title: String
        var utc_start_date: String
        var utc_end_date: String?
        var url: URL?
    }

    public func parse(_ documents: [Data], for cluster: Cluster, now: Date) throws -> ClusterStatus {
        let maintenances = try JSONDecoder().decode(Response.self, from: documents.document()).events
            .filter { cluster.matches($0.title) }
            .compactMap { event -> Maintenance? in
                guard let start = parseUTCDate(event.utc_start_date) else { return nil }
                let end = event.utc_end_date.flatMap(parseUTCDate)
                guard (end ?? start) > now else { return nil }
                return Maintenance(title: event.title, start: start, end: end, url: event.url)
            }
            .sorted { $0.start < $1.start }
        return ClusterStatus(maintenances: maintenances, fetchedAt: now)
    }
}
