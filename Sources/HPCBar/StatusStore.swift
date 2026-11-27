import Foundation
import HPCBarCore
import SwiftUI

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

    var preferences: Preferences {
        didSet {
            guard preferences != oldValue else { return }
            try? storage.savePreferences(preferences)
        }
    }

    let storage: Storage
    let notifier: Notifier
    /// Downloads one feed. Injected so tests can count requests without a network.
    private let fetch: @Sendable (Source) async throws -> Data
    private var lastAttempt: [Source: Date] = [:]
    private var failures: [Source: Int] = [:]
    /// Last response of each feed, kept in memory so that editing clusters
    /// re-parses it instead of causing a new request.
    private var lastData: [Source: Data] = [:]
    private var loop: Task<Void, Never>?

    init(
        storage: Storage = Storage(),
        notifier: Notifier = Notifier(),
        fetch: (@Sendable (Source) async throws -> Data)? = nil
    ) {
        self.storage = storage
        self.notifier = notifier
        let client = FeedClient()
        self.fetch = fetch ?? { try await client.data(for: $0) }
        preferences = storage.loadPreferences()
        loadConfig()
        let cache = storage.loadCache()
        statuses = cache.statuses
        for (key, date) in cache.lastAttempt {
            if let source = Source(rawValue: key) { lastAttempt[source] = date }
        }
    }

    var policy: RefreshPolicy { preferences.refreshPolicy }

    /// The clusters the user has not hidden. Only these are shown, fetched and notified about.
    var visibleClusters: [Cluster] { clusters.filter(\.isEnabled) }

    /// Starts the background loop. It wakes about once a minute, but each feed
    /// is only requested when the policy allows it.
    func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            if self?.preferences.notifications.enabled == true {
                await self?.notifier.requestPermission()
            }
            while !Task.isCancelled {
                await self?.refresh(manual: false)
                try? await Task.sleep(for: .seconds(60 + Double.random(in: 0..<30)))
            }
        }
    }

    func refresh(manual: Bool) async {
        await refresh(manual: manual, only: nil)
    }

    private func refresh(manual: Bool, only: Set<Source>?) async {
        now = .now
        await refreshCertificates()
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        var fetchedAny = false
        for source in Set(visibleClusters.map(\.source)) where only?.contains(source) ?? true {
            let allowed = policy.shouldFetch(
                lastAttempt: lastAttempt[source], failures: failures[source, default: 0], manual: manual, now: now
            )
            guard allowed else { continue }
            lastAttempt[source] = now
            fetchedAny = true
            do {
                // One request per feed, however many clusters share it.
                let data = try await fetch(source)
                try apply(data, from: source, notify: true)
                lastData[source] = data
                failures[source] = 0
                errors[source] = nil
            } catch {
                failures[source, default: 0] += 1
                errors[source] = error.localizedDescription
            }
        }
        if fetchedAny { saveCache() }
    }

    private func apply(_ data: Data, from source: Source, notify: Bool) throws {
        for cluster in visibleClusters where cluster.source == source {
            let status = try source.provider.parse(data, for: cluster, now: now)
            if notify {
                let events = StatusDiff.events(for: cluster, from: statuses[cluster.name], to: status)
                notifier.deliver(events, preferences: preferences.notifications)
            }
            statuses[cluster.name] = status
        }
    }

    /// Worst health across all clusters, for the menu bar icon.
    var overallHealth: Health? {
        visibleClusters.compactMap { statuses[$0.name]?.health }.max()
    }

    /// Fetch time of the stalest cluster shown.
    var oldestUpdate: Date? {
        visibleClusters.compactMap { statuses[$0.name]?.fetchedAt }.min()
    }

    // MARK: - Editing clusters

    /// Returns why `cluster` cannot be saved, or nil when it is valid.
    func validationError(for cluster: Cluster, replacing original: String?) -> String? {
        if cluster.name.isEmpty { return "Give the cluster a name." }
        if cluster.name != original, clusters.contains(where: { $0.name == cluster.name }) {
            return "A cluster named “\(cluster.name)” already exists."
        }
        return nil
    }

    /// Adds `cluster`, or replaces the one called `original`.
    func saveCluster(_ cluster: Cluster, replacing original: String?) async {
        if let original, let index = clusters.firstIndex(where: { $0.name == original }) {
            clusters[index] = cluster
            if original != cluster.name {
                statuses[original] = nil
                if preferences.notifications.mutedClusters.remove(original) != nil {
                    preferences.notifications.mutedClusters.insert(cluster.name)
                }
            }
        } else {
            clusters.append(cluster)
        }
        await clustersChanged(save: true)
    }

    func setCluster(named name: String, enabled: Bool) async {
        guard let index = clusters.firstIndex(where: { $0.name == name }), clusters[index].isEnabled != enabled else { return }
        clusters[index].isEnabled = enabled
        await clustersChanged(save: true)
    }

    func removeCluster(named name: String) async {
        clusters.removeAll { $0.name == name }
        preferences.notifications.mutedClusters.remove(name)
        await clustersChanged(save: true)
    }

    func moveClusters(from offsets: IndexSet, to destination: Int) async {
        clusters.move(fromOffsets: offsets, toOffset: destination)
        await clustersChanged(save: true)
    }

    /// Re-reads `clusters.json` after it was edited by hand.
    func reloadConfig() async {
        loadConfig()
        await clustersChanged(save: false)
    }

    private func clustersChanged(save: Bool) async {
        if save {
            do {
                try storage.saveClusters(clusters)
                configError = nil
            } catch {
                configError = "clusters.json could not be saved: \(error.localizedDescription)"
            }
        }
        // Forgetting a hidden cluster's status means showing it again starts quietly, without
        // a burst of notifications about everything that changed while it was hidden.
        statuses = statuses.filter { name, _ in visibleClusters.contains { $0.name == name } }
        // Re-use feeds already in memory; only feeds never fetched in this run need a request.
        for (source, data) in lastData { try? apply(data, from: source, notify: false) }
        saveCache()
        let missing = Set(visibleClusters.map(\.source)).subtracting(lastData.keys)
        await refresh(manual: true, only: missing)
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
        cache.statuses = statuses
        for (source, date) in lastAttempt { cache.lastAttempt[source.rawValue] = date }
        try? storage.saveCache(cache)
    }

    /// Local only: runs `ssh-keygen -L` on the configured certificate files.
    private func refreshCertificates() async {
        let paths = visibleClusters.compactMap { cluster in cluster.certificate.map { (cluster.name, $0) } }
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
        notifier.certificatesChecked(certificates, now: now, preferences: preferences.notifications)
    }
}
