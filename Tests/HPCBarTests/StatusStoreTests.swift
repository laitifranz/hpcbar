import Foundation
import HPCBarCore
import Testing
@testable import HPCBar

/// Counts feed requests and serves a canned JSC response.
private actor FakeFeed {
    private(set) var requests: [Source] = []

    func data(for source: Source) throws -> Data {
        requests.append(source)
        guard source == .jsc else { throw FeedError(message: "offline") }
        return Data(
            """
            [{"name": "JUPITER Cluster", "health": 0, "next_maintenance": ""},
             {"name": "JUWELS Cluster", "health": 50, "next_maintenance": ""}]
            """.utf8)
    }
}

@MainActor
@Suite struct StatusStoreTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: "hpcbar-\(UUID().uuidString)")
    private let feed = FakeFeed()

    private func makeStore(clusters: [Cluster]) throws -> StatusStore {
        let storage = Storage(directory: directory)
        try storage.saveClusters(clusters)
        return StatusStore(storage: storage, notifier: Notifier(available: false)) { [feed] source in
            try await feed.data(for: source)
        }
    }

    private let jupiter = Cluster(name: "JUPITER", source: .jsc, match: ["JUPITER"])
    private let juwels = Cluster(name: "JUWELS", source: .jsc, match: ["JUWELS"])

    @Test func clustersSharingAFeedCostOneRequest() async throws {
        let store = try makeStore(clusters: [jupiter, juwels])
        await store.refresh(manual: false)
        #expect(await feed.requests == [.jsc])
        #expect(store.statuses["JUPITER"]?.health == .ok)
        #expect(store.statuses["JUWELS"]?.health == .down)
        #expect(store.overallHealth == .down)
    }

    @Test func repeatedRefreshesAreRateLimited() async throws {
        let store = try makeStore(clusters: [jupiter])
        await store.refresh(manual: false)
        await store.refresh(manual: false)
        await store.refresh(manual: true)
        #expect(await feed.requests == [.jsc])
    }

    @Test func addingAClusterOnAKnownFeedMakesNoRequest() async throws {
        let store = try makeStore(clusters: [jupiter])
        await store.refresh(manual: false)
        await store.saveCluster(juwels, replacing: nil)
        #expect(await feed.requests == [.jsc])
        #expect(store.statuses["JUWELS"]?.health == .down)
        #expect(try store.storage.loadClusters() == [jupiter, juwels])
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
        #expect(store.overallHealth == .ok)
        #expect(try store.storage.loadClusters() == [jupiter])
        #expect(store.storage.loadCache().statuses.keys.sorted() == ["JUPITER"])
    }

    @Test func validation() async throws {
        let store = try makeStore(clusters: [jupiter])
        #expect(store.validationError(for: Cluster(name: "", source: .jsc, match: []), replacing: nil) != nil)
        #expect(store.validationError(for: jupiter, replacing: nil) != nil)
        #expect(store.validationError(for: jupiter, replacing: "JUPITER") == nil)
        #expect(store.validationError(for: juwels, replacing: nil) == nil)
    }

    @Test func aFailingFeedKeepsOldDataAndReportsTheError() async throws {
        let store = try makeStore(clusters: [Cluster(name: "Leonardo", source: .cineca, match: ["Leonardo"])])
        await store.refresh(manual: false)
        #expect(store.errors[.cineca] == "offline")
        #expect(store.statuses["Leonardo"] == nil)
    }
}

@MainActor
@Suite struct HiddenClusterTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: "hpcbar-\(UUID().uuidString)")
    private let feed = FakeFeed()
    private let jupiter = Cluster(name: "JUPITER", source: .jsc, match: ["JUPITER"])
    private let juwels = Cluster(name: "JUWELS", source: .jsc, match: ["JUWELS"])

    private func makeStore(clusters: [Cluster]) throws -> StatusStore {
        let storage = Storage(directory: directory)
        try storage.saveClusters(clusters)
        return StatusStore(storage: storage, notifier: Notifier(available: false)) { [feed] source in
            try await feed.data(for: source)
        }
    }

    @Test func hidingKeepsTheClusterButStopsShowingIt() async throws {
        let store = try makeStore(clusters: [jupiter, juwels])
        await store.refresh(manual: false)
        await store.setCluster(named: "JUWELS", enabled: false)

        #expect(store.clusters.map(\.name) == ["JUPITER", "JUWELS"])
        #expect(store.visibleClusters == [jupiter])
        #expect(store.statuses["JUWELS"] == nil)
        #expect(store.overallHealth == .ok)
        #expect(try store.storage.loadClusters().map(\.isEnabled) == [true, false])
    }

    @Test func showingAgainReusesTheFeedInMemory() async throws {
        let store = try makeStore(clusters: [jupiter, juwels])
        await store.refresh(manual: false)
        await store.setCluster(named: "JUWELS", enabled: false)
        await store.setCluster(named: "JUWELS", enabled: true)
        #expect(await feed.requests == [.jsc])
        #expect(store.statuses["JUWELS"]?.health == .down)
    }

    @Test func aFeedUsedOnlyByHiddenClustersIsNotRequested() async throws {
        var hidden = Cluster(name: "Leonardo", source: .cineca, match: ["Leonardo"])
        hidden.isEnabled = false
        let store = try makeStore(clusters: [jupiter, hidden])
        await store.refresh(manual: false)
        #expect(await feed.requests == [.jsc])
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
            inspectCertificate: { _ in hoursLeft.map { .until(Date.now.addingTimeInterval($0 * 3600)) } }
        )
    }

    private func cluster(_ name: String, host: String?, certificate: String? = "~/.ssh/id-cert.pub") -> Cluster {
        Cluster(name: name, source: .jsc, match: [name], certificate: certificate, sshHost: host)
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
        let cluster = Cluster(name: "Lab cluster", source: .jobsOnly, match: [], sshHost: "lab")
        let storage = Storage(directory: directory)
        try storage.saveClusters([cluster])
        let feed = FakeFeed()
        let store = StatusStore(
            storage: storage, notifier: Notifier(available: false),
            fetch: { source in try await feed.data(for: source) },
            runSSH: { [ssh] host, _, _ in try await ssh.run(host: host) },
            inspectCertificate: { _ in nil }
        )
        await store.refresh(manual: false)
        await store.refreshJobs(manual: false)
        #expect(await feed.requests.isEmpty)
        #expect(store.errors.isEmpty)
        #expect(store.statuses.isEmpty)
        #expect(store.overallHealth == nil)
        // No certificate configured means a plain key login, which is allowed.
        #expect(await ssh.calls == ["lab"])
        #expect(store.jobs["Lab cluster"]?.running == 1)
    }

    @Test func aJobsOnlyClusterMustHaveAnSSHHost() async throws {
        let store = try makeStore(clusters: [])
        let noHost = Cluster(name: "Lab", source: .jobsOnly, match: [])
        #expect(store.validationError(for: noHost, replacing: nil) != nil)
        let withHost = Cluster(name: "Lab", source: .jobsOnly, match: [], sshHost: "lab")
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
        try storage.saveClusters([Cluster(name: "JUPITER", source: .jsc, match: ["JUPITER"], sshHost: "jupiter")])
        return StatusStore(
            storage: storage, notifier: Notifier(available: false),
            fetch: { [feed] source in try await feed.data(for: source) },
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
        #expect(await feed.requests == [.jsc])
    }

    @Test func aTimedPauseEndsByItself() async throws {
        let store = try makeStore()
        store.pause(until: .now.addingTimeInterval(-1))
        await store.refresh(manual: false)
        #expect(!store.isPaused)
        #expect(store.preferences.pausedUntil == nil)
        #expect(await feed.requests == [.jsc])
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
