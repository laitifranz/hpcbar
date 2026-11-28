import Foundation

/// A place that publishes status for one or more clusters: a format plus where to find it.
public struct Site: Sendable, Identifiable {
    /// Stored in the user's `clusters.json` and used as the cache key. Short and lowercase.
    public let id: String
    /// The site's name as its users say it.
    public let name: String
    public let format: any FeedFormat
    /// The feed address handed to the format.
    public let feed: URL
    /// The page a person opens to see the status.
    public let statusPage: URL
    /// Real values a user could type as `match`, e.g. "JUPITER, JUWELS Booster".
    public let matchExamples: String

    public init(
        id: String, name: String, format: any FeedFormat, feed: String, statusPage: String, matchExamples: String
    ) {
        guard let feed = URL(string: feed), let statusPage = URL(string: statusPage) else {
            preconditionFailure("Site \(id) has an invalid URL")
        }
        self.id = id
        self.name = name
        self.format = format
        self.feed = feed
        self.statusPage = statusPage
        self.matchExamples = matchExamples
    }

    /// Every URL requested for this site.
    public var requests: [URL] { format.requests(for: feed) }

    /// Explains what the `match` patterns are compared against.
    public var matchHint: String { "Matched against \(format.matchTarget), e.g. \(matchExamples)." }
}

/// The sites HPCBar can read.
public struct Catalog: Sendable {
    public let sites: [Site]

    public init(sites: [Site]) {
        self.sites = sites
    }

    public func site(_ id: String?) -> Site? {
        guard let id else { return nil }
        return sites.first { $0.id == id }
    }

    /// To support a site whose format already exists, add one entry here. Keep the list sorted
    /// by name.
    public static let builtIn = Catalog(sites: [
        Site(
            id: "cineca", name: "CINECA", format: CinecaFormat(),
            feed: "https://www.hpc.cineca.it/wp-json/tribe/events/v1/events?per_page=50",
            statusPage: "https://www.hpc.cineca.it/user-support/maintenance-calendar/",
            matchExamples: "Leonardo, Pitagora"
        ),
        Site(
            id: "jsc", name: "JSC (Jülich)", format: JSCFormat(),
            feed: "https://status.jsc.fz-juelich.de/api/services/",
            statusPage: "https://status.jsc.fz-juelich.de/",
            matchExamples: "JUPITER, JUWELS Booster, $SCRATCH"
        ),
        Site(
            id: "naiss", name: "NAISS", format: NAISSFormat(),
            feed: "https://hpc.pages.naiss.se/user-documentation/flashnews/index.json",
            statusPage: "https://user.naiss.se/basics/system_status/",
            matchExamples: "Arrhenius, Dardel"
        ),
    ])
}
