import Foundation

/// A cluster HPCBar already knows how to watch, so the user can switch it on instead of
/// typing its details.
public struct KnownCluster: Sendable, Identifiable, ExpressibleByStringLiteral {
    public let name: String
    /// The `match` patterns that select this cluster's lines from its site's feed.
    public let match: [String]
    public var id: String { name }

    /// With no `match`, the cluster is matched by its own name.
    public init(_ name: String, match: [String]? = nil) {
        self.name = name
        self.match = match ?? [name]
    }

    public init(stringLiteral value: String) {
        self.init(value)
    }
}

/// A place that publishes status for one or more clusters: a format plus where to find it.
public struct Site: Sendable, Identifiable {
    /// Stored in the user's `clusters.json` and used as the cache key. Short and lowercase.
    public let id: String
    /// The site's name as its users say it.
    public let name: String
    public let country: String
    public let format: any FeedFormat
    /// The feed address handed to the format.
    public let feed: URL
    /// The page a person opens to see the status.
    public let statusPage: URL
    /// The clusters at this site that can be switched on without setup. Each must match
    /// something in the site's fixture.
    public let clusters: [KnownCluster]

    public init(
        id: String, name: String, country: String, format: any FeedFormat, feed: String, statusPage: String,
        clusters: [KnownCluster]
    ) {
        guard let feed = URL(string: feed), let statusPage = URL(string: statusPage) else {
            preconditionFailure("Site \(id) has an invalid URL")
        }
        self.id = id
        self.name = name
        self.country = country
        self.format = format
        self.feed = feed
        self.statusPage = statusPage
        self.clusters = clusters
    }

    /// Every URL requested for this site.
    public var requests: [URL] { format.requests(for: feed) }

    /// Explains what the `match` patterns are compared against.
    public var matchHint: String {
        let examples = clusters.flatMap(\.match).prefix(3).joined(separator: ", ")
        return "Matched against \(format.matchTarget), e.g. \(examples)."
    }

    /// The user's entry for one of this site's known clusters.
    public func cluster(_ known: KnownCluster) -> Cluster {
        Cluster(name: known.name, site: id, match: known.match, statusPage: statusPage)
    }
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

    /// The clusters shown on first launch; every other known cluster is switched on in
    /// Settings → Clusters.
    public func clusters(named names: [String]) -> [Cluster] {
        names.compactMap { name in
            for site in sites {
                if let known = site.clusters.first(where: { $0.name == name }) { return site.cluster(known) }
            }
            return nil
        }
    }

    /// To support a site whose format already exists, add one entry here. Keep the list sorted
    /// by name, and save one real response per request as `Fixtures/<id>.json` (or
    /// `<id>-1.json`, `<id>-2.json`, … for a format with several requests).
    public static let builtIn = Catalog(sites: [
        Site(
            id: "cineca", name: "CINECA", country: "Italy", format: CinecaFormat(),
            feed: "https://www.hpc.cineca.it/wp-json/tribe/events/v1/events?per_page=50",
            statusPage: "https://www.hpc.cineca.it/user-support/maintenance-calendar/",
            clusters: ["Leonardo", "Pitagora", "Galileo100"]
        ),
        Site(
            id: "gwdg", name: "GWDG", country: "Germany", format: StatuspalFormat(),
            feed: "https://statuspal.eu/api/v2/status_pages/gwdg/summary",
            statusPage: "https://status.gwdg.de/",
            clusters: ["Emmy", "Grete"]
        ),
        Site(
            id: "jsc", name: "JSC (Jülich)", country: "Germany", format: JSCFormat(),
            feed: "https://status.jsc.fz-juelich.de/api/services/",
            statusPage: "https://status.jsc.fz-juelich.de/",
            clusters: ["JUPITER", "JUWELS", "JURECA", "JUSUF"]
        ),
        Site(
            id: "lumi", name: "LUMI", country: "Finland", format: LUMIFormat(),
            feed: "https://status.lumi.csc.fi/api",
            statusPage: "https://status.lumi.csc.fi/",
            // The partitions most jobs run on, and the way in. LUMI-D, the cloud and the
            // quantum computers can be added to `match` by whoever uses them.
            clusters: [KnownCluster("LUMI", match: ["LUMI-C", "LUMI-G", "Login Nodes"])]
        ),
        Site(
            id: "naiss", name: "NAISS", country: "Sweden", format: NAISSFormat(),
            feed: "https://hpc.pages.naiss.se/user-documentation/flashnews/index.json",
            statusPage: "https://user.naiss.se/basics/system_status/",
            clusters: ["Arrhenius", "Dardel"]
        ),
        Site(
            id: "nersc", name: "NERSC", country: "United States", format: NERSCFormat(),
            feed: "https://api.nersc.gov/api/v1.2",
            statusPage: "https://www.nersc.gov/users/status",
            clusters: ["Perlmutter"]
        ),
        Site(
            id: "nesi", name: "NeSI", country: "New Zealand", format: StatuspageFormat(),
            feed: "https://status.nesi.org.nz",
            statusPage: "https://status.nesi.org.nz/",
            clusters: [KnownCluster("Mahuika", match: ["Mahuika", "HPC Jobs", "on HPC", "HPC Storage"])]
        ),
        Site(
            id: "olcf", name: "OLCF (Oak Ridge)", country: "United States", format: OLCFFormat(),
            feed: "https://s3m.olcf.ornl.gov/olcf/v1alpha/status",
            statusPage: "https://www.olcf.ornl.gov/for-users/center-status/",
            clusters: ["Frontier"]
        ),
        Site(
            id: "pawsey", name: "Pawsey", country: "Australia", format: StatuspageFormat(),
            feed: "https://status.pawsey.org.au",
            statusPage: "https://status.pawsey.org.au/",
            clusters: ["Setonix"]
        ),
        Site(
            id: "sigma2", name: "Sigma2 / NRIS", country: "Norway", format: StatuspalFormat(),
            feed: "https://statuspal.eu/api/v2/status_pages/sigma2-nris/summary",
            statusPage: "https://opslog.sigma2.no/",
            clusters: ["Betzy", "Saga", "Olivia"]
        ),
        Site(
            id: "tacc", name: "TACC", country: "United States", format: TACCFormat(),
            feed: "https://tap.tacc.utexas.edu/status/",
            statusPage: "https://tacc.utexas.edu/portal/system-status",
            clusters: ["Stampede3", "Vista", "Lonestar6"]
        ),
    ])
}
