import Foundation

/// The JSC status API (https://status.jsc.fz-juelich.de): health per service and the next
/// maintenance of each.
public struct JSCFormat: FeedFormat {
    public let summary = String(localized: "Service health and next maintenance")
    public let matchTarget = String(localized: "service names")
    public let emptyText = String(localized: "No service matches this cluster")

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

    public func parse(_ documents: [Data], for cluster: Cluster, now: Date) throws -> ClusterStatus {
        let services = try JSONDecoder().decode([Service].self, from: documents.document())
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
