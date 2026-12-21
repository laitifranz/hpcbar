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
    /// The organisation the site belongs to when that is larger than the site, as with a
    /// consortium that publishes one feed per system. Sites of one group are listed together.
    public let group: String?
    public let country: String
    public let format: any FeedFormat
    /// The feed address handed to the format.
    public let feed: URL
    /// Every URL of a second feed that tells the same in another format, requested when the
    /// feed cannot be read. Empty for a site without one.
    public let fallbackRequests: [URL]
    /// Every URL of a feed that can announce maintenance the site's own feed misses, requested
    /// after the site's feed or fallback was read. Empty for a site without one.
    public let supplementRequests: [URL]
    /// The page a person opens to see the status.
    public let statusPage: URL
    /// The clusters at this site that can be switched on without setup. Each must match
    /// something in the site's fixture.
    public let clusters: [KnownCluster]

    public init(
        id: String, name: String, group: String? = nil, country: String, format: any FeedFormat, feed: String,
        fallback: (format: any FeedFormat, feed: String)? = nil,
        supplement: (format: any FeedFormat, feed: String)? = nil, statusPage: String, clusters: [KnownCluster]
    ) {
        guard let feed = URL(string: feed), let statusPage = URL(string: statusPage) else {
            preconditionFailure("Site \(id) has an invalid URL")
        }
        self.id = id
        self.name = name
        self.group = group
        self.country = country
        var own = format
        if let fallback {
            guard let fallbackFeed = URL(string: fallback.feed) else {
                preconditionFailure("Site \(id) has an invalid fallback URL")
            }
            own = FallbackFormat(primary: format, fallback: fallback.format)
            fallbackRequests = fallback.format.requests(for: fallbackFeed)
        } else {
            fallbackRequests = []
        }
        if let supplement {
            guard let supplementFeed = URL(string: supplement.feed) else {
                preconditionFailure("Site \(id) has an invalid supplement URL")
            }
            supplementRequests = supplement.format.requests(for: supplementFeed)
            self.format = SupplementedFormat(
                primary: own, supplement: supplement.format, supplementCount: supplementRequests.count)
        } else {
            self.format = own
            supplementRequests = []
        }
        self.feed = feed
        self.statusPage = statusPage
        self.clusters = clusters
    }

    /// Every URL requested for this site's own feed.
    public var requests: [URL] { format.requests(for: feed) }

    /// Explains what the `match` patterns are compared against.
    public var matchHint: String {
        let examples = clusters.flatMap(\.match).prefix(3).joined(separator: ", ")
        guard !examples.isEmpty else {
            return String(localized: "Matched against \(format.matchTarget). Empty shows everything.")
        }
        return String(localized: "Matched against \(format.matchTarget), e.g. \(examples).")
    }

    /// The user's entry for one of this site's known clusters.
    public func cluster(_ known: KnownCluster) -> Cluster {
        Cluster(name: known.name, site: id, match: known.match, statusPage: statusPage)
    }
}

extension Site {
    /// The maintenance the EuroHPC allocations portal announces for the systems it allocates. It is
    /// a site of its own and a supplement of the sites whose systems it lists, which request it once
    /// between them.
    static let euroHPCFeed =
        "https://allocations.my-eurohpc.eu/api/public-maintenance-announcements/?state=Scheduled&state=In%20progress&page_size=300"

    /// One system of the Digital Research Alliance of Canada. Its feed holds nothing but its
    /// own incidents, so the cluster has no patterns and shows them all.
    static func alliance(_ system: String) -> Site {
        Site(
            id: system.lowercased(), name: "Alliance Canada (\(system))", group: "Alliance Canada",
            country: "Canada", format: AllianceFormat(),
            feed: "https://status.alliancecan.ca/system/\(system)/all.rss",
            statusPage: "https://status.alliancecan.ca/system/\(system)",
            clusters: [KnownCluster(system, match: [])]
        )
    }
}

/// Sites listed under one heading: the sites of a group, or a single site without one.
public struct SiteGroup: Sendable, Identifiable {
    public let name: String
    /// In English, as the catalog writes it.
    public let country: String
    public let sites: [Site]
    public var id: String { name }

    /// The country in the user's language, or as the catalog writes it when there is no
    /// translation: a new site needs none to be listed.
    public var countryName: String { String(localized: String.LocalizationValue(country), table: "Countries") }
}

/// The sites HPCBar can read.
public struct Catalog: Sendable {
    public let sites: [Site]

    /// The sites as they are listed for a person, those of one group together.
    public var groups: [SiteGroup] {
        var order: [String] = []
        var members: [String: [Site]] = [:]
        for site in sites {
            let name = site.group ?? site.name
            if members[name] == nil { order.append(name) }
            members[name, default: []].append(site)
        }
        return order.map { SiteGroup(name: $0, country: members[$0]?.first?.country ?? "", sites: members[$0] ?? []) }
    }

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

    /// To support a site whose format already exists, add one entry here, at its place by name.
    /// The list is by name except that GWDG is before CSCS. Its order can show in the app, so
    /// do not move the sites already here. Save one real response per request as
    /// `Fixtures/<id>.json`, or `<id>.xml` for an RSS or Atom feed (`<id>-1.json`,
    /// `<id>-2.json`, … for a format with several requests).
    public static let builtIn = Catalog(sites: [
        Site(
            id: "access", name: "ACCESS", country: "United States", format: ACCESSFormat(),
            feed: "https://operations-api.access-ci.org/wh2/news/v1/affiliation/access-ci.org/current_outages/",
            statusPage: "https://operations.access-ci.org/infrastructure_news",
            // Patterns are the start of the resource IDs, e.g. "bridges2-gpu.psc.access-ci.org".
            // Delta's end in "." and "-" so that they do not select another machine whose
            // name begins with "delta". Stampede3 is at TACC, which also reports its health.
            clusters: [
                "Anvil", KnownCluster("Bridges-2", match: ["bridges2"]),
                KnownCluster("Delta", match: ["delta.", "delta-"]), "Expanse", "Jetstream2", "Ookami",
            ]
        ),
        .alliance("Fir"), .alliance("Killarney"), .alliance("Narval"), .alliance("Nibi"), .alliance("Rorqual"),
        .alliance("tamIA"), .alliance("Trillium"), .alliance("Vulcan"),
        Site(
            id: "chtc", name: "CHTC (UW–Madison)", country: "United States", format: StatuspageFormat(),
            feed: "https://status.chtc.wisc.edu",
            statusPage: "https://status.chtc.wisc.edu/",
            clusters: [
                KnownCluster("CHTC HTC", match: ["High Throughput Computing (HTC) System", "CHTC Pool"]),
                KnownCluster("CHTC HPC", match: ["High Performance Computing (HPC) System", "Cluster Nodes and Jobs"]),
                KnownCluster("Tiger", match: ["Tiger Cluster"]),
            ]
        ),
        Site(
            id: "cineca", name: "CINECA", country: "Italy", format: CinecaFormat(),
            feed: "https://www.hpc.cineca.it/wp-json/tribe/events/v1/events?per_page=50",
            // The same calendar as a file, for when the API does not answer.
            fallback: (ICalendarFormat(), "https://www.hpc.cineca.it/maintenance/?ical=1"),
            // The calendar can miss what is announced at short notice, such as a suspension of access.
            supplement: (WaldurFormat(), Site.euroHPCFeed),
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
            id: "cscs", name: "CSCS", country: "Switzerland", format: OneUptimeFormat(),
            feed: "https://status.cscs.ch/rss",
            statusPage: "https://status.cscs.ch/",
            // Titles name the cluster, or the file system when storage has a problem. Capstor
            // holds data of the first four; Iopsstor is the scratch of the three GPU clusters,
            // and Bristen mounts it too. Nothing in the feed says that Bristen uses Capstor.
            clusters: [
                KnownCluster("Daint", match: ["Daint", "Capstor", "Iopsstor"]),
                KnownCluster("Clariden", match: ["Clariden", "Capstor", "Iopsstor"]),
                KnownCluster("Säntis", match: ["Säntis", "Santis", "Capstor", "Iopsstor"]),
                KnownCluster("Eiger", match: ["Eiger", "Capstor"]),
                KnownCluster("Bristen", match: ["Bristen", "Iopsstor"]),
            ]
        ),
        Site(
            id: "eurohpc", name: "EuroHPC", country: "Europe", format: WaldurFormat(), feed: Site.euroHPCFeed,
            statusPage: "https://allocations.my-eurohpc.eu/",
            // Only systems no other site covers. The portal names a system's partitions, e.g.
            // "Deucalion GPU", which the system's name matches.
            clusters: ["Deucalion"]
        ),
        Site(
            id: "fasrc", name: "Harvard FASRC", country: "United States", format: InstatusFormat(),
            feed: "https://status.rc.fas.harvard.edu/api/v2/summary.json",
            statusPage: "https://status.rc.fas.harvard.edu/",
            // The page has one health for all of FASRC and no components, so Cannon watches
            // the whole page, selected by its name.
            clusters: [KnownCluster("Cannon", match: ["FAS Research Computing"])]
        ),
        Site(
            id: "jsc", name: "JSC (Jülich)", country: "Germany", format: JSCFormat(),
            feed: "https://status.jsc.fz-juelich.de/api/services/",
            supplement: (WaldurFormat(), Site.euroHPCFeed),
            statusPage: "https://status.jsc.fz-juelich.de/",
            clusters: ["JUPITER", "JUWELS", "JURECA", "JUSUF"]
        ),
        Site(
            id: "lumi", name: "LUMI", country: "Finland", format: LUMIFormat(),
            feed: "https://status.lumi.csc.fi/api",
            supplement: (WaldurFormat(), Site.euroHPCFeed),
            statusPage: "https://status.lumi.csc.fi/",
            // The partitions most jobs run on, and the way in. LUMI-D, the cloud and the
            // quantum computers can be added to `match` by whoever uses them.
            clusters: [KnownCluster("LUMI", match: ["LUMI-C", "LUMI-G", "Login Nodes"])]
        ),
        Site(
            id: "naiss", name: "NAISS", country: "Sweden", format: NAISSFormat(),
            feed: "https://hpc.pages.naiss.se/user-documentation/flashnews/index.json",
            supplement: (WaldurFormat(), Site.euroHPCFeed),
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
        Site(
            id: "ucdavis", name: "UC Davis HPC", country: "United States", format: StatuspageFormat(),
            feed: "https://status.hpc.ucdavis.edu",
            statusPage: "https://status.hpc.ucdavis.edu/",
            // The clusters share one login and one scheduler component.
            clusters: ["Farm", "Hive", "Franklin"].map {
                KnownCluster($0, match: ["Cluster: \($0)", "Login Node", "Scheduler (Slurm)"])
            }
        ),
    ])
}
