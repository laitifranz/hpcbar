import Foundation

/// The NERSC status API (https://api.nersc.gov/api/v1.2): health per system and planned
/// outages, on two endpoints.
public struct NERSCFormat: FeedFormat {
    public let summary = String(localized: "System health and planned outages")
    public let matchTarget = String(localized: "system names")
    public let emptyText = String(localized: "No system matches this cluster")

    /// NERSC gives times without a zone; they are local to Berkeley.
    static let timeZone = TimeZone(identifier: "America/Los_Angeles") ?? .gmt

    public init() {}

    public func requests(for feed: URL) -> [URL] {
        [feed.appending(path: "status"), feed.appending(path: "status/outages/planned")]
    }

    private struct System: Decodable {
        var name: String
        var full_name: String?
        var status: String

        var displayName: String { full_name ?? name }
    }

    private struct Outage: Decodable {
        var name: String
        var start_at: String
        var end_at: String?
        var description: String?
    }

    public func parse(_ documents: [Data], for cluster: Cluster, now: Date) throws -> ClusterStatus {
        let decoder = JSONDecoder()
        let systems = try decoder.decode([System].self, from: documents.document(0))
            .filter { cluster.matches($0.displayName) }
        // Outages come grouped per system, as a list of lists.
        let outages = try decoder.decode([[Outage]].self, from: documents.document(1)).flatMap { $0 }
        let names = Dictionary(systems.map { ($0.name, $0.displayName) }, uniquingKeysWith: { first, _ in first })

        var seen: Set<String> = []
        let maintenances = outages.compactMap { outage -> Maintenance? in
            guard let system = names[outage.name], let start = parseLocalDate(outage.start_at, in: Self.timeZone)
            else { return nil }
            let end = outage.end_at.flatMap { parseLocalDate($0, in: Self.timeZone) }
            guard (end ?? start) > now else { return nil }
            return Maintenance(title: outage.description ?? "\(system) maintenance", start: start, end: end)
        }
        // One outage is often listed under several systems of the same cluster.
        .filter { seen.insert($0.id).inserted }
        return ClusterStatus(
            services: systems.compactMap { system in
                Health(keyword: system.status).map { ServiceStatus(name: system.displayName, health: $0) }
            },
            maintenances: maintenances.sorted { $0.start < $1.start },
            fetchedAt: now
        )
    }
}
