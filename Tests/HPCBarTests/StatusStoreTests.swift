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
        return Data("""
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
