import Foundation
import HPCBarCore
import Testing
import os
@testable import HPCBar

/// Counts feed requests and serves a canned JSC response.
private actor FakeFeed {
    /// The `Site.id` of each download, in order.
    private(set) var requests: [String] = []

    func documents(for site: Site) throws -> [Data] {
        requests.append(site.id)
        guard site.id == "jsc" else { throw FeedError(message: "offline") }
        return [
            Data(
                """
                [{"name": "JUPITER Cluster", "health": 0, "next_maintenance": ""},
                 {"name": "JUWELS Cluster", "health": 50, "next_maintenance": ""}]
                """.utf8)
        ]
    }
}

@MainActor
@Suite struct StatusStoreTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: "hpcbar-\(UUID().uuidString)")
    private let feed = FakeFeed()

    private func makeStore(clusters: [Cluster]) throws -> StatusStore {
        let storage = Storage(directory: directory)
        try storage.saveClusters(clusters)
        return StatusStore(storage: storage, notifier: Notifier(available: false)) { [feed] site in
            try await feed.documents(for: site)
        }
    }

    private let jupiter = Cluster(name: "JUPITER", site: "jsc", match: ["JUPITER"])
    private let juwels = Cluster(name: "JUWELS", site: "jsc", match: ["JUWELS"])

    @Test func clustersSharingAFeedCostOneRequest() async throws {
        let store = try makeStore(clusters: [jupiter, juwels])
        await store.refresh(manual: false)
        #expect(await feed.requests == ["jsc"])
        #expect(store.statuses["JUPITER"]?.health == .ok)
        #expect(store.statuses["JUWELS"]?.health == .down)
        #expect(store.menuBarState == .down)
    }

    @Test func repeatedRefreshesAreRateLimited() async throws {
        let store = try makeStore(clusters: [jupiter])
        await store.refresh(manual: false)
        await store.refresh(manual: false)
        await store.refresh(manual: true)
        #expect(await feed.requests == ["jsc"])
    }

    @Test func refreshingOnDemandTooSoonSaysWhenItWorksAgain() async throws {
        let store = try makeStore(clusters: [jupiter])
        #expect(await store.refreshOnDemand() == nil)
        let next = try #require(await store.refreshOnDemand())
        #expect(await feed.requests == ["jsc"])
        let wait = next.timeIntervalSince(store.now)
        #expect(wait > 0 && wait <= store.policy.manualMinimum)
    }

    @Test func refreshingOnDemandWithNothingToContactGivesNoWait() async throws {
        let store = try makeStore(clusters: [])
        #expect(await store.refreshOnDemand() == nil)
        #expect(await store.refreshOnDemand() == nil)
    }

    @Test func addingAClusterOnAKnownFeedMakesNoRequest() async throws {
        let store = try makeStore(clusters: [jupiter])
        await store.refresh(manual: false)
        await store.saveCluster(juwels, replacing: nil)
        #expect(await feed.requests == ["jsc"])
        #expect(store.statuses["JUWELS"]?.health == .down)
        #expect(try store.storage.loadClusters() == [jupiter, juwels])
    }

    @Test func readingAFeedAgainDoesNotMakeItNewer() async throws {
        let store = try makeStore(clusters: [jupiter])
        await store.refresh(manual: false)
        let fetchedAt = try #require(store.statuses["JUPITER"]?.fetchedAt)
        try await Task.sleep(for: .milliseconds(50))
        await store.saveCluster(juwels, replacing: nil)
        #expect(store.statuses["JUPITER"]?.fetchedAt == fetchedAt)
        #expect(store.statuses["JUWELS"]?.fetchedAt == fetchedAt)
        // The saved file keeps whole seconds.
        let saved = try #require(store.storage.loadCache().statuses["JUWELS"]?.fetchedAt)
        #expect(abs(saved.timeIntervalSince(fetchedAt)) < 1)
    }

    @Test func renamingKeepsStatusAndMuteSetting() async throws {
        let store = try makeStore(clusters: [jupiter])
        await store.refresh(manual: false)
        store.preferences.notifications.mutedClusters = ["JUPITER"]
        var renamed = jupiter
        renamed.name = "Jupiter (JSC)"
        await store.saveCluster(renamed, replacing: "JUPITER")
        #expect(store.clusters.map(\.name) == ["Jupiter (JSC)"])
        #expect(store.statuses.keys.sorted() == ["Jupiter (JSC)"])
        #expect(store.preferences.notifications.mutedClusters == ["Jupiter (JSC)"])
        #expect(store.storage.loadPreferences() == store.preferences)
    }

    @Test func removingAClusterForgetsIt() async throws {
        let store = try makeStore(clusters: [jupiter, juwels])
        await store.refresh(manual: false)
        await store.removeCluster(named: "JUWELS")
        #expect(store.clusters == [jupiter])
        #expect(store.statuses["JUWELS"] == nil)
        #expect(store.menuBarState == .ok)
        #expect(try store.storage.loadClusters() == [jupiter])
        #expect(store.storage.loadCache().statuses.keys.sorted() == ["JUPITER"])
    }

    @Test func validation() async throws {
        let store = try makeStore(clusters: [jupiter])
        #expect(store.validationError(for: Cluster(name: "", site: "jsc", match: []), replacing: nil) != nil)
        #expect(store.validationError(for: jupiter, replacing: nil) != nil)
        #expect(store.validationError(for: jupiter, replacing: "JUPITER") == nil)
        #expect(store.validationError(for: juwels, replacing: nil) == nil)
    }

    @Test func oneFailingFeedDoesNotMakeTheOthersLookOld() async throws {
        let leonardo = Cluster(name: "Leonardo", site: "cineca", match: ["Leonardo"])
        let lab = Cluster(name: "Lab", site: nil, match: [], sshHost: "lab")
        let store = try makeStore(clusters: [jupiter, leonardo, lab])
        await store.refresh(manual: false)
        #expect(store.newestUpdate == store.statuses["JUPITER"]?.fetchedAt)
        // A jobs-only cluster has no feed to be behind on.
        #expect(store.clustersWithFeed.map(\.name) == ["JUPITER", "Leonardo"])
        #expect(store.clustersNotCurrent == 1)
    }

    @Test func aFailingFeedKeepsOldDataAndReportsTheError() async throws {
        let store = try makeStore(clusters: [Cluster(name: "Leonardo", site: "cineca", match: ["Leonardo"])])
        await store.refresh(manual: false)
        #expect(store.errors["cineca"] == "offline")
        #expect(store.statuses["Leonardo"] == nil)
    }
}

@MainActor
@Suite struct HiddenClusterTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: "hpcbar-\(UUID().uuidString)")
    private let feed = FakeFeed()
    private let jupiter = Cluster(name: "JUPITER", site: "jsc", match: ["JUPITER"])
    private let juwels = Cluster(name: "JUWELS", site: "jsc", match: ["JUWELS"])

    private func makeStore(clusters: [Cluster]) throws -> StatusStore {
        let storage = Storage(directory: directory)
        try storage.saveClusters(clusters)
        return StatusStore(storage: storage, notifier: Notifier(available: false)) { [feed] site in
            try await feed.documents(for: site)
        }
    }

    @Test func hidingKeepsTheClusterButStopsShowingIt() async throws {
        let store = try makeStore(clusters: [jupiter, juwels])
        await store.refresh(manual: false)
        await store.setCluster(named: "JUWELS", enabled: false)

        #expect(store.clusters.map(\.name) == ["JUPITER", "JUWELS"])
        #expect(store.visibleClusters == [jupiter])
        #expect(store.statuses["JUWELS"] == nil)
        #expect(store.menuBarState == .ok)
        #expect(try store.storage.loadClusters().map(\.isEnabled) == [true, false])
    }

    @Test func showingAgainReusesTheFeedInMemory() async throws {
        let store = try makeStore(clusters: [jupiter, juwels])
        await store.refresh(manual: false)
        await store.setCluster(named: "JUWELS", enabled: false)
        await store.setCluster(named: "JUWELS", enabled: true)
        #expect(await feed.requests == ["jsc"])
        #expect(store.statuses["JUWELS"]?.health == .down)
    }

    @Test func aFeedUsedOnlyByHiddenClustersIsNotRequested() async throws {
        var hidden = Cluster(name: "Leonardo", site: "cineca", match: ["Leonardo"])
        hidden.isEnabled = false
        let store = try makeStore(clusters: [jupiter, hidden])
        await store.refresh(manual: false)
        #expect(await feed.requests == ["jsc"])
    }
}

/// Records SSH commands instead of opening connections.
private actor FakeSSH {
    private(set) var calls: [String] = []
    var output =
        "@@HPCBAR-BEGIN@@\n1|RUNNING|gpu|1:00:00|N/A|None|train\n2|PENDING|gpu|2:00:00|N/A|Priority|eval\n@@HPCBAR-END@@\n"

    func run(host: String) throws -> String {
        calls.append(host)
        if host == "broken" { throw SSHError(message: "Connection timed out") }
        return output
    }
}

/// Notes which clusters the store marks as loading while a connection is open.
@MainActor
private final class LoadingWatch {
    var store: StatusStore?
    private(set) var seen: Set<String> = []

    /// The clusters that had jobs at the last look.
    private(set) var sawJobs: Set<String> = []

    func look() {
        seen = store?.clustersLoadingJobs ?? []
        sawJobs = Set(store?.jobs.keys.map { $0 } ?? [])
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    var value: Int { lock.withLock { count } }
    func increment() { lock.withLock { count += 1 } }
}

@MainActor
@Suite struct JobsTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: "hpcbar-\(UUID().uuidString)")
    private let ssh = FakeSSH()

    /// `hoursLeft` is the remaining lifetime every configured certificate reports.
    private func makeStore(clusters: [Cluster], hoursLeft: Double? = 8) throws -> StatusStore {
        let storage = Storage(directory: directory)
        try storage.saveClusters(clusters)
        return StatusStore(
            storage: storage, notifier: Notifier(available: false),
            fetch: { _ in throw FeedError(message: "offline") },
            runSSH: { [ssh] host, _, _ in try await ssh.run(host: host) },
            inspectCertificate: { _ in hoursLeft.map { .until(Date.now.addingTimeInterval($0 * 3600)) } },
            fingerprintCertificate: { _ in nil }
        )
    }

    private func cluster(_ name: String, host: String?, certificate: String? = "~/.ssh/id-cert.pub") -> Cluster {
        Cluster(name: name, site: "jsc", match: [name], certificate: certificate, sshHost: host)
    }

    @Test func readsJobsOnDemandAndRateLimits() async throws {
        let store = try makeStore(clusters: [cluster("JUPITER", host: "jupiter")])
        await store.refreshJobs(manual: false)
        #expect(store.jobs["JUPITER"]?.running == 1)
        #expect(store.jobs["JUPITER"]?.pending == 1)
        #expect(store.jobNotes["JUPITER"] == nil)

        await store.refreshJobs(manual: false)
        await store.refreshJobs(manual: true)
        #expect(await ssh.calls == ["jupiter"])
        #expect(store.storage.loadCache().jobs["JUPITER"]?.jobs.count == 2)
    }

    @Test func aClusterIsMarkedWhileItsLoginNodeIsAsked() async throws {
        let storage = Storage(directory: directory)
        try storage.saveClusters([
            cluster("JUPITER", host: "jupiter", certificate: nil), cluster("JUWELS", host: nil, certificate: nil),
        ])
        let watch = LoadingWatch()
        let store = StatusStore(
            storage: storage, notifier: Notifier(available: false),
            fetch: { _ in throw FeedError(message: "offline") },
            runSSH: { [ssh] host, _, _ in
                await watch.look()
                return try await ssh.run(host: host)
            }
        )
        watch.store = store
        #expect(store.clustersLoadingJobs.isEmpty)
        await store.refreshJobs(manual: false)
        #expect(watch.seen == ["JUPITER"])
        #expect(store.clustersLoadingJobs.isEmpty)
    }

    /// A fast login node's jobs are shown, and it stops being waited for, before a slow one answers.
    @Test func eachLoginNodeIsShownAsItAnswers() async throws {
        let storage = Storage(directory: directory)
        try storage.saveClusters([
            cluster("FAST", host: "fast", certificate: nil), cluster("SLOW", host: "slow", certificate: nil),
        ])
        let watch = LoadingWatch()
        let store = StatusStore(
            storage: storage, notifier: Notifier(available: false),
            fetch: { _ in throw FeedError(message: "offline") },
            runSSH: { [ssh] host, _, _ in
                if host == "slow" {
                    // Long enough for the fast answer to be applied on the main actor.
                    try await Task.sleep(for: .milliseconds(200))
                    await watch.look()
                }
                return try await ssh.run(host: host)
            }
        )
        watch.store = store
        await store.refreshJobs(manual: false)
        #expect(watch.seen == ["SLOW"])
        #expect(watch.sawJobs == ["FAST"])
        #expect(store.activity.isEmpty)
        #expect(store.jobs.keys.sorted() == ["FAST", "SLOW"])
    }

    @Test func refreshingJobsOnDemandTooSoonSaysWhenItWorksAgain() async throws {
        let store = try makeStore(clusters: [cluster("JUPITER", host: "jupiter", certificate: nil)])
        // The feed is offline, yet it was asked: that counts as contacting something.
        #expect(await store.refreshOnDemand() == nil)
        #expect(await store.refreshOnDemand() != nil)
        #expect(await ssh.calls == ["jupiter"])
    }

    /// The background loop ticks every minute; a tick must not start `ssh-keygen` for a
    /// certificate that cannot have changed.
    @Test func anUnchangedCertificateIsInspectedOnce() async throws {
        let storage = Storage(directory: directory)
        // Two clusters signing in with the same certificate.
        try storage.saveClusters([cluster("JUPITER", host: nil), cluster("JUWELS", host: nil)])
        let inspections = Counter()
        let fingerprint = Counter()
        let store = StatusStore(
            storage: storage, notifier: Notifier(available: false),
            fetch: { _ in throw FeedError(message: "offline") },
            runSSH: { _, _, _ in "" },
            inspectCertificate: { _ in
                inspections.increment()
                return .forever
            },
            fingerprintCertificate: { _ in "version \(fingerprint.value)" }
        )
        for _ in 0..<5 { await store.refresh(manual: false) }
        #expect(inspections.value == 1)
        #expect(store.certificates == ["JUPITER": .forever, "JUWELS": .forever])

        // The certificate was renewed.
        fingerprint.increment()
        await store.refresh(manual: false)
        #expect(inspections.value == 2)
    }

    @Test func theBackgroundRefreshNeverUsesSSH() async throws {
        let store = try makeStore(clusters: [cluster("JUPITER", host: "jupiter")])
        await store.refresh(manual: false)
        await store.refresh(manual: true)
        #expect(await ssh.calls.isEmpty)
    }

    @Test func noConnectionWhenTheCertificateIsNearExpiry() async throws {
        let store = try makeStore(clusters: [cluster("JUPITER", host: "jupiter")], hoursLeft: 1.5)
        await store.refreshJobs(manual: true)
        #expect(await ssh.calls.isEmpty)
        #expect(store.jobNotes["JUPITER"]?.contains("expires soon") == true)
    }

    @Test func noConnectionWhenTheCertificateIsMissingOrExpired() async throws {
        let missing = try makeStore(clusters: [cluster("JUPITER", host: "jupiter")], hoursLeft: nil)
        await missing.refreshJobs(manual: true)
        #expect(missing.jobNotes["JUPITER"]?.contains("not found") == true)
        #expect(await ssh.calls.isEmpty)
    }

    @Test func clustersWithoutAHostOrHiddenAreSkipped() async throws {
        var hidden = cluster("Leonardo", host: "leonardo")
        hidden.isEnabled = false
        let store = try makeStore(clusters: [
            cluster("JUPITER", host: nil), hidden, cluster("Arrhenius", host: "arrhenius"),
        ])
        await store.refreshJobs(manual: false)
        #expect(await ssh.calls == ["arrhenius"])
    }

    @Test func aFailedConnectionIsReportedAndKeepsOldJobs() async throws {
        let store = try makeStore(clusters: [cluster("JUPITER", host: "broken")])
        await store.refreshJobs(manual: false)
        #expect(store.jobs["JUPITER"] == nil)
        #expect(store.jobNotes["JUPITER"] == "Jobs unavailable: Connection timed out")
    }

    @Test func aJobsOnlyClusterNeedsNoStatusFeed() async throws {
        let cluster = Cluster(name: "Lab cluster", site: nil, match: [], sshHost: "lab")
        let storage = Storage(directory: directory)
        try storage.saveClusters([cluster])
        let feed = FakeFeed()
        let store = StatusStore(
            storage: storage, notifier: Notifier(available: false),
            fetch: { site in try await feed.documents(for: site) },
            runSSH: { [ssh] host, _, _ in try await ssh.run(host: host) },
            inspectCertificate: { _ in nil }
        )
        await store.refresh(manual: false)
        await store.refreshJobs(manual: false)
        #expect(await feed.requests.isEmpty)
        #expect(store.errors.isEmpty)
        #expect(store.statuses.isEmpty)
        #expect(store.menuBarState == .unknown)
        // No certificate configured means a plain key login, which is allowed.
        #expect(await ssh.calls == ["lab"])
        #expect(store.jobs["Lab cluster"]?.running == 1)
    }

    @Test func aJobsOnlyClusterMustHaveAnSSHHost() async throws {
        let store = try makeStore(clusters: [])
        let noHost = Cluster(name: "Lab", site: nil, match: [])
        #expect(store.validationError(for: noHost, replacing: nil) != nil)
        let withHost = Cluster(name: "Lab", site: nil, match: [], sshHost: "lab")
        #expect(store.validationError(for: withHost, replacing: nil) == nil)
    }

    @Test func theCertificateMarginIsASetting() async throws {
        let store = try makeStore(clusters: [cluster("JUPITER", host: "jupiter")], hoursLeft: 1.5)
        store.preferences.jobs.certificateMarginMinutes = 60
        await store.refreshJobs(manual: false)
        #expect(await ssh.calls == ["jupiter"])
        #expect(store.jobNotes["JUPITER"] == nil)
    }

    @Test func theCheckIntervalIsASetting() async throws {
        let store = try makeStore(clusters: [cluster("JUPITER", host: "jupiter")])
        #expect(store.preferences.jobsPolicy.interval == 600)
        store.preferences.jobs.checkMinutes = 30
        store.preferences.manualRefreshSeconds = 300
        #expect(store.preferences.jobsPolicy == RefreshPolicy(interval: 1800, manualMinimum: 300, maxBackoff: 3600))
        #expect(store.storage.loadPreferences().jobs.checkMinutes == 30)
    }

    @Test func hostsThatLookLikeOptionsAreRejectedBeforeSaving() async throws {
        let store = try makeStore(clusters: [])
        #expect(store.validationError(for: cluster("X", host: "-oProxyCommand=evil"), replacing: nil) != nil)
        #expect(store.validationError(for: cluster("X", host: "jupiter"), replacing: nil) == nil)
    }
}

@MainActor
@Suite struct PauseTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: "hpcbar-\(UUID().uuidString)")
    private let feed = FakeFeed()
    private let ssh = FakeSSH()

    private func makeStore() throws -> StatusStore {
        let storage = Storage(directory: directory)
        try storage.saveClusters([Cluster(name: "JUPITER", site: "jsc", match: ["JUPITER"], sshHost: "jupiter")])
        return StatusStore(
            storage: storage, notifier: Notifier(available: false),
            fetch: { [feed] site in try await feed.documents(for: site) },
            runSSH: { [ssh] host, _, _ in try await ssh.run(host: host) },
            inspectCertificate: { _ in nil }
        )
    }

    @Test func nothingIsContactedWhilePaused() async throws {
        let store = try makeStore()
        store.pause(until: nil)
        #expect(store.isPaused)
        await store.refresh(manual: false)
        await store.refresh(manual: true)
        await store.refreshJobs(manual: true)
        #expect(await feed.requests.isEmpty)
        #expect(await ssh.calls.isEmpty)
    }

    @Test func resumingFetchesAgain() async throws {
        let store = try makeStore()
        store.pause(until: .now.addingTimeInterval(3600))
        await store.refresh(manual: false)
        await store.resume()
        #expect(!store.isPaused)
        #expect(await feed.requests == ["jsc"])
    }

    @Test func aTimedPauseEndsByItself() async throws {
        let store = try makeStore()
        store.pause(until: .now.addingTimeInterval(-1))
        await store.refresh(manual: false)
        #expect(!store.isPaused)
        #expect(store.preferences.pausedUntil == nil)
        #expect(await feed.requests == ["jsc"])
    }

    @Test func thePauseSurvivesARelaunch() async throws {
        let store = try makeStore()
        store.pause(until: nil)
        #expect(store.storage.loadPreferences().isPaused(at: .now))
        let timed = Date(timeIntervalSince1970: 1_800_000_000)
        store.pause(until: timed)
        #expect(store.storage.loadPreferences().pausedUntil == timed)
    }
}

/// Health and maintenance on two endpoints, as LUMI and NERSC publish them.
private struct TwoPartFormat: FeedFormat {
    let summary = "Health and maintenance"
    let matchTarget = "system names"
    let emptyText = "Nothing reported"

    func requests(for feed: URL) -> [URL] {
        [feed.appending(path: "status"), feed.appending(path: "maintenance")]
    }

    func parse(_ documents: [Data], for cluster: Cluster, now: Date) throws -> ClusterStatus {
        let word = String(decoding: try documents.document(0), as: UTF8.self)
        let title = String(decoding: try documents.document(1), as: UTF8.self)
        return ClusterStatus(
            services: Health(keyword: word).map { [ServiceStatus(name: cluster.name, health: $0)] } ?? [],
            maintenances: [Maintenance(title: title, start: now.addingTimeInterval(3600))],
            fetchedAt: now
        )
    }
}

private actor Downloads {
    private(set) var sites: [String] = []
    func record(_ id: String) { sites.append(id) }
}

@MainActor
@Suite struct CatalogStoreTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: "hpcbar-\(UUID().uuidString)")
    private let downloads = Downloads()
    private let catalog = Catalog(sites: [
        Site(
            id: "twopart", name: "Two Part", country: "Nowhere", format: TwoPartFormat(),
            feed: "https://status.example.org/api", statusPage: "https://status.example.org/", clusters: ["Alpha"]
        )
    ])

    private func makeStore(clusters: [Cluster], documents: [String]) throws -> StatusStore {
        let storage = Storage(directory: directory)
        try storage.saveClusters(clusters)
        return StatusStore(storage: storage, notifier: Notifier(available: false), catalog: catalog) {
            [downloads] site in
            await downloads.record(site.id)
            return documents.map { Data($0.utf8) }
        }
    }

    @Test func aSiteWithTwoEndpointsIsDownloadedOnceAndParsedTogether() async throws {
        #expect(catalog.sites[0].requests.map(\.lastPathComponent) == ["status", "maintenance"])
        let clusters = ["Alpha", "Beta"].map { Cluster(name: $0, site: "twopart", match: [$0]) }
        let store = try makeStore(clusters: clusters, documents: ["degraded_performance", "Cooling work"])
        await store.refresh(manual: false)
        #expect(await downloads.sites == ["twopart"])
        #expect(store.statuses["Alpha"]?.health == .degraded)
        #expect(store.statuses["Beta"]?.nextMaintenance?.title == "Cooling work")
    }

    @Test func anIncompleteDownloadIsAFeedError() async throws {
        let cluster = Cluster(name: "Alpha", site: "twopart", match: ["Alpha"])
        let store = try makeStore(clusters: [cluster], documents: ["operational"])
        await store.refresh(manual: false)
        #expect(store.statuses["Alpha"] == nil)
        #expect(store.feedError(for: cluster) != nil)
    }

    @Test func anUnknownSiteIsReportedAndNeverRequested() async throws {
        let cluster = Cluster(name: "Old", site: "gone", match: ["Old"])
        let store = try makeStore(clusters: [cluster], documents: [])
        await store.refresh(manual: false)
        #expect(await downloads.sites.isEmpty)
        #expect(store.feedError(for: cluster)?.contains("gone") == true)
        #expect(store.validationError(for: cluster, replacing: "Old") != nil)
    }
}

/// Holds every download until all the expected ones have started, which only happens when
/// they run at the same time.
private actor Gate {
    private let expected: Int
    private var waiting: [CheckedContinuation<Void, Never>] = []
    /// The `Site.id` of each download, in the order they started.
    private(set) var started: [String] = []

    init(expecting expected: Int) {
        self.expected = expected
    }

    func enter(_ id: String) async {
        started.append(id)
        guard started.count < expected else {
            for continuation in waiting { continuation.resume() }
            waiting = []
            return
        }
        await withCheckedContinuation { waiting.append($0) }
    }
}

@MainActor
@Suite struct ParallelDownloadTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: "hpcbar-\(UUID().uuidString)")
    private let catalog = Catalog(
        sites: ["first", "second", "third"].map { id in
            Site(
                id: id, name: id, country: "Nowhere", format: TwoPartFormat(),
                feed: "https://\(id).example.org/api", statusPage: "https://\(id).example.org/", clusters: []
            )
        })

    /// With one download after another the first would wait for the others for ever, so the
    /// time limit is what fails this test.
    @Test(.timeLimit(.minutes(1))) func feedsAreDownloadedAtTheSameTime() async throws {
        let storage = Storage(directory: directory)
        try storage.saveClusters(catalog.sites.map { Cluster(name: $0.id, site: $0.id, match: [$0.id]) })
        let gate = Gate(expecting: 3)
        let store = StatusStore(storage: storage, notifier: Notifier(available: false), catalog: catalog) { site in
            await gate.enter(site.id)
            if site.id == "second" { throw FeedError(message: "offline") }
            return [Data("operational".utf8), Data("Work at \(site.id)".utf8)]
        }
        await store.refresh(manual: false)
        #expect(await gate.started.sorted() == ["first", "second", "third"])
        // Each result went to its own site, whichever answered first.
        #expect(store.statuses["first"]?.nextMaintenance?.title == "Work at first")
        #expect(store.statuses["third"]?.nextMaintenance?.title == "Work at third")
        #expect(store.statuses["second"] == nil)
        #expect(Array(store.errors.keys) == ["second"])

        // Nothing is due again straight away, the failed feed included.
        await store.refresh(manual: false)
        #expect(await gate.started.count == 3)
    }
}

@MainActor
@Suite struct KnownClusterTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: "hpcbar-\(UUID().uuidString)")
    private let feed = FakeFeed()

    private func makeStore(clusters: [Cluster]) throws -> StatusStore {
        let storage = Storage(directory: directory)
        try storage.saveClusters(clusters)
        return StatusStore(storage: storage, notifier: Notifier(available: false)) { [feed] site in
            try await feed.documents(for: site)
        }
    }

    private func juwels() throws -> (site: Site, known: KnownCluster) {
        let site = try #require(Catalog.builtIn.site("jsc"))
        return (site, try #require(site.clusters.first { $0.name == "JUWELS" }))
    }

    @Test func switchingOnAddsTheClusterReadyToUse() async throws {
        let (site, known) = try juwels()
        let store = try makeStore(clusters: [])
        #expect(!store.isShown(known))
        await store.setKnownCluster(known, at: site, shown: true)
        #expect(store.isShown(known))
        #expect(
            store.clusters == [Cluster(name: "JUWELS", site: "jsc", match: ["JUWELS"], statusPage: site.statusPage)])
        #expect(store.statuses["JUWELS"]?.health == .down)
        #expect(try Storage(directory: directory).loadClusters() == store.clusters)
    }

    @Test func switchingOffRemovesAnUntouchedCluster() async throws {
        let (site, known) = try juwels()
        let store = try makeStore(clusters: [site.cluster(known)])
        await store.setKnownCluster(known, at: site, shown: false)
        #expect(store.clusters.isEmpty)
    }

    @Test func switchingOffKeepsSSHDetailsAndSwitchingOnBringsThemBack() async throws {
        let (site, known) = try juwels()
        var cluster = site.cluster(known)
        cluster.sshHost = "juwels"
        let store = try makeStore(clusters: [cluster])
        await store.setKnownCluster(known, at: site, shown: false)
        #expect(store.clusters.map(\.isEnabled) == [false])
        #expect(!store.isShown(known))
        await store.setKnownCluster(known, at: site, shown: true)
        #expect(store.clusters == [cluster])
    }
}

/// Status pages and login nodes that answer only when the test says so, on a clock the test
/// moves, and a record of every notification.
@MainActor
private final class Stage {
    var time = Date.now
    /// What macOS would say about the network. Finished never, as in the app.
    let network = AsyncStream<Bool>.makeStream()

    /// How often each site and login node was asked.
    private(set) var asked: [String: Int] = [:]
    /// The word each site's status page shows.
    var health: [String: String] = [:]
    private(set) var posted: [String] = []
    private var held: Set<String> = []
    private var waiting: [String: CheckedContinuation<Void, Never>] = [:]

    /// The next answer of `id`, a site or a login node, waits for `release`.
    func hold(_ id: String) { held.insert(id) }

    func release(_ id: String) {
        held.remove(id)
        waiting.removeValue(forKey: id)?.resume()
    }

    func answer(_ id: String) async -> String {
        asked[id, default: 0] += 1
        if held.contains(id) { await withCheckedContinuation { waiting[id] = $0 } }
        return health[id] ?? "operational"
    }

    func post(_ title: String) { posted.append(title) }

    /// Lets everything else run until `condition` holds. Gives up when the test's time limit
    /// is reached, so that the expectation after it fails instead of the test never ending.
    func wait(until condition: () -> Bool) async {
        while !condition(), !Task.isCancelled { await Task.yield() }
    }
}

/// What happens while some feeds and login nodes have answered and others have not.
@MainActor
@Suite(.timeLimit(.minutes(1))) struct OverlappingRefreshTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: "hpcbar-\(UUID().uuidString)")
    private let stage = Stage()
    private let catalog = Catalog(
        sites: ["first", "second"].map { id in
            Site(
                id: id, name: id, country: "Nowhere", format: TwoPartFormat(),
                feed: "https://\(id).example.org/api", statusPage: "https://\(id).example.org/", clusters: []
            )
        })

    /// Alpha and Beta share the first site, Gamma is at the second and has a login node.
    private let alpha = Cluster(name: "Alpha", site: "first", match: ["Alpha"])
    private let beta = Cluster(name: "Beta", site: "first", match: ["Beta"])
    private let gamma = Cluster(name: "Gamma", site: "second", match: ["Gamma"], sshHost: "gamma")

    private func makeStore(clusters: [Cluster]? = nil) throws -> StatusStore {
        let storage = Storage(directory: directory)
        try storage.saveClusters(clusters ?? [alpha, beta, gamma])
        let store = StatusStore(
            storage: storage, notifier: Notifier(available: false) { [stage] title, _ in stage.post(title) },
            catalog: catalog,
            fetch: { [stage] site in
                let word = await stage.answer(site.id)
                if word == "offline" { throw FeedError(message: word) }
                return [Data(word.utf8), Data("Work".utf8)]
            },
            runSSH: { [stage] host, _, _ in
                _ = await stage.answer(host)
                return "@@HPCBAR-BEGIN@@\n1|RUNNING|gpu|1:00:00|N/A|None|train\n@@HPCBAR-END@@\n"
            },
            clock: { [stage] in stage.time }, network: { [stream = stage.network.stream] in stream }
        )
        store.preferences.notifications.enabled = true
        store.preferences.notifications.disabledKinds.insert(.maintenanceScheduled)
        return store
    }

    /// A store that has read every feed as operational, with all of them due again and now down.
    private func makeStoreBeforeOutage() async throws -> StatusStore {
        let store = try makeStore()
        await store.refresh(manual: false)
        stage.time += 3600
        stage.health = ["first": "down", "second": "down"]
        return store
    }

    @Test(arguments: [false, true]) func jobsAreShownWhileAFeedHasNotAnswered(manual: Bool) async throws {
        let store = try makeStore()
        stage.hold("second")
        let refresh = Task { await store.refreshAll(manual: manual) }
        await stage.wait { store.jobs["Gamma"] != nil && !store.isRefreshingJobs }
        #expect(store.jobs["Gamma"]?.running == 1)
        #expect(store.isRefreshing)
        #expect(store.activity.feeds.map(\.id) == ["second"])
        #expect(store.statuses["Gamma"] == nil)

        stage.release("second")
        #expect(await refresh.value)
        #expect(store.statuses["Gamma"]?.health == .ok)
        #expect(!store.isRefreshing)
        // Neither half is due again.
        #expect(await store.refreshAll(manual: manual) == false)
    }

    /// A started store that has been told there is no network before anything was asked.
    private func makeOfflineStore() async throws -> StatusStore {
        let store = try makeStore()
        stage.network.continuation.yield(false)
        store.start()
        await stage.wait { store.isOffline }
        return store
    }

    @Test func nothingIsContactedWhileOffline() async throws {
        let store = try await makeOfflineStore()
        await store.refresh(manual: false)
        #expect(await store.refreshAll(manual: true) == false)
        // Offline is no reason to say when to press again.
        #expect(await store.refreshOnDemand() == nil)
        await store.setCluster(named: "Beta", enabled: false)
        await store.setCluster(named: "Beta", enabled: true)
        #expect(stage.asked.isEmpty)
        // One message for the whole app, none on the cards, and nothing left spinning.
        #expect(store.errors.isEmpty && store.jobNotes.isEmpty)
        #expect(!store.isRefreshing && !store.isRefreshingJobs && store.activity.isEmpty)
    }

    /// In the background the feeds go on by themselves, the login nodes never.
    @Test func theFeedsGoOnWhenTheNetworkReturns() async throws {
        let store = try await makeOfflineStore()
        stage.network.continuation.yield(true)
        await stage.wait { store.statuses.count == 3 && !store.isRefreshing }
        #expect(!store.isOffline)
        #expect(stage.asked == ["first": 1, "second": 1])
        // Coming and going makes nothing due earlier.
        for isOnline in [false, true, false, true] {
            stage.network.continuation.yield(isOnline)
            await stage.wait { store.isOffline != isOnline }
        }
        for _ in 0..<100 { await Task.yield() }
        #expect(stage.asked == ["first": 1, "second": 1])
    }

    /// A Mac that has just woken up, and a user who was faster than its network.
    @Test func aMenuOpenedOfflineGetsItsJobsWhenTheNetworkReturns() async throws {
        let store = try await makeOfflineStore()
        await store.refreshAll(manual: false)
        #expect(stage.asked.isEmpty)
        stage.network.continuation.yield(true)
        await stage.wait { store.jobs["Gamma"] != nil && store.statuses.count == 3 && !store.isRefreshing }
        #expect(stage.asked == ["first": 1, "second": 1, "gamma": 1])

        // One opening asks once: the next return of the network is the background's again.
        stage.time += 3600
        stage.network.continuation.yield(false)
        await stage.wait { store.isOffline }
        stage.network.continuation.yield(true)
        await stage.wait { stage.asked["second"] == 2 && !store.isRefreshing }
        for _ in 0..<100 { await Task.yield() }
        #expect(stage.asked["gamma"] == 1)
    }

    /// Wi-Fi that drops again while the certificate is checked, before the login node was asked.
    @Test func aFlickeringNetworkDoesNotLoseTheJobsOfAnOpenMenu() async throws {
        var cluster = gamma
        cluster.certificate = "agent:gamma"
        let storage = Storage(directory: directory)
        try storage.saveClusters([cluster])
        let network = stage.network.continuation
        let dropsNext = OSAllocatedUnfairLock(initialState: false)
        let droppedCheckEnded = OSAllocatedUnfairLock(initialState: false)
        let expiry = stage.time + 8 * 3600
        let store = StatusStore(
            storage: storage, notifier: Notifier(available: false), catalog: catalog,
            fetch: { [stage] site in [Data(await stage.answer(site.id).utf8), Data("Work".utf8)] },
            runSSH: { [stage] host, _, _ in
                _ = await stage.answer(host)
                return "@@HPCBAR-BEGIN@@\n1|RUNNING|gpu|1:00:00|N/A|None|train\n@@HPCBAR-END@@\n"
            },
            inspectCertificate: { _ in
                if dropsNext.withLock({ drops in
                    defer { drops = false }; return drops
                }) {
                    network.yield(false)
                    Thread.sleep(forTimeInterval: 0.1)
                    droppedCheckEnded.withLock { $0 = true }
                }
                return .until(expiry)
            },
            fingerprintCertificate: { _ in nil },
            clock: { [stage] in stage.time }, network: { [stream = stage.network.stream] in stream }
        )
        network.yield(false)
        store.start()
        await stage.wait { store.isOffline }
        await store.refreshAll(manual: false)

        stage.time += 60
        dropsNext.withLock { $0 = true }
        network.yield(true)
        await stage.wait { !store.isOffline }
        await stage.wait { store.isOffline && droppedCheckEnded.withLock { $0 } }
        for _ in 0..<1000 { await Task.yield() }
        #expect(stage.asked["gamma"] == nil)
        network.yield(true)
        await stage.wait { store.jobs["Gamma"] != nil }
        #expect(stage.asked["gamma"] == 1)
    }

    @Test func aMenuClosedBeforeTheNetworkReturnsAsksNoLoginNode() async throws {
        let store = try await makeOfflineStore()
        await store.refreshAll(manual: false)
        store.menuClosed()
        stage.network.continuation.yield(true)
        await stage.wait { store.statuses.count == 3 && !store.isRefreshing }
        for _ in 0..<100 { await Task.yield() }
        #expect(stage.asked == ["first": 1, "second": 1])
    }

    @Test func aPauseHoldsWhenTheNetworkReturns() async throws {
        let store = try await makeOfflineStore()
        await store.refreshAll(manual: false)
        store.pause(until: nil)
        stage.network.continuation.yield(true)
        await stage.wait { !store.isOffline }
        for _ in 0..<100 { await Task.yield() }
        #expect(stage.asked.isEmpty)
    }

    /// The editor refuses it, but `clusters.json` can be edited by hand.
    @Test func aClusterListedTwiceIsToldAboutOnce() async throws {
        let store = try makeStore(clusters: [alpha, alpha])
        await store.refresh(manual: false)
        stage.time += 3600
        stage.health = ["first": "down"]
        await store.refresh(manual: false)
        #expect(stage.posted == ["Alpha: \(Health.down.label)"])
    }

    @Test func refreshingOnDemandCountsWhicheverHalfWasContacted() async throws {
        let store = try makeStore()
        await store.refresh(manual: false)
        // Only the login node is left to contact.
        #expect(await store.refreshOnDemand() == nil)
        #expect(store.jobs["Gamma"] != nil)
        #expect(await store.refreshOnDemand() != nil)
        // Paused is no reason to say when to press again.
        store.pause(until: nil)
        #expect(await store.refreshOnDemand() == nil)
    }

    @Test func eachSiteIsShownAsItAnswers() async throws {
        let store = try makeStore()
        stage.health["first"] = "offline"
        stage.hold("first")
        let refresh = Task { await store.refresh(manual: false) }
        await stage.wait { store.statuses["Gamma"] != nil }
        #expect(store.statuses["Gamma"]?.health == .ok)
        #expect(store.activity.feeds.map(\.id) == ["first"])
        #expect(store.isRefreshing)
        #expect(store.errors.isEmpty)

        stage.release("first")
        await refresh.value
        #expect(store.errors == ["first": "offline"])
        #expect(!store.isRefreshing)
        #expect(store.storage.loadCache().statuses.keys.sorted() == ["Gamma"])
    }

    @Test(arguments: [["first", "second"], ["second", "first"]])
    func notificationsComeTogetherInCatalogOrder(answering order: [String]) async throws {
        let store = try await makeStoreBeforeOutage()
        order.forEach(stage.hold)
        let refresh = Task { await store.refresh(manual: false) }
        await stage.wait { store.activity.feeds.count == 2 }
        stage.release(order[0])
        await stage.wait { store.activity.feeds.map(\.id) == [order[1]] }
        #expect(stage.posted.isEmpty)
        stage.release(order[1])
        await refresh.value
        let down = Health.down.label
        #expect(stage.posted == ["Alpha: \(down)", "Beta: \(down)", "Gamma: \(down)"])

        // Nothing is told twice.
        stage.time += 3600
        await store.refresh(manual: false)
        #expect(stage.posted.count == 3)
    }

    /// Alpha is hidden after its site answered, Gamma before.
    @Test func aClusterHiddenDuringARefreshStaysQuietAndForgotten() async throws {
        let store = try await makeStoreBeforeOutage()
        stage.hold("second")
        let refresh = Task { await store.refresh(manual: false) }
        await stage.wait { store.statuses["Alpha"]?.health == .down }
        await store.setCluster(named: "Alpha", enabled: false)
        await store.setCluster(named: "Gamma", enabled: false)
        stage.release("second")
        await refresh.value
        #expect(stage.posted == ["Beta: \(Health.down.label)"])
        #expect(store.statuses.keys.sorted() == ["Beta"])
        #expect(store.storage.loadCache().statuses.keys.sorted() == ["Beta"])
    }

    /// Editing reads the feeds in memory again. The change is still told once, under the new
    /// name, and by the notification settings at the end of the refresh.
    @Test func editingDuringARefreshNeitherLosesNorRepeatsANotification() async throws {
        let store = try await makeStoreBeforeOutage()
        stage.hold("second")
        let refresh = Task { await store.refresh(manual: false) }
        await stage.wait { store.statuses["Alpha"]?.health == .down }
        var renamed = alpha
        renamed.name = "Omega"
        await store.saveCluster(renamed, replacing: "Alpha")
        #expect(store.statuses["Omega"]?.health == .down)
        #expect(store.statuses["Alpha"] == nil)
        store.preferences.notifications.mutedClusters = ["Beta"]
        stage.release("second")
        await refresh.value
        let down = Health.down.label
        #expect(stage.posted == ["Omega: \(down)", "Gamma: \(down)"])
    }

    /// Quitting before the notifications went out must not lose them: what is saved until then
    /// is what they are compared with.
    @Test func jobsSavedDuringARefreshDoNotSaveAnUnannouncedStatus() async throws {
        let store = try await makeStoreBeforeOutage()
        let firstRead = store.storage.loadCache().lastAttempt
        stage.hold("second")
        stage.hold("gamma")
        let refresh = Task { await store.refreshAll(manual: false) }
        await stage.wait { store.statuses["Alpha"]?.health == .down }
        stage.release("gamma")
        await stage.wait { store.jobs["Gamma"] != nil && !store.isRefreshingJobs }
        let saved = store.storage.loadCache()
        #expect(saved.jobs["Gamma"]?.running == 1)
        #expect(saved.statuses["Alpha"]?.health == .ok)
        // Nor that the feeds were read, or a relaunch would show the old status for a while.
        #expect(saved.lastAttempt == firstRead)

        stage.release("second")
        #expect(await refresh.value)
        #expect(stage.posted.count == 3)
        #expect(store.storage.loadCache().statuses["Alpha"]?.health == .down)
        #expect(store.storage.loadCache().lastAttempt != firstRead)
    }

    @Test func theClockIsCurrentAfterASlowRefresh() async throws {
        let store = try makeStore()
        stage.hold("second")
        let refresh = Task { await store.refreshAll(manual: false) }
        await stage.wait { store.jobs["Gamma"] != nil && !store.isRefreshingJobs }
        stage.time += 50
        stage.release("second")
        #expect(await refresh.value)
        #expect(store.now == stage.time)
    }
}

/// Answers as an SSH agent does, and notes how often it was asked and whether two checks ran
/// at the same time.
private final class FakeAgent: @unchecked Sendable {
    private let lock = NSLock()
    private var expiry: Date
    private var running = 0
    private(set) var inspections = 0
    private(set) var overlapped = false

    init(expiry: Date) { self.expiry = expiry }

    func renew(until date: Date) { lock.withLock { expiry = date } }

    func inspect() -> CertificateValidity {
        lock.withLock {
            inspections += 1
            running += 1
            if running > 1 { overlapped = true }
        }
        // Long enough that a second check started meanwhile would be seen.
        Thread.sleep(forTimeInterval: 0.02)
        return lock.withLock {
            running -= 1
            return .until(expiry)
        }
    }
}

@MainActor
@Suite struct OverlappingCertificateCheckTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: "hpcbar-\(UUID().uuidString)")
    private let stage = Stage()
    private let ssh = FakeSSH()
    private let agent: FakeAgent

    init() { agent = FakeAgent(expiry: stage.time + 8 * 3600) }

    private func makeStore() throws -> StatusStore {
        let storage = Storage(directory: directory)
        try storage.saveClusters([
            Cluster(name: "JUPITER", site: "jsc", match: ["JUPITER"], certificate: "agent:jsc", sshHost: "jupiter")
        ])
        return StatusStore(
            storage: storage, notifier: Notifier(available: false),
            fetch: { _ in throw FeedError(message: "offline") },
            runSSH: { [ssh] host, _, _ in try await ssh.run(host: host) },
            inspectCertificate: { [agent] _ in agent.inspect() },
            // An agent has no fingerprint, so only the age of its answer counts.
            fingerprintCertificate: { _ in nil },
            clock: { [stage] in stage.time }
        )
    }

    /// The feeds' background check may keep an answer that is a minute old. The jobs, asked for
    /// at the same time, must not: here the certificate was replaced by a shorter one since.
    @Test func jobsNeverRelyOnTheBackgroundCheckOfTheFeeds() async throws {
        let store = try makeStore()
        await store.refresh(manual: false)
        #expect(agent.inspections == 1)
        stage.time += 60
        agent.renew(until: stage.time + 3600)
        await store.refreshAll(manual: false)
        #expect(agent.inspections == 2)
        #expect(await ssh.calls.isEmpty)
        #expect(store.jobNotes["JUPITER"]?.contains("expires soon") == true)
    }

    @Test func aFreshBackgroundCheckIsNotRepeated() async throws {
        let store = try makeStore()
        await store.refreshAll(manual: false)
        #expect(agent.inspections == 1)
        #expect(await ssh.calls == ["jupiter"])
    }

    /// Whoever arrives during the background check, however many and in whatever order, shares
    /// one check after it.
    @Test func manyCallersShareOneCheckOnDemand() async throws {
        let store = try makeStore()
        await store.refresh(manual: false)
        stage.time += 60
        agent.renew(until: stage.time + 3600)
        let callers = (0..<12).map { index in
            Task {
                if index.isMultiple(of: 3) {
                    await store.refresh(manual: false)
                } else {
                    await store.refreshJobs(manual: index.isMultiple(of: 2))
                }
            }
        }
        for caller in callers { await caller.value }
        #expect(agent.inspections == 2)
        #expect(!agent.overlapped)
        #expect(await ssh.calls.isEmpty)

        // Nothing is left behind that would keep a later check from running.
        stage.time += 60
        agent.renew(until: stage.time + 8 * 3600)
        await store.refreshJobs(manual: true)
        #expect(agent.inspections == 3)
        #expect(await ssh.calls == ["jupiter"])
    }
}
