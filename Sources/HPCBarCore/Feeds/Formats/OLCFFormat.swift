import Foundation

/// The OLCF status API (https://s3m.olcf.ornl.gov): health per resource.
///
/// The feed also carries `upcomingDowntimes`, which was empty for every resource when the
/// fixture was saved. It is not read until a real entry shows what one looks like.
public struct OLCFFormat: FeedFormat {
    public let summary = String(localized: "System health")
    public let matchTarget = String(localized: "resource names")
    public let emptyText = String(localized: "No resource matches this cluster")

    public init() {}

    private struct Response: Decodable {
        struct Resource: Decodable {
            var name: String
            var status: String
        }

        var resources: [Resource]
    }

    public func parse(_ documents: [Data], for cluster: Cluster, now: Date) throws -> ClusterStatus {
        let services = try JSONDecoder().decode(Response.self, from: documents.document()).resources
            .filter { cluster.matches($0.name) }
            .compactMap { resource in
                // The feed writes names in lower case: "frontier".
                Health(keyword: resource.status).map {
                    ServiceStatus(name: resource.name.prefix(1).uppercased() + resource.name.dropFirst(), health: $0)
                }
            }
        return ClusterStatus(services: services.sorted { $0.name < $1.name }, fetchedAt: now)
    }
}
