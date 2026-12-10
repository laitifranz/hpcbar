import Foundation

/// The TACC system status feed (https://tap.tacc.utexas.edu/status/): per system, whether it
/// is online, whether its queues run, and whether it is in maintenance.
public struct TACCFormat: FeedFormat {
    public let summary = String(localized: "System health and maintenance")
    public let matchTarget = String(localized: "system names")
    public let emptyText = String(localized: "No system matches this cluster")

    public init() {}

    private struct System: Decodable {
        var display_name: String?
        var online: Bool?
        var reachable: Bool?
        var queues_down: Bool?
        var in_maintenance: Bool?
        // Always null when the fixture was saved; read only if it turns out to be a date.
        var next_maintenance: Lenient<String>?
    }

    public func parse(_ documents: [Data], for cluster: Cluster, now: Date) throws -> ClusterStatus {
        let systems = try JSONDecoder().decode([String: System].self, from: documents.document())
            .map { (name: $1.display_name ?? $0, system: $1) }
            .filter { cluster.matches($0.name) }
            .sorted { $0.name < $1.name }

        var services: [ServiceStatus] = []
        var maintenances: [Maintenance] = []
        for (name, system) in systems {
            if system.in_maintenance == true {
                // Maintenance is not a health level. The feed does not say when it began, so
                // the window is dated to the start of today, which stays the same all day.
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = .gmt
                let today = calendar.startOfDay(for: now)
                maintenances.append(Maintenance(title: "\(name) maintenance in progress", start: today))
            } else if system.online == false || system.reachable == false {
                services.append(ServiceStatus(name: name, health: .down))
            } else if system.queues_down == true {
                services.append(ServiceStatus(name: name, health: .major))
            } else if system.online == true {
                services.append(ServiceStatus(name: name, health: .ok))
            }
            if let next = system.next_maintenance?.value.flatMap(parseISODate), next > now {
                maintenances.append(Maintenance(title: "\(name) maintenance", start: next))
            }
        }
        return ClusterStatus(
            services: services, maintenances: maintenances.sorted { $0.start < $1.start }, fetchedAt: now)
    }
}
