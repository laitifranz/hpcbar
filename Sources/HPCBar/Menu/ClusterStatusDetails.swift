import HPCBarCore
import SwiftUI

/// The rows of a card that come from the status feed: services, maintenance and news.
struct ClusterStatusDetails: View {
    let status: ClusterStatus
    let showServices: Bool
    let isOutdated: Bool
    /// What to say when the feed has nothing for this cluster.
    let emptyText: String?
    let now: Date

    var body: some View {
        if showServices, status.services.count > 1 {
            ForEach(status.services) { service in
                HStack(spacing: 8) {
                    HealthDot(health: service.health, isOutdated: isOutdated).scaleEffect(0.7)
                    Text(service.name)
                    Spacer()
                    Text(service.health.label).foregroundStyle(.secondary)
                }
                .font(.callout)
            }
        }
        ForEach(status.maintenances) { maintenance in
            Label {
                VStack(alignment: .leading, spacing: 1) {
                    Text(Phrases.maintenance(maintenance, now: now))
                    Text(maintenance.title).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    if let details = maintenance.details {
                        Text(details).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                    }
                }
            } icon: {
                Image(systemName: "wrench.and.screwdriver")
            }
            .font(.callout)
            .help(Phrases.maintenanceHelp(maintenance))
        }
        ForEach(status.news) { item in
            Label {
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title).lineLimit(2)
                    Text(Phrases.relative(item.date, to: now)).font(.caption).foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "megaphone")
            }
            .font(.callout)
            .help(item.body)
        }
        if status.services.isEmpty, status.maintenances.isEmpty, status.news.isEmpty {
            Text(emptyText ?? "").font(.callout).foregroundStyle(.secondary)
        }
    }
}
