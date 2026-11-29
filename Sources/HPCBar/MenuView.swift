import AppKit
import HPCBarCore
import SwiftUI

struct MenuView: View {
    let store: StatusStore
    /// The tallest the list of clusters may grow before it scrolls.
    var maxListHeight = MenuView.listHeight(fitting: NSScreen.main)
    let openSettings: () -> Void
    /// The height the clusters need, measured so the popover is no taller than its content.
    @State private var listHeight: CGFloat = 0

    /// Room for the list on `screen`, leaving space for the footer and the popover's own margins.
    static func listHeight(fitting screen: NSScreen?) -> CGFloat {
        max(200, (screen?.visibleFrame.height ?? 800) - 110)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // With many clusters the list scrolls and the footer stays in reach.
            ScrollView {
                clusterList
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.height
                    } action: {
                        listHeight = $0
                    }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(listHeight, maxListHeight))
            Divider()
            footer
        }
        .padding(14)
        .frame(width: 340)
    }

    private var clusterList: some View {
        VStack(alignment: .leading, spacing: 12) {
            if store.isPaused {
                HStack {
                    Label(pausedText, systemImage: "pause.circle.fill")
                        .font(.callout)
                    Spacer()
                    Button("Resume") { Task { await store.resume() } }
                        .controlSize(.small)
                }
                .padding(10)
                .background(.orange.opacity(0.18), in: .rect(cornerRadius: 8))
            }
            if let error = store.configError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .font(.callout)
            }
            if store.visibleClusters.isEmpty {
                Text(
                    store.clusters.isEmpty
                        ? "No clusters yet. Add one in Settings." : "All clusters are hidden. Show one in Settings."
                )
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            ForEach(store.visibleClusters) { cluster in
                ClusterCard(
                    cluster: cluster,
                    status: store.statuses[cluster.name],
                    certificate: store.certificates[cluster.name],
                    emptyText: store.site(for: cluster)?.format.emptyText,
                    feedError: store.feedError(for: cluster),
                    jobs: store.jobs[cluster.name],
                    jobNote: store.jobNotes[cluster.name],
                    listedJobs: store.preferences.jobs.listedJobs,
                    showServices: store.preferences.showServices,
                    now: store.now
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var pausedText: String {
        guard let until = store.preferences.pausedUntil, until != .distantFuture else { return "Updates paused" }
        return "Updates paused until \(until.formatted(date: .omitted, time: .shortened))"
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
                Task {
                    await store.refresh(manual: true)
                    await store.refreshJobs(manual: true)
                }
            }
            .disabled(store.isPaused || store.isRefreshing || store.isRefreshingJobs)
            .help(
                "Each feed and each login node is contacted at most once every \(duration(seconds: store.preferences.manualRefreshSeconds))"
            )

            Menu("More", systemImage: "ellipsis.circle") {
                if store.isPaused {
                    Button("Resume Updates") { Task { await store.resume() } }
                } else {
                    Menu("Pause Updates") {
                        Button("For 1 Hour") { store.pause(until: .now.addingTimeInterval(3600)) }
                        Button("For 8 Hours") { store.pause(until: .now.addingTimeInterval(8 * 3600)) }
                        Button("Until I Resume") { store.pause(until: nil) }
                    }
                }
                Divider()
                Button("Settings…", action: openSettings)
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
    /// What to say when the feed has nothing for this cluster. Nil for a cluster without a feed.
    let emptyText: String?
    let feedError: String?
    let jobs: JobSnapshot?
    let jobNote: String?
    let listedJobs: Int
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
            } else if feedError == nil, emptyText != nil {
                Text("Waiting for first update…").font(.callout).foregroundStyle(.secondary)
            }

            if let feedError {
                Label("Feed unavailable: \(feedError)", systemImage: "wifi.exclamationmark")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if cluster.sshHost != nil {
                jobsSection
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
            Text(emptyText ?? "").font(.callout).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var jobsSection: some View {
        if let jobs {
            Label(jobsSummary(jobs), systemImage: "square.stack.3d.up")
                .font(.callout)
            ForEach(jobs.jobs.prefix(listedJobs)) { job in
                HStack(spacing: 8) {
                    Text(job.name).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(jobDetail(job)).foregroundStyle(.secondary).lineLimit(1)
                }
                .font(.caption)
                .padding(.leading, 26)
                .help("\(job.id) · \(job.partition) · \(job.state.capitalized)")
            }
            if jobs.jobs.count > listedJobs {
                Text("and \(jobs.jobs.count - listedJobs) more")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 26)
            }
        }
        if let jobNote {
            Label(jobNote, systemImage: "bolt.horizontal.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else if jobs == nil {
            Label("Jobs not loaded yet", systemImage: "square.stack.3d.up")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private func jobsSummary(_ jobs: JobSnapshot) -> String {
        let counts = jobs.jobs.isEmpty ? "No jobs" : "\(jobs.running) running, \(jobs.pending) pending"
        return "\(counts) · \(relative(jobs.fetchedAt, to: now))"
    }

    private func jobDetail(_ job: Job) -> String {
        if job.isRunning {
            guard let end = job.end else { return "Running" }
            return end > now ? "ends \(relative(end, to: now))" : "ending"
        }
        if job.isPending {
            if let start = job.start, start > now { return "starts \(relative(start, to: now))" }
            return job.reason.map { "Pending (\($0))" } ?? "Pending"
        }
        return job.state.capitalized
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

/// "30 seconds", "2 minutes", "1 hour".
func duration(seconds: Int) -> String {
    Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
}
