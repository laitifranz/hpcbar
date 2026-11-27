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
    /// The user's jobs per cluster, read over SSH on demand.
    private(set) var jobs: [String: JobSnapshot] = [:]
    /// Per cluster: why the jobs shown are missing or not current.
    private(set) var jobNotes: [String: String] = [:]
    private(set) var isRefreshingJobs = false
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

    /// Runs a command on an SSH host. Injected so tests never open a connection.
    private let runSSH: @Sendable (_ host: String, _ command: String, _ connectTimeout: Int) async throws -> String
    /// Reads a certificate's validity from a cluster's `certificate` setting.
    private let inspectCertificate: @Sendable (String) -> CertificateValidity?
    private var lastJobAttempt: [String: Date] = [:]
    private var jobFailures: [String: Int] = [:]

    init(
        storage: Storage = Storage(),
        notifier: Notifier = Notifier(),
        fetch: (@Sendable (Source) async throws -> Data)? = nil,
        runSSH: (@Sendable (String, String, Int) async throws -> String)? = nil,
        inspectCertificate: @escaping @Sendable (String) -> CertificateValidity? = CertificateInspector.validity(of:)
    ) {
        self.storage = storage
        self.notifier = notifier
        self.runSSH =
            runSSH ?? { host, command, connectTimeout in
                try await Task.detached {
                    try SSH.run(host: host, command: command, connectTimeout: connectTimeout)
                }.value
            }
        self.inspectCertificate = inspectCertificate
        let client = FeedClient()
        self.fetch = fetch ?? { try await client.data(for: $0) }
        preferences = storage.loadPreferences()
        loadConfig()
        let cache = storage.loadCache()
        statuses = cache.statuses
        for (key, date) in cache.lastAttempt {
            if let source = Source(rawValue: key) { lastAttempt[source] = date }
        }
        jobs = cache.jobs
        lastJobAttempt = cache.lastJobAttempt
    }

    var policy: RefreshPolicy { preferences.refreshPolicy }

    /// The clusters the user has not hidden. Only these are shown, fetched and notified about.
    var visibleClusters: [Cluster] { clusters.filter(\.isEnabled) }

    /// The status feeds needed by the visible clusters. Jobs-only clusters need none.
    private var feedsInUse: Set<Source> { Set(visibleClusters.map(\.source).filter(\.hasFeed)) }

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

    // MARK: - Pausing

    /// While paused, HPCBar contacts neither the status feeds nor any login node.
    /// Certificate expiry is still shown, since reading it is local.
    var isPaused: Bool { preferences.isPaused(at: now) }

    /// Pauses all requests until `date`, or until `resume()` when nil.
    func pause(until date: Date?) {
        now = .now
        preferences.pausedUntil = date ?? .distantFuture
    }

    func resume() async {
        preferences.pausedUntil = nil
        await refresh(manual: false)
    }

    /// Moves the clock forward and ends a pause whose time is up.
    private func tick() {
        now = .now
        if let until = preferences.pausedUntil, until <= now { preferences.pausedUntil = nil }
    }

    private func refresh(manual: Bool, only: Set<Source>?) async {
        tick()
        await refreshCertificates()
        guard !isPaused, !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        var fetchedAny = false
        for source in feedsInUse where only?.contains(source) ?? true {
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
            guard let status = try source.provider?.parse(data, for: cluster, now: now) else { continue }
            if notify {
                let events = StatusDiff.events(for: cluster, from: statuses[cluster.name], to: status)
                notifier.deliver(events, preferences: preferences.notifications)
            }
            statuses[cluster.name] = status
        }
    }

    // MARK: - Jobs over SSH

    /// Reads the user's jobs from every visible cluster that has an SSH host.
    ///
    /// Never called from the background loop: only when the menu opens or the user
    /// presses refresh. A cluster is skipped when its certificate is too close to
    /// expiry (see `SSHAccess`), so HPCBar never causes a sign-in.
    func refreshJobs(manual: Bool) async {
        tick()
        await refreshCertificates()
        guard !isPaused, !isRefreshingJobs else { return }
        isRefreshingJobs = true
        defer { isRefreshingJobs = false }

        var due: [(name: String, host: String)] = []
        for cluster in visibleClusters {
            guard let host = cluster.sshHost else { continue }
            let access = SSHAccess.evaluate(
                certificateConfigured: cluster.certificate != nil, validity: certificates[cluster.name], now: now,
                minimumLifetime: preferences.jobs.certificateMargin
            )
            if case .blocked(let reason) = access {
                jobNotes[cluster.name] = reason
                continue
            }
            let allowed = preferences.jobsPolicy.shouldFetch(
                lastAttempt: lastJobAttempt[cluster.name], failures: jobFailures[cluster.name, default: 0],
                manual: manual, now: now
            )
            guard allowed else { continue }
            lastJobAttempt[cluster.name] = now
            due.append((cluster.name, host))
        }
        guard !due.isEmpty else { return }

        // One connection and one command per cluster, all clusters at the same time.
        let runSSH = runSSH
        let connectTimeout = preferences.jobs.connectTimeoutSeconds
        let results = await withTaskGroup(of: (String, Result<String, any Error>).self) { group in
            for (name, host) in due {
                group.addTask {
                    do {
                        return (name, .success(try await runSSH(host, Slurm.jobsCommand, connectTimeout)))
                    } catch {
                        return (name, .failure(error))
                    }
                }
            }
            var collected: [(String, Result<String, any Error>)] = []
            for await result in group { collected.append(result) }
            return collected
        }
        for (name, result) in results {
            do {
                jobs[name] = JobSnapshot(jobs: try Slurm.parseJobs(try result.get(), now: now), fetchedAt: now)
                jobNotes[name] = nil
                jobFailures[name] = 0
            } catch {
                jobFailures[name, default: 0] += 1
                jobNotes[name] = "Jobs unavailable: \(error.localizedDescription)"
            }
        }
        saveCache()
    }

    /// Worst health across all clusters, for the menu bar icon.
    var overallHealth: Health? {
        visibleClusters.compactMap { statuses[$0.name]?.health }.max()
    }

    /// What the menu bar icon shows.
    var menuBarState: MenuBarState {
        MenuBarState.summarize(visibleClusters.compactMap { statuses[$0.name] }, paused: isPaused, now: now)
    }

    /// The state of each shown cluster on its own, in menu order.
    var clusterStates: [MenuBarState] {
        visibleClusters.map { cluster in
            MenuBarState.summarize([statuses[cluster.name]].compactMap { $0 }, paused: false, now: now)
        }
    }

    /// Everything the text beside the menu bar icon can mention.
    var menuBarValues: MenuBarValues {
        let shown = visibleClusters
        let health = shown.map { ($0.name, statuses[$0.name]?.health ?? .ok) }
        let snapshots = shown.compactMap { jobs[$0.name] }
        let validities = shown.compactMap { certificates[$0.name] }
        let expiries = validities.compactMap { validity -> Date? in
            if case .until(let date) = validity { date } else { nil }
        }
        return MenuBarValues(
            state: menuBarState,
            clusters: shown.count,
            problems: health.count { $0.1 > .ok },
            worst: health.filter { $0.1 > .ok }.max { $0.1 < $1.1 }?.0,
            running: snapshots.isEmpty ? nil : snapshots.reduce(0) { $0 + $1.running },
            pending: snapshots.isEmpty ? nil : snapshots.reduce(0) { $0 + $1.pending },
            certificate: expiries.min().map { .until($0) } ?? validities.first
        )
    }

    /// Jobs are only checked when the menu opens, so the counts in the menu bar go out of date.
    var jobCountsAreStale: Bool {
        let oldest = visibleClusters.compactMap { jobs[$0.name]?.fetchedAt }.min() ?? now
        return now.timeIntervalSince(oldest) > TimeInterval(preferences.jobs.checkMinutes) * 60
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
        if !cluster.source.hasFeed, cluster.sshHost == nil {
            return "Without a status source, the cluster needs an SSH host."
        }
        if let host = cluster.sshHost, !SSH.isValidHost(host) {
            return "The SSH host must be a plain alias such as “jupiter”."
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
        guard let index = clusters.firstIndex(where: { $0.name == name }), clusters[index].isEnabled != enabled else {
            return
        }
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
        let withJobs = Set(visibleClusters.filter { $0.sshHost != nil }.map(\.name))
        jobs = jobs.filter { withJobs.contains($0.key) }
        jobNotes = jobNotes.filter { withJobs.contains($0.key) }
        // Re-use feeds already in memory; only feeds never fetched in this run need a request.
        for (source, data) in lastData { try? apply(data, from: source, notify: false) }
        saveCache()
        let missing = feedsInUse.subtracting(lastData.keys)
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
        cache.jobs = jobs
        cache.lastJobAttempt = lastJobAttempt
        try? storage.saveCache(cache)
    }

    /// Local only: asks `ssh-keygen` (and the SSH agent) about the configured certificates.
    private func refreshCertificates() async {
        let paths = visibleClusters.compactMap { cluster in cluster.certificate.map { (cluster.name, $0) } }
        guard !paths.isEmpty else {
            certificates = [:]
            return
        }
        let inspect = inspectCertificate
        certificates = await Task.detached {
            var result: [String: CertificateValidity] = [:]
            for (name, setting) in paths {
                result[name] = inspect(setting)
            }
            return result
        }.value
        notifier.certificatesChecked(certificates, now: now, preferences: preferences.notifications)
    }
}
