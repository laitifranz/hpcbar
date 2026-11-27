import AppKit
import HPCBarCore
import SwiftUI

struct MenuView: View {
    let store: StatusStore
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let error = store.configError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .font(.callout)
            }
            if store.clusters.isEmpty {
                Text("No clusters yet. Add one in Settings.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            ForEach(store.clusters) { cluster in
                ClusterCard(
                    cluster: cluster,
                    status: store.statuses[cluster.name],
                    certificate: store.certificates[cluster.name],
                    feedError: store.errors[cluster.source],
                    showServices: store.preferences.showServices,
                    now: store.now
                )
            }
            Divider()
            footer
        }
        .padding(14)
        .frame(width: 340)
        .task { await store.refresh(manual: false) }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Group {
                if let updated = store.oldestUpdate {
                    Text("Updated \(relative(updated, to: store.now))")
                } else {
                    Text("Not updated yet")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            Spacer()

            Button("Refresh", systemImage: "arrow.clockwise") {
                Task { await store.refresh(manual: true) }
            }
            .disabled(store.isRefreshing)
            .help("Each feed is requested at most once every \(Int(store.policy.manualMinimum / 60)) minutes")

            Menu("More", systemImage: "ellipsis.circle") {
                Button("Settings…") {
                    openSettings()
                    // A menu bar app is not active by default, so bring the window forward.
                    NSApplication.shared.activate(ignoringOtherApps: true)
                }
                .keyboardShortcut(",")
                Divider()
                Button("Quit HPCBar") { NSApplication.shared.terminate(nil) }
                    .keyboardShortcut("q")
            }
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
    }
}

private struct ClusterCard: View {
    let cluster: Cluster
    let status: ClusterStatus?
    let certificate: CertificateValidity?
    let feedError: String?
    let showServices: Bool
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                HealthDot(health: status?.health)
                Text(cluster.name).font(.headline)
                Spacer()
                if let health = status?.health {
                    Text(health.label).font(.callout).foregroundStyle(.secondary)
                }
                if let page = cluster.statusPage {
                    Link(destination: page) {
                        Label("Open status page", systemImage: "arrow.up.right.square")
                            .labelStyle(.iconOnly)
                    }
                    .help("Open status page")
                }
            }

            if let status {
                details(status)
            } else if feedError == nil {
                Text("Waiting for first update…").font(.callout).foregroundStyle(.secondary)
            }

            if let feedError {
                Label("Feed unavailable: \(feedError)", systemImage: "wifi.exclamationmark")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if cluster.certificate != nil {
                certificateRow
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
    }

    @ViewBuilder
    private func details(_ status: ClusterStatus) -> some View {
        if showServices, status.services.count > 1 {
            ForEach(status.services) { service in
                HStack(spacing: 8) {
                    HealthDot(health: service.health).scaleEffect(0.7)
                    Text(service.name)
                    Spacer()
                    Text(service.health.label).foregroundStyle(.secondary)
                }
                .font(.callout)
            }
        }
        ForEach(status.maintenances) { maintenance in
            Label(maintenanceText(maintenance), systemImage: "wrench.and.screwdriver")
                .font(.callout)
                .help(maintenance.title)
        }
        ForEach(status.news) { item in
            Label {
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title).lineLimit(2)
                    Text(relative(item.date, to: now)).font(.caption).foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "megaphone")
            }
            .font(.callout)
            .help(item.body)
        }
        if status.services.isEmpty, status.maintenances.isEmpty, status.news.isEmpty {
            Text(emptyText).font(.callout).foregroundStyle(.secondary)
        }
    }

    private var emptyText: String {
        switch cluster.source {
        case .jsc: "No service matches this cluster"
        case .naiss: "No recent announcements"
        case .cineca: "No maintenance scheduled"
        }
    }

    private func maintenanceText(_ maintenance: Maintenance) -> String {
        if maintenance.start <= now {
            guard let end = maintenance.end else { return "Maintenance in progress" }
            return "Maintenance in progress until \(end.formatted(date: .omitted, time: .shortened))"
        }
        let day = maintenance.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
        return "Maintenance \(day) · \(relative(maintenance.start, to: now))"
    }

    @ViewBuilder
    private var certificateRow: some View {
        switch certificate {
        case .forever:
            Label("Certificate does not expire", systemImage: "key").font(.callout)
        case .until(let expiry) where expiry > now:
            Label("Certificate expires \(relative(expiry, to: now))", systemImage: "key")
                .font(.callout)
                .foregroundStyle(expiry.timeIntervalSince(now) < 3600 ? .orange : .primary)
        case .until:
            Label("Certificate expired", systemImage: "key.slash").font(.callout).foregroundStyle(.red)
        case nil:
            Label("Certificate not found", systemImage: "key.slash").font(.callout).foregroundStyle(.secondary)
        }
    }
}

private struct HealthDot: View {
    let health: Health?

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 10, height: 10)
            .accessibilityLabel(health?.label ?? "No health information")
    }

    private var color: Color {
        switch health {
        case .ok: .green
        case .degraded: .yellow
        case .major: .orange
        case .down: .red
        case nil: .gray.opacity(0.5)
        }
    }
}

/// "in 9 days", "8 minutes ago".
private func relative(_ date: Date, to now: Date) -> String {
    if abs(date.timeIntervalSince(now)) < 60 { return "just now" }
    let formatter = RelativeDateTimeFormatter()
    formatter.unitsStyle = .full
    return formatter.localizedString(for: date, relativeTo: now)
}
