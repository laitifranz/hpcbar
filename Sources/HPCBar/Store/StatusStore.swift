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
    /// Why a site's feed could not be read, keyed by `Site.id`.
    private(set) var errors: [String: String] = [:]
    private(set) var configError: String?
    /// Why the last change to the settings could not be saved, so it will not survive a relaunch.
    private(set) var preferencesError: String?
    private(set) var isRefreshing = false
    /// The user's jobs per cluster, read over SSH on demand.
    private(set) var jobs: [String: JobSnapshot] = [:]
    /// Per cluster: why the jobs shown are missing or not current.
    private(set) var jobNotes: [String: String] = [:]
    private(set) var isRefreshingJobs = false
    /// The feeds and login nodes that have not answered yet, for the menu to name.
    private(set) var activity = RefreshActivity()
    /// The names of the clusters whose login node is being asked for jobs right now.
    /// Stored apart from `activity`, so a feed answering does not redraw every card.
    private(set) var clustersLoadingJobs: Set<String> = []
    /// This Mac has no network. Nothing is contacted then, as while paused.
    private(set) var isOffline = false
    /// Advanced on every tick so relative times in the menu stay current.
    private(set) var now: Date

    var preferences: Preferences {
        didSet {
            guard preferences != oldValue else { return }
            do {
                try storage.savePreferences(preferences)
                preferencesError = nil
            } catch {
                preferencesError = String(
                    localized: "settings.json could not be saved: \(error.localizedDescription)")
            }
        }
    }

    let storage: Storage
    let notifier: Notifier
    /// The sites a cluster can point at.
    let catalog: Catalog
    /// Downloads the documents of one site's feed. Injected so tests can count requests
    /// without a network.
    private let fetch: @Sendable (Site) async throws -> [Data]
    /// The three below are keyed by `Site.id`.
    private var lastAttempt: [String: Date] = [:]
    private var failures: [String: Int] = [:]
    /// Last response of each feed, kept in memory so that editing clusters
    /// re-parses it instead of causing a new request. With the time it was downloaded:
    /// reading it again later does not make it any newer.
    private var lastData: [String: Download] = [:]
    /// While feeds are being read: `statuses`, `lastData` and `lastAttempt` as they were before.
    /// Answers are shown at once, but notified about together when all are in, and until then
    /// this is what they are compared with and what is saved.
    private var beforeRefresh: (statuses: [String: ClusterStatus], data: [String: Download], attempts: [String: Date])?
    private typealias Download = (documents: [Data], fetchedAt: Date)
    private var loop: Task<Void, Never>?

    /// Runs a command on an SSH host. Injected so tests never open a connection.
    private let runSSH: @Sendable (_ host: String, _ command: String, _ connectTimeout: Int) async throws -> String
    /// Reads a certificate's validity from a cluster's `certificate` setting.
    private let inspectCertificate: @Sendable (String) -> CertificateValidity?
    /// Tells cheaply whether a `certificate` setting can have a new validity.
    private let fingerprintCertificate: @Sendable (String) -> String?
    private var certificateCache = CertificateCache()
    /// The certificate check in progress, if any, and whether a user action asked for it.
    private var certificateCheck: (task: Task<Void, Never>, onDemand: Bool)?
    /// How old an SSH agent's answer may be before the background loop asks it again. A
    /// certificate file needs no such limit: it is read again as soon as the file changes.
    static let agentCheckInterval: TimeInterval = 5 * 60
    /// The same for a user action: fresh, yet opening the menu asks the agent once, not twice.
    static let agentCheckIntervalOnDemand: TimeInterval = 15
    private var lastJobAttempt: [String: Date] = [:]
    private var jobFailures: [String: Int] = [:]
    /// What time it is. Injected so tests can let time pass.
    private let clock: () -> Date
    /// Says whether this Mac has a network, now and on every change. Injected so tests do not
    /// depend on it.
    private let network: @Sendable () -> AsyncStream<Bool>
    /// The menu was opened without a network and is still open: it is due a refresh.
    private var refreshesWhenOnline = false

    init(
        storage: Storage = Storage(),
        notifier: Notifier = Notifier(),
        catalog: Catalog = .builtIn,
        fetch: (@Sendable (Site) async throws -> [Data])? = nil,
        runSSH: (@Sendable (String, String, Int) async throws -> String)? = nil,
        inspectCertificate: @escaping @Sendable (String) -> CertificateValidity? = CertificateInspector.validity(of:),
        fingerprintCertificate: @escaping @Sendable (String) -> String? = CertificateInspector.fingerprint(of:),
        clock: @escaping () -> Date = { .now },
        network: @escaping @Sendable () -> AsyncStream<Bool> = Connectivity.updates
    ) {
        self.storage = storage
        self.notifier = notifier
        self.catalog = catalog
        self.runSSH =
            runSSH ?? { host, command, connectTimeout in
                try await Task.detached {
                    try SSH.run(host: host, command: command, connectTimeout: connectTimeout)
                }.value
            }
        self.inspectCertificate = inspectCertificate
        self.fingerprintCertificate = fingerprintCertificate
        self.clock = clock
        self.network = network
        now = clock()
        let client = FeedClient(
            version: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        )
        self.fetch = fetch ?? { try await client.documents(for: $0) }
        preferences = storage.loadPreferences()
        loadConfig()
        let cache = storage.loadCache()
        statuses = cache.statuses
        lastAttempt = cache.lastAttempt
        jobs = cache.jobs
        lastJobAttempt = cache.lastJobAttempt
    }

    var policy: RefreshPolicy { preferences.refreshPolicy }

    /// The clusters the user has not hidden. Only these are shown, fetched and notified about.
    var visibleClusters: [Cluster] { clusters.filter(\.isEnabled) }

    /// The site whose feed describes `cluster`. Nil for a jobs-only cluster, and for one whose
    /// site is not in the catalog.
    func site(for cluster: Cluster) -> Site? { catalog.site(cluster.site) }

    /// Why the status of `cluster` cannot be read, if it cannot.
    func feedError(for cluster: Cluster) -> String? {
        guard let id = cluster.site else { return nil }
        return catalog.site(id) == nil ? String(localized: "HPCBar does not know the site “\(id)”") : errors[id]
    }

    /// The sites needed by the visible clusters, each once. Jobs-only clusters need none.
    private var sitesInUse: [Site] {
        let ids = Set(visibleClusters.compactMap(\.site))
        return catalog.sites.filter { ids.contains($0.id) }
    }

    /// Starts the background loop. It wakes about once a minute, but each feed
    /// is only requested when the policy allows it. A wake with nothing due costs no
    /// request, no process and no redraw, and the tolerance lets the system fold it into
    /// other wakes instead of leaving idle just for HPCBar.
    ///
    /// The first refresh comes once macOS has said whether there is a network, which is at once.
    func start() {
        guard loop == nil else { return }
        Task { [weak self, network] in
            var last: Bool?
            for await isOnline in network() where isOnline != last {
                last = isOnline
                self?.networkChanged(isOnline: isOnline)
            }
        }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60 + Double.random(in: 0..<30)), tolerance: .seconds(30))
                await self?.refresh(manual: false)
            }
        }
    }

    /// Goes on as soon as there is a network: with what is due, and with the jobs only for a
    /// menu that was opened meanwhile.
    private func networkChanged(isOnline: Bool) {
        isOffline = !isOnline
        guard isOnline else { return }
        Task {
            // Looked at when this runs: the menu can have been closed since the report.
            if refreshesWhenOnline {
                await refreshAll(manual: false)
            } else {
                await refresh(manual: false)
            }
        }
    }

    /// The menu is closed, so nobody waits for the jobs any more.
    func menuClosed() {
        refreshesWhenOnline = false
    }

    func refresh(manual: Bool) async {
        await refresh(manual: manual, only: nil)
    }

    /// The feeds and the jobs at the same time, so the jobs do not wait for the slowest feed.
    /// Only for a user action, since it may contact login nodes.
    ///
    /// Without a network, as when the Mac has just woken up, both come when there is one, unless
    /// the menu is closed before.
    ///
    /// Returns whether anything was contacted.
    @discardableResult
    func refreshAll(manual: Bool) async -> Bool {
        if isOffline { refreshesWhenOnline = true }
        let jobs = Task { await refreshJobs(manual: manual) }
        let feeds = await refresh(manual: manual, only: nil)
        let logins = await jobs.value
        // A slow answer can have taken a minute, and the menu tells ages by this clock.
        tick()
        return feeds || logins
    }

    /// What the refresh button does.
    ///
    /// Returns nil when something was contacted, or when there is nothing to contact.
    /// Otherwise it was pressed too soon, and the date is when pressing it works again.
    func refreshOnDemand() async -> Date? {
        let contacted = await refreshAll(manual: true)
        guard !contacted, !isPaused, !isOffline else { return nil }
        return nextManualRefresh
    }

    /// The earliest moment a manual refresh contacts a feed or a login node. Nil when one
    /// can be contacted now, and when there is none.
    private var nextManualRefresh: Date? {
        let feeds = sitesInUse.map { policy.nextManualRefresh(after: lastAttempt[$0.id], now: now) }
        let logins = visibleClusters.filter { $0.sshHost != nil && sshAccess(to: $0) == .allowed }.map {
            preferences.jobsPolicy.nextManualRefresh(after: lastJobAttempt[$0.name], now: now)
        }
        let waits = feeds + logins
        return waits.contains(nil) ? nil : waits.compactMap(\.self).min()
    }

    // MARK: - Pausing

    /// While paused, HPCBar contacts neither the status feeds nor any login node.
    /// Certificate expiry is still shown, since reading it is local.
    var isPaused: Bool { preferences.isPaused(at: now) }

    /// Pauses all requests until `date`, or until `resume()` when nil.
    func pause(until date: Date?) {
        now = clock()
        preferences.pausedUntil = date ?? .distantFuture
    }

    func resume() async {
        preferences.pausedUntil = nil
        await refresh(manual: false)
    }

    /// `resume()` for a button, which cannot wait for the refresh.
    func resumeNow() {
        Task { await resume() }
    }

    /// Moves the clock forward and ends a pause whose time is up.
    private func tick() {
        now = clock()
        if let until = preferences.pausedUntil, until <= now { preferences.pausedUntil = nil }
    }

    /// Returns whether a feed was requested.
    @discardableResult
    private func refresh(manual: Bool, only: Set<String>?) async -> Bool {
        tick()
        await refreshCertificates(onDemand: manual)
        guard !isPaused, !isOffline, !isRefreshing else { return false }
        isRefreshing = true
        defer {
            isRefreshing = false
            activity.startFeeds([])
        }

        // Marked as attempted before any request starts, so nothing that runs while the
        // downloads are awaited finds the same feed due again.
        var due: [Site] = []
        let attempts = lastAttempt
        for site in sitesInUse where only?.contains(site.id) ?? true {
            let allowed = policy.shouldFetch(
                lastAttempt: lastAttempt[site.id], failures: failures[site.id, default: 0], manual: manual, now: now
            )
            guard allowed else { continue }
            lastAttempt[site.id] = now
            due.append(site)
        }
        guard !due.isEmpty else { return false }

        activity.startFeeds(due.map { .init(id: $0.id, name: $0.name) })
        beforeRefresh = (statuses, lastData, attempts)
        await Self.download(due, with: fetch) { [weak self] site, answer in
            self?.receive(answer, from: site)
        }
        notifyAboutChanges(at: due)
        beforeRefresh = nil
        saveCache()
        return true
    }

    /// One download per site, however many clusters share it, all sites at the same time: a
    /// slow status page does not hold up the others. Returns when all have answered.
    ///
    /// A task per site and not a task group: in an optimized build a group here ended with
    /// downloads still running, which lost their results and crashed when they finished.
    /// `received` is given each site's answer as it arrives, whichever comes first.
    private nonisolated static func download(
        _ sites: [Site], with fetch: @escaping @Sendable (Site) async throws -> [Data],
        received: @escaping @MainActor @Sendable (Site, Result<[Data], any Error>) -> Void
    ) async {
        let tasks = sites.map { site in
            Task {
                let answer: Result<[Data], any Error>
                do { answer = .success(try await fetch(site)) } catch { answer = .failure(error) }
                await received(site, answer)
            }
        }
        for task in tasks { await task.value }
    }

    /// Shows the answer of one site, without waiting for the others.
    private func receive(_ answer: Result<[Data], any Error>, from site: Site) {
        do {
            let download = Download(documents: try answer.get(), fetchedAt: now)
            try read(download, from: site, into: &statuses)
            lastData[site.id] = download
            failures[site.id] = 0
            errors[site.id] = nil
        } catch {
            // Being offline says nothing about the feed: the next attempt comes after the
            // usual interval, not after the longer wait a failing site gets.
            if !FeedClient.isConnectivityFailure(error) { failures[site.id, default: 0] += 1 }
            errors[site.id] = error.localizedDescription
        }
        activity.finishFeed(site.id)
    }

    /// Notifies about what the refresh of `sites` changed, in catalog and menu order whichever
    /// site answered first, and only about the clusters that are still shown.
    private func notifyAboutChanges(at sites: [Site]) {
        // A file edited by hand can name a cluster twice; it is told about once.
        var told: Set<String> = []
        for site in sites {
            for cluster in visibleClusters where cluster.site == site.id {
                guard told.insert(cluster.name).inserted, let status = statuses[cluster.name] else { continue }
                let events = StatusDiff.events(
                    for: cluster, from: beforeRefresh?.statuses[cluster.name], to: status)
                notifier.deliver(events, preferences: preferences.notifications)
            }
        }
    }

    /// Reads the status of each shown cluster of `site` from `download`. The status says it is
    /// as old as the download, however much later it is read.
    private func read(
        _ download: Download, from site: Site, into statuses: inout [String: ClusterStatus]
    ) throws {
        for cluster in visibleClusters where cluster.site == site.id {
            var status = try site.format.parse(download.documents, for: cluster, now: now)
            status.fetchedAt = download.fetchedAt
            statuses[cluster.name] = status
        }
    }

    // MARK: - Jobs over SSH

    /// Reads the user's jobs from every visible cluster that has an SSH host.
    ///
    /// Never called from the background loop: only when the menu opens or the user
    /// presses refresh. A cluster is skipped when its certificate is too close to
    /// expiry (see `SSHAccess`), so HPCBar never causes a sign-in.
    ///
    /// Returns whether a login node was contacted.
    @discardableResult
    func refreshJobs(manual: Bool) async -> Bool {
        tick()
        // Always on demand: what is read here decides whether a connection is allowed.
        await refreshCertificates(onDemand: true)
        guard !isPaused, !isOffline, !isRefreshingJobs else { return false }
        // The menu that was opened offline gets its jobs now, and only now is that settled.
        refreshesWhenOnline = false
        isRefreshingJobs = true
        defer {
            isRefreshingJobs = false
            activity.startJobs([])
            clustersLoadingJobs = []
        }

        var due: [(name: String, host: String)] = []
        for cluster in visibleClusters {
            guard let host = cluster.sshHost else { continue }
            if case .blocked(let reason) = sshAccess(to: cluster) {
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
        guard !due.isEmpty else { return false }
        activity.startJobs(due.map { .init(id: $0.name, name: $0.name) })
        clustersLoadingJobs = Set(due.map(\.name))

        // One connection and one command per cluster, all clusters at the same time.
        let runSSH = runSSH
        let connectTimeout = preferences.jobs.connectTimeoutSeconds
        // Each answer is shown as it arrives, so a slow login node does not hold up the others.
        await withTaskGroup(of: (String, Result<String, any Error>).self) { group in
            for (name, host) in due {
                group.addTask {
                    do {
                        return (name, .success(try await runSSH(host, Slurm.jobsCommand, connectTimeout)))
                    } catch {
                        return (name, .failure(error))
                    }
                }
            }
            for await (name, result) in group {
                do {
                    jobs[name] = JobSnapshot(jobs: try Slurm.parseJobs(try result.get(), now: now), fetchedAt: now)
                    jobNotes[name] = nil
                    jobFailures[name] = 0
                } catch {
                    jobFailures[name, default: 0] += 1
                    jobNotes[name] = String(localized: "Jobs unavailable: \(error.localizedDescription)")
                }
                activity.finishJobs(name)
                clustersLoadingJobs.remove(name)
            }
        }
        saveCache()
        return true
    }

    /// Whether HPCBar may connect to the login node of `cluster` without risking a sign-in.
    private func sshAccess(to cluster: Cluster) -> SSHAccess {
        SSHAccess.evaluate(
            certificateConfigured: cluster.certificate != nil, validity: certificates[cluster.name], now: now,
            minimumLifetime: preferences.jobs.certificateMargin
        )
    }

    /// All shown clusters together: what the menu bar icon and the `{status}` of its text show.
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

    /// Whether the status shown for `cluster` is too old to be read as its state now.
    func statusIsOutdated(for cluster: Cluster) -> Bool {
        statuses[cluster.name].map { policy.isOutdated($0.fetchedAt, now: now) } ?? false
    }

    /// Fetch time of the freshest status shown.
    var newestUpdate: Date? {
        visibleClusters.compactMap { statuses[$0.name]?.fetchedAt }.max()
    }

    /// When the jobs were last checked on any shown cluster.
    var newestJobCheck: Date? {
        visibleClusters.compactMap { jobs[$0.name]?.fetchedAt }.max()
    }

    /// The shown clusters that have a status feed.
    var clustersWithFeed: [Cluster] { visibleClusters.filter { $0.site != nil } }

    /// How many of `clustersWithFeed` do not show their state as of the last refresh: the
    /// feed could not be read, or what was read is too old.
    var clustersNotCurrent: Int {
        clustersWithFeed.count { feedError(for: $0) != nil || statusIsOutdated(for: $0) }
    }

    // MARK: - Editing clusters

    /// Returns why `cluster` cannot be saved, or nil when it is valid.
    func validationError(for cluster: Cluster, replacing original: String?) -> String? {
        if cluster.name.isEmpty { return String(localized: "Give the cluster a name.") }
        if cluster.name != original, clusters.contains(where: { $0.name == cluster.name }) {
            return String(localized: "A cluster named “\(cluster.name)” already exists.")
        }
        if let id = cluster.site, catalog.site(id) == nil {
            return String(localized: "HPCBar does not know the site “\(id)”.")
        }
        if cluster.site == nil, cluster.sshHost == nil {
            return String(localized: "Without a status page, the cluster needs an SSH host.")
        }
        if let host = cluster.sshHost, !SSH.isValidHost(host) {
            return String(localized: "The SSH host must be a plain alias such as “jupiter”.")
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

    /// Whether a cluster from the catalog is in the user's list and shown.
    func isShown(_ known: KnownCluster) -> Bool {
        clusters.contains { $0.name == known.name && $0.isEnabled }
    }

    /// Switches a cluster from the catalog on or off, without the user typing its details.
    func setKnownCluster(_ known: KnownCluster, at site: Site, shown: Bool) async {
        let existing = clusters.first { $0.name == known.name }
        if shown {
            if existing == nil {
                await saveCluster(site.cluster(known), replacing: nil)
            } else {
                await setCluster(named: known.name, enabled: true)
            }
        } else if let existing {
            // An entry the user set up for jobs is only hidden, so its SSH details are kept.
            if existing.sshHost != nil || existing.certificate != nil {
                await setCluster(named: known.name, enabled: false)
            } else {
                await removeCluster(named: known.name)
            }
        }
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
                configError = String(
                    localized: "clusters.json could not be saved: \(error.localizedDescription)")
            }
        }
        followClusters(&statuses, from: lastData)
        if var before = beforeRefresh {
            followClusters(&before.statuses, from: before.data)
            beforeRefresh = before
        }
        let withJobs = Set(visibleClusters.filter { $0.sshHost != nil }.map(\.name))
        jobs = jobs.filter { withJobs.contains($0.key) }
        jobNotes = jobNotes.filter { withJobs.contains($0.key) }
        saveCache()
        // Only feeds never fetched in this run need a request.
        let missing = Set(sitesInUse.map(\.id)).subtracting(lastData.keys)
        await refresh(manual: true, only: missing)
    }

    /// Brings `statuses` in line with the clusters now shown, from feeds already in memory.
    private func followClusters(_ statuses: inout [String: ClusterStatus], from data: [String: Download]) {
        // Forgetting a hidden cluster's status means showing it again starts quietly, without
        // a burst of notifications about everything that changed while it was hidden.
        statuses = statuses.filter { name, _ in visibleClusters.contains { $0.name == name } }
        for site in sitesInUse {
            guard let last = data[site.id] else { continue }
            try? read(last, from: site, into: &statuses)
        }
    }

    private func loadConfig() {
        do {
            clusters = try storage.loadClusters()
            configError = nil
        } catch {
            configError = String(localized: "clusters.json could not be read: \(error.localizedDescription)")
        }
    }

    /// Also called while feeds are being read, when jobs arrive or a cluster is edited. The
    /// statuses and attempts saved then are the ones from before: if HPCBar quits before it
    /// notified about the new ones, the next launch reads the feeds again and sees the change.
    private func saveCache() {
        var cache = Cache()
        cache.statuses = beforeRefresh?.statuses ?? statuses
        cache.lastAttempt = beforeRefresh?.attempts ?? lastAttempt
        cache.jobs = jobs
        cache.lastJobAttempt = lastJobAttempt
        try? storage.saveCache(cache)
    }

    /// Local only: asks `ssh-keygen` (and the SSH agent) about the configured certificates.
    ///
    /// This runs on every tick, so it starts a process only when the answer can have changed:
    /// for a certificate file when the file changed, for an agent when the last answer is too
    /// old. Each setting is inspected once, however many clusters share it.
    ///
    /// One check at a time, so there is never a second set of processes. A caller arriving
    /// during a check waits for it, and is done if it was as strict as its own would be. After
    /// a background check a user action still gets its own, which decides whether a connection
    /// is allowed; that one asks again only where the answer is too old for it.
    private func refreshCertificates(onDemand: Bool) async {
        while let check = certificateCheck {
            await check.task.value
            if check.onDemand || !onDemand { return }
        }
        // The check clears itself as its last step, so whoever waited for it never finds it
        // here again, nor clears the one that followed.
        let task = Task {
            await checkCertificates(onDemand: onDemand)
            certificateCheck = nil
        }
        certificateCheck = (task, onDemand)
        await task.value
    }

    private func checkCertificates(onDemand: Bool) async {
        let configured = visibleClusters.compactMap { cluster in cluster.certificate.map { (cluster.name, $0) } }
        let settings = Set(configured.map(\.1))
        certificateCache.keep(only: settings)
        let maxAge = onDemand ? Self.agentCheckIntervalOnDemand : Self.agentCheckInterval
        let due = settings.map { ($0, fingerprintCertificate($0)) }.filter { setting, fingerprint in
            certificateCache.needsCheck(setting, fingerprint: fingerprint, now: now, maxAge: maxAge)
        }
        if !due.isEmpty {
            let inspect = inspectCertificate
            let checked = now
            let found = await Task.detached { due.map { ($0.0, $0.1, inspect($0.0)) } }.value
            for (setting, fingerprint, validity) in found {
                certificateCache.record(validity, for: setting, fingerprint: fingerprint, now: checked)
            }
        }
        var current: [String: CertificateValidity] = [:]
        for (name, setting) in configured { current[name] = certificateCache.validity(of: setting) }
        // Assigning an equal value would still redraw everything that shows a certificate.
        if current != certificates { certificates = current }
        notifier.certificatesChecked(certificates, now: now, preferences: preferences.notifications)
    }
}
