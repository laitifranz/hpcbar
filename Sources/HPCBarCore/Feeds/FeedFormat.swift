import Foundation

/// One way a site publishes its status: the JSC status API, an Atlassian Statuspage, and so on.
///
/// A format knows how to turn the raw documents of a feed into `ClusterStatus`, the one
/// model the rest of the app understands. Which sites use the format is listed in `Catalog`.
///
/// To add a format: write a type conforming to this protocol in `Feeds/Formats`, add at least
/// one site using it to `Catalog.builtIn`, and save a real response as a test fixture.
/// Nothing else in the app needs to change.
public protocol FeedFormat: Sendable {
    /// What a feed of this format can tell, e.g. "Service health and next maintenance".
    var summary: String { get }
    /// What a cluster's `match` patterns are compared against, e.g. "service names".
    var matchTarget: String { get }
    /// What a card says when nothing in the feed matches the cluster.
    var emptyText: String { get }

    /// The URLs to request for a site whose feed address is `feed`. Most formats need only
    /// `feed` itself; one that splits health and maintenance over two endpoints returns both.
    func requests(for feed: URL) -> [URL]

    /// Turns the responses to `requests(for:)`, in the same order, into the status of one cluster.
    ///
    /// Fetching and parsing are separate on purpose: several clusters can share a site
    /// (e.g. JUPITER and JUWELS at JSC), and the feed is then downloaded once and parsed
    /// once per cluster. Must be pure: no network, and `now` instead of `Date()`.
    func parse(_ documents: [Data], for cluster: Cluster, now: Date) throws -> ClusterStatus
}

extension FeedFormat {
    public func requests(for feed: URL) -> [URL] { [feed] }

    /// Convenience for a format with a single document.
    public func parse(_ document: Data, for cluster: Cluster, now: Date) throws -> ClusterStatus {
        try parse([document], for: cluster, now: now)
    }
}

extension [Data] {
    /// The document at `index`, or a `FeedError` when the feed returned fewer than expected.
    public func document(_ index: Int = 0) throws -> Data {
        guard indices.contains(index) else { throw FeedError(message: String(localized: "The feed is incomplete")) }
        return self[index]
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

    /// What HPCBar calls itself to a status page: "HPCBar/0.3.0", or "HPCBar/dev" for a build
    /// without a version.
    public static func userAgent(version: String?) -> String {
        let version = version?.trimmingCharacters(in: .whitespaces) ?? ""
        return "HPCBar/\(version.isEmpty ? "dev" : version)"
    }

    /// The longest one request may take, waiting for a network included.
    static let resourceTimeout: TimeInterval = 60

    /// Whether `error` says this Mac could not reach the network, and not that the site
    /// answered badly. Such a failure says nothing about the feed, so it must not make
    /// HPCBar wait longer before the next attempt.
    public static func isConnectivityFailure(_ error: any Error) -> Bool {
        guard let error = error as? URLError else { return false }
        return switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .dnsLookupFailed, .timedOut,
            .dataNotAllowed, .internationalRoamingOff:
            true
        default: false
        }
    }

    /// `version` is the app's version, which only the app's bundle knows.
    public init(version: String? = nil) {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        // A Mac that has just woken up has no network for a few seconds. The request waits
        // for it instead of failing at once, and gives up after `resourceTimeout` in all.
        config.waitsForConnectivity = true
        config.timeoutIntervalForResource = Self.resourceTimeout
        config.httpAdditionalHeaders = ["User-Agent": Self.userAgent(version: version)]
        // The default URL cache honours ETag / Cache-Control, so unchanged feeds cost a 304.
        session = URLSession(configuration: config)
    }

    /// Downloads every document of a site's feed, one request per URL, in order.
    public func documents(for site: Site) async throws -> [Data] {
        try await Self.documents(for: site) { url in
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse else { throw FeedError(message: "HTTP -1") }
            if let failure = Self.failure(in: http) { throw failure }
            return data
        }
    }

    /// The documents of a site's feed, or of its fallback feed when the site answered badly.
    ///
    /// The fallback is not tried when this Mac has no network: it would fail the same way.
    /// When it fails too, the error is the feed's, which is what the site is known by.
    static func documents(for site: Site, get: (URL) async throws -> Data) async throws -> [Data] {
        func all(_ urls: [URL]) async throws -> [Data] {
            var documents: [Data] = []
            for url in urls { documents.append(try await get(url)) }
            return documents
        }
        do {
            return try await all(site.requests)
        } catch {
            guard !site.fallbackRequests.isEmpty, !Task.isCancelled, !isConnectivityFailure(error),
                let documents = try? await all(site.fallbackRequests)
            else { throw error }
            return documents
        }
    }

    /// Why a response is not a feed, or nil when it is one.
    ///
    /// A site behind Cloudflare can answer a program with a challenge only a browser passes,
    /// and marks that answer `cf-mitigated: challenge`. The status code alone ("HTTP 403")
    /// would not tell the user that nothing is wrong on their side and only the site can lift it.
    static func failure(in response: HTTPURLResponse) -> FeedError? {
        if response.value(forHTTPHeaderField: "cf-mitigated")?.lowercased() == "challenge" {
            return FeedError(message: String(localized: "Blocked by the site’s bot protection"))
        }
        guard (200..<300).contains(response.statusCode) else {
            return FeedError(message: "HTTP \(response.statusCode)")
        }
        return nil
    }
}

// MARK: - Shared vocabulary

extension Health {
    /// Maps the words status pages commonly use to HPCBar's scale, so every format reports
    /// the same thing for the same word. Case, `_` and `-` are ignored. Instatus writes its
    /// words without spaces (`MAJOROUTAGE`), so those are listed too.
    ///
    /// Nil for anything else. In particular "under maintenance" is not a health level (it is
    /// a maintenance window), and an unknown word must never be read as "operational".
    public init?(keyword: String) {
        let word = keyword.lowercased()
            .replacing("_", with: " ").replacing("-", with: " ")
            .trimmingCharacters(in: .whitespaces)
        switch word {
        case "operational", "ok", "up", "online", "active", "available", "healthy", "normal": self = .ok
        case "degraded", "degraded performance", "minor", "minor outage", "warning": self = .degraded
        case "degradedperformance", "minoroutage": self = .degraded
        // Instatus's word for a page with an open incident. It does not say how bad, so it
        // is read as the mildest level that is not operational.
        case "hasissues": self = .degraded
        case "partial outage", "partialoutage", "major", "disrupted": self = .major
        case "major outage", "majoroutage", "outage", "critical", "down", "offline", "unavailable": self = .down
        default: return nil
        }
    }
}

// MARK: - Decoding helpers

/// A field whose shape is not known for certain, e.g. one that was always `null` or empty when
/// the fixture was saved. Decodes to nil instead of making the whole feed fail.
struct Lenient<Value: Decodable>: Decodable {
    var value: Value?

    init(from decoder: any Decoder) throws {
        value = try? Value(from: decoder)
    }
}

// MARK: - Date helpers

/// Parses `2026-12-07T08:00:00Z`, `2026-11-24T13:19:18+01:00` and `2026-12-01T08:00:00.000+08:00`.
func parseISODate(_ string: String) -> Date? {
    (try? Date(string, strategy: .iso8601))
        ?? (try? Date(string, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
}

/// Parses `2026-12-15 07:00:00` and `2026-12-15T07:00:00`, interpreted as UTC.
func parseUTCDate(_ string: String) -> Date? {
    parseISODate(string.replacingOccurrences(of: " ", with: "T") + "Z")
}

/// Parses `2026-12-16T06:00:00` as wall-clock time in `zone`, for feeds that give local
/// times without saying so.
func parseLocalDate(_ string: String, in zone: TimeZone) -> Date? {
    guard let utc = parseUTCDate(string) else { return nil }
    // Shift by the zone's offset at that moment; a second pass settles daylight-saving edges.
    let first = utc.addingTimeInterval(-TimeInterval(zone.secondsFromGMT(for: utc)))
    return utc.addingTimeInterval(-TimeInterval(zone.secondsFromGMT(for: first)))
}
