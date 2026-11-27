import Foundation

/// Turns the raw bytes of one feed into the status of one cluster.
///
/// Fetching and parsing are separate on purpose: several clusters can share a
/// feed (e.g. JUPITER and JUWELS on the JSC page), and the feed is then
/// downloaded once and parsed once per cluster.
public protocol StatusProvider: Sendable {
    var url: URL { get }
    func parse(_ data: Data, for cluster: Cluster, now: Date) throws -> ClusterStatus
}

extension Source {
    /// Nil for a source without a status feed.
    public var provider: (any StatusProvider)? {
        switch self {
        case .jsc: JSCProvider()
        case .naiss: NAISSProvider()
        case .cineca: CinecaProvider()
        case .jobsOnly: nil
        }
    }
}

public struct FeedError: Error, LocalizedError, Equatable {
    public var message: String

    public init(message: String) {
        self.message = message
    }

    public var errorDescription: String? { message }
}

public struct FeedClient: Sendable {
    private let session: URLSession

    public init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.httpAdditionalHeaders = ["User-Agent": "HPCBar/0.1"]
        // The default URL cache honours ETag / Cache-Control, so unchanged feeds cost a 304.
        session = URLSession(configuration: config)
    }

    public func data(for source: Source) async throws -> Data {
        guard let provider = source.provider else { throw FeedError(message: "This source has no status feed") }
        let (data, response) = try await session.data(from: provider.url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw FeedError(message: "HTTP \(code)")
        }
        return data
    }
}

// MARK: - JSC (https://status.jsc.fz-juelich.de)

public struct JSCProvider: StatusProvider {
    public let url = URL(string: "https://status.jsc.fz-juelich.de/api/services/")!

    public init() {}

    private struct Service: Decodable {
        var name: String
        var health: Int
        var next_maintenance: String?
    }

    /// Scale used by the JSC status page: 0 healthy, 10 annotation, 20 minor,
    /// 30 medium, 40 major, 50 critical.
    static func health(_ value: Int) -> Health {
        switch value {
        case ..<20: .ok
        case 20..<40: .degraded
        case 40..<50: .major
        default: .down
        }
    }

    public func parse(_ data: Data, for cluster: Cluster, now: Date) throws -> ClusterStatus {
        let services = try JSONDecoder().decode([Service].self, from: data)
            .filter { cluster.matches($0.name) }
            .sorted { $0.name < $1.name }
        let maintenances = services.compactMap { service -> Maintenance? in
            guard let start = service.next_maintenance.flatMap(parseISODate), start > now else { return nil }
            return Maintenance(title: "\(service.name) maintenance", start: start)
        }
        return ClusterStatus(
            services: services.map { ServiceStatus(name: $0.name, health: Self.health($0.health)) },
            maintenances: maintenances,
            fetchedAt: now
        )
    }
}

// MARK: - NAISS flash news (https://user.naiss.se/basics/system_status/)

/// NAISS publishes announcements only, no per-service health.
public struct NAISSProvider: StatusProvider {
    public let url = URL(string: "https://hpc.pages.naiss.se/user-documentation/flashnews/index.json")!
    /// Announcements older than this are not shown.
    public var maxAge: TimeInterval = 14 * 86400
    public var maxItems = 3

    public init() {}

    private struct Item: Decodable {
        var title: String
        var category: String?
        var content: String?
        var updated: String
    }

    public func parse(_ data: Data, for cluster: Cluster, now: Date) throws -> ClusterStatus {
        let news = try JSONDecoder().decode([Item].self, from: data)
            .filter { cluster.matches($0.category ?? "") || cluster.matches($0.title) }
            .compactMap { item -> NewsItem? in
                guard let date = parseISODate(item.updated), now.timeIntervalSince(date) <= maxAge else { return nil }
                return NewsItem(title: item.title, body: item.content ?? "", date: date)
            }
            .sorted { $0.date > $1.date }
        return ClusterStatus(news: Array(news.prefix(maxItems)), fetchedAt: now)
    }
}

// MARK: - CINECA maintenance calendar (https://www.hpc.cineca.it/user-support/maintenance-calendar/)

/// CINECA publishes scheduled maintenance only, no per-service health.
public struct CinecaProvider: StatusProvider {
    public let url = URL(string: "https://www.hpc.cineca.it/wp-json/tribe/events/v1/events?per_page=50")!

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

    public func parse(_ data: Data, for cluster: Cluster, now: Date) throws -> ClusterStatus {
        let maintenances = try JSONDecoder().decode(Response.self, from: data).events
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

// MARK: - Date helpers

/// Parses `2026-12-07T08:00:00Z` and `2026-11-24T13:19:18+01:00`.
func parseISODate(_ string: String) -> Date? {
    try? Date(string, strategy: .iso8601)
}

/// Parses `2026-12-15 07:00:00`, interpreted as UTC.
func parseUTCDate(_ string: String) -> Date? {
    parseISODate(string.replacingOccurrences(of: " ", with: "T") + "Z")
}
