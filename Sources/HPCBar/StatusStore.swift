import Foundation
import HPCBarCore
import Observation

/// Single owner of all state and all network access. Views only read from it
/// and ask it to refresh; `RefreshPolicy` decides whether a request happens.
@MainActor @Observable
final class StatusStore {
    private(set) var clusters: [Cluster] = []
    private(set) var statuses: [String: ClusterStatus] = [:]
    private(set) var certificates: [String: CertificateValidity] = [:]
    private(set) var errors: [Source: String] = [:]
    private(set) var configError: String?
    private(set) var isRefreshing = false
    /// Advanced on every tick so relative times in the menu stay current.
    private(set) var now = Date.now

    let storage = Storage()
    let policy = RefreshPolicy()
    private let client = FeedClient()
    private let notifier = Notifier()
    private var lastAttempt: [Source: Date] = [:]
    private var failures: [Source: Int] = [:]
    private var loop: Task<Void, Never>?

    init() {
        loadConfig()
        let cache = storage.loadCache()
        statuses = cache.statuses
        for (key, date) in cache.lastAttempt {
            if let source = Source(rawValue: key) { lastAttempt[source] = date }
        }
    }

    /// Starts the background loop. It wakes about once a minute, but each feed
    /// is only requested when the policy allows it (every 15 minutes by default).
    func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh(manual: false)
                try? await Task.sleep(for: .seconds(60 + Double.random(in: 0..<30)))
            }
        }
    }

    func reloadConfig() async {
        loadConfig()
        await refresh(manual: true)
    }

    func refresh(manual: Bool) async {
        now = .now
        await refreshCertificates()
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        var fetchedAny = false
        for source in Set(clusters.map(\.source)) {
            let allowed = policy.shouldFetch(
                lastAttempt: lastAttempt[source], failures: failures[source, default: 0], manual: manual, now: now
            )
            guard allowed else { continue }
            lastAttempt[source] = now
            fetchedAny = true
            do {
                // One request per feed, however many clusters share it.
                let data = try await client.data(for: source)
                for cluster in clusters where cluster.source == source {
                    let status = try source.provider.parse(data, for: cluster, now: now)
                    notifier.statusChanged(for: cluster, from: statuses[cluster.name], to: status)
                    statuses[cluster.name] = status
                }
                failures[source] = 0
                errors[source] = nil
            } catch {
                failures[source, default: 0] += 1
                errors[source] = error.localizedDescription
            }
        }
        if fetchedAny { saveCache() }
    }

    /// Worst health across all clusters, for the menu bar icon.
    var overallHealth: Health? {
        clusters.compactMap { statuses[$0.name]?.health }.max()
    }

    /// Fetch time of the stalest cluster shown.
    var oldestUpdate: Date? {
        clusters.compactMap { statuses[$0.name]?.fetchedAt }.min()
    }

    private func loadConfig() {
        do {
            clusters = try storage.loadClusters()
            configError = nil
        } catch {
            configError = "clusters.json could not be read: \(error.localizedDescription)"
        }
    }

    private func saveCache() {
        var cache = Cache()
        cache.statuses = statuses.filter { name, _ in clusters.contains { $0.name == name } }
        for (source, date) in lastAttempt { cache.lastAttempt[source.rawValue] = date }
        try? storage.saveCache(cache)
    }

    /// Local only: runs `ssh-keygen -L` on the configured certificate files.
    private func refreshCertificates() async {
        let paths = clusters.compactMap { cluster in cluster.certificate.map { (cluster.name, $0) } }
        guard !paths.isEmpty else {
            certificates = [:]
            return
        }
        certificates = await Task.detached {
            var result: [String: CertificateValidity] = [:]
            for (name, path) in paths {
                result[name] = CertificateInspector.validity(ofCertificateAt: path)
            }
            return result
        }.value
        notifier.certificatesChecked(certificates, now: now)
    }
}
