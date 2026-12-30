import AppKit
import HPCBarCore
import SwiftUI

/// Command-line aids for checking the UI without clicking through it.
///
/// - `HPCBar --snapshot <folder>` renders the menu, each settings pane at its size in the
///   settings window, the two sheets of the Clusters pane, the whole settings window and the
///   welcome window of the first launch to PNG files and exits. Most come from the saved data;
///   the menu with jobs, the paused menu, the menu with an outdated status, the menu in the
///   middle of a refresh, the menu without a network and the custom menu bar text come from made-up data. Nothing is requested and no SSH runs.
/// - `HPCBar --selftest-popover` opens the real popover, hides and shows clusters
///   and prints the popover's size at each step. It works on a temporary copy of
///   the data folder, so real settings are never touched.
@MainActor
enum DevTools {
    private static var retained: [Any] = []

    /// Returns true when a tool took over the launch.
    static func runIfRequested() -> Bool {
        let arguments = CommandLine.arguments
        if let index = arguments.firstIndex(of: "--snapshot"), arguments.indices.contains(index + 1) {
            let folder = URL(fileURLWithPath: arguments[index + 1], isDirectory: true)
            writeSnapshots(of: StatusStore(), to: folder)
            Task { @MainActor in
                await writeJobsSnapshot(to: folder)
                await writeOutdatedSnapshot(to: folder)
                await writeLoadingSnapshot(to: folder)
                await writeOfflineSnapshot(to: folder)
                exit(0)
            }
            return true
        }
        if arguments.contains("--selftest-popover") {
            selfTestPopover()
            return true
        }
        return false
    }

    // MARK: - Snapshots

    private static func writeSnapshots(of store: StatusStore, to folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        write(MenuView(store: store) {}, size: nil, to: folder.appending(path: "menu.png"))
        for pane in SettingsPane.allCases {
            write(pane, of: store, to: folder.appending(path: "\(fileName(of: pane)).png"))
        }
        write(
            ClusterEditor(store: store, original: nil) { [] }, size: nil, to: folder.appending(path: "editor.png"))
        write(
            ClusterEditor(store: store, original: nil) { ["jupiter", "leonardo"] }, size: nil,
            to: folder.appending(path: "editor-hosts.png"))
        write(ClusterBrowser(store: store) {}, size: nil, to: folder.appending(path: "browser.png"))
        write(SettingsWindow.make(store: store), to: folder.appending(path: "settings-window.png"))
        write(WelcomeWindow.make(store: store) {}, to: folder.appending(path: "welcome.png"))
    }

    /// The menu with made-up jobs, so the jobs layout can be checked without any SSH connection.
    private static func writeJobsSnapshot(to folder: URL) async {
        let directory = FileManager.default.temporaryDirectory.appending(path: "hpcbar-snapshot-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let storage = Storage(directory: directory)
        // The clusters of a new installation, so that no site is named here: the first with a
        // certificate, the last with one about to expire, any between with no jobs at all.
        var clusters = Cluster.defaults
        for index in clusters.indices { clusters[index].sshHost = "sample-\(index)" }
        if let last = clusters.indices.last {
            clusters[last].certificate = "expiring"
            clusters[0].certificate = last == 0 ? "expiring" : "sample"
        }
        let idleHosts = Set(clusters.dropFirst().dropLast().compactMap(\.sshHost))
        clusters.append(Cluster(name: "Lab cluster", site: nil, match: [], sshHost: "lab"))
        try? storage.saveClusters(clusters)
        // A status read a few minutes ago, so the cards show health above the jobs instead of
        // waiting for a first update: all operational, the first in a maintenance until two days on
        // and with another ahead.
        var cache = Cache()
        let fetched = Date.now.addingTimeInterval(-5 * 60)
        for cluster in Cluster.defaults {
            cache.statuses[cluster.name] = ClusterStatus(
                services: [ServiceStatus(name: cluster.name, health: .ok)], fetchedAt: fetched
            )
        }
        if let first = Cluster.defaults.first {
            let morning = Calendar.current.startOfDay(for: fetched.addingTimeInterval(7 * 86400))
            cache.statuses[first.name]?.maintenances = [
                Maintenance(
                    title: "Access suspended for a security update", start: fetched.addingTimeInterval(-86400),
                    end: morning.addingTimeInterval(-5 * 86400 + 18 * 3600),
                    details: "Login nodes, Data movers: Partial outage\nRunning jobs are not affected."),
                Maintenance(title: "Maintenance", start: morning.addingTimeInterval(8 * 3600)),
            ]
        }
        try? storage.saveCache(cache)
        let sample = """
            @@HPCBAR-BEGIN@@
            1|RUNNING|booster|05:12:00|N/A|None|train-vit-large-patch14-run3
            2|RUNNING|booster|00:42:10|N/A|None|eval
            3|PENDING|booster|12:00:00|N/A|Priority|sweep-lr
            4|PENDING|booster|12:00:00|N/A|Resources|sweep-wd
            5|PENDING|booster|12:00:00|N/A|Resources|sweep-bs
            6|PENDING|booster|12:00:00|N/A|Resources|sweep-seed
            @@HPCBAR-END@@
            """
        let store = StatusStore(
            storage: storage, notifier: Notifier(available: false),
            fetch: { _ in throw FeedError(message: "sample data") },
            runSSH: { host, _, _ in
                if idleHosts.contains(host) { return "@@HPCBAR-BEGIN@@\n@@HPCBAR-END@@\n" }
                return sample
            },
            inspectCertificate: { setting in
                .until(Date.now.addingTimeInterval(setting == "expiring" ? 3600 : 8 * 3600))
            }
        )
        await store.refreshJobs(manual: false)
        write(MenuView(store: store) {}, size: nil, to: folder.appending(path: "menu-jobs.png"))
        store.preferences.menuBar.style = .dots
        store.preferences.menuBar.text = .custom
        write(.menuBar, of: store, to: folder.appending(path: "menubar-custom.png"))
        store.pause(until: .now.addingTimeInterval(3600))
        write(MenuView(store: store) {}, size: nil, to: folder.appending(path: "menu-paused.png"))
    }

    /// The menu with a status read hours ago from a feed that has failed since, so the look of
    /// an outdated status can be checked without waiting for one.
    private static func writeOutdatedSnapshot(to folder: URL) async {
        let directory = FileManager.default.temporaryDirectory.appending(path: "hpcbar-snapshot-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let storage = Storage(directory: directory)
        let clusters = Array(Cluster.defaults.prefix(2))
        try? storage.saveClusters(clusters)
        var cache = Cache()
        let fetched = Date.now.addingTimeInterval(-3 * 3600)
        for (cluster, health) in zip(clusters, [Health.ok, .major]) {
            cache.statuses[cluster.name] = ClusterStatus(
                services: [ServiceStatus(name: cluster.name, health: health)], fetchedAt: fetched
            )
        }
        try? storage.saveCache(cache)
        let store = StatusStore(
            storage: storage, notifier: Notifier(available: false),
            fetch: { _ in throw FeedError(message: "sample data") }
        )
        await store.refresh(manual: false)
        write(MenuView(store: store) {}, size: nil, to: folder.appending(path: "menu-outdated.png"))
    }

    /// The menu while feeds and login nodes have not answered yet, so the footer that names
    /// them can be checked. The requests never finish; the store is thrown away.
    private static func writeLoadingSnapshot(to folder: URL) async {
        let directory = FileManager.default.temporaryDirectory.appending(path: "hpcbar-snapshot-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let storage = Storage(directory: directory)
        var clusters = Array(Cluster.defaults.prefix(2))
        for index in clusters.indices { clusters[index].sshHost = "sample-\(index)" }
        try? storage.saveClusters(clusters)
        let store = StatusStore(
            storage: storage, notifier: Notifier(available: false),
            fetch: { _ in
                try await Task.sleep(for: .seconds(60))
                throw FeedError(message: "sample data")
            },
            runSSH: { _, _, _ in
                try await Task.sleep(for: .seconds(60))
                throw SSHError(message: "sample data")
            }
        )
        let feeds = Task { await store.refresh(manual: false) }
        let jobs = Task { await store.refreshJobs(manual: false) }
        try? await Task.sleep(for: .milliseconds(300))
        write(MenuView(store: store) {}, size: nil, to: folder.appending(path: "menu-loading.png"))
        feeds.cancel()
        jobs.cancel()
    }

    /// The menu of a Mac without a network, with a status from before.
    private static func writeOfflineSnapshot(to folder: URL) async {
        let directory = FileManager.default.temporaryDirectory.appending(path: "hpcbar-snapshot-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let storage = Storage(directory: directory)
        let clusters = Array(Cluster.defaults.prefix(2))
        try? storage.saveClusters(clusters)
        var cache = Cache()
        for cluster in clusters {
            cache.statuses[cluster.name] = ClusterStatus(
                services: [ServiceStatus(name: cluster.name, health: .ok)],
                fetchedAt: Date.now.addingTimeInterval(-20 * 60)
            )
        }
        try? storage.saveCache(cache)
        let store = StatusStore(
            storage: storage, notifier: Notifier(available: false),
            fetch: { _ in throw FeedError(message: "sample data") },
            network: { AsyncStream { $0.yield(false) } }
        )
        store.start()
        try? await Task.sleep(for: .milliseconds(100))
        write(MenuView(store: store) {}, size: nil, to: folder.appending(path: "menu-offline.png"))
    }

    /// A real window with its title bar and toolbar, drawn far off screen.
    private static func write(_ window: NSWindow, to url: URL) {
        window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        window.orderFrontRegardless()
        RunLoop.main.run(until: .now.addingTimeInterval(0.6))
        defer { window.close() }
        guard let frame = window.contentView?.superview,
            let bitmap = frame.bitmapImageRepForCachingDisplay(in: frame.bounds)
        else { return }
        frame.cacheDisplay(in: frame.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: url)
    }

    private static func fileName(of pane: SettingsPane) -> String {
        switch pane {
        case .general: "general"
        case .menuBar: "menubar"
        case .clusters: "clusters"
        case .jobs: "jobs"
        case .notifications: "notifications"
        case .about: "about"
        }
    }

    /// A settings pane at the size the settings window gives it.
    private static func write(_ pane: SettingsPane, of store: StatusStore, to url: URL) {
        write(pane.view(store: store), size: pane.size, to: url)
    }

    /// With no size, the view is drawn at the size it asks for.
    private static func write(_ view: some View, size: CGSize?, to url: URL) {
        let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        host.frame = NSRect(origin: .zero, size: size ?? host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        // Give SwiftUI a few run loop turns to lay out lists and forms.
        RunLoop.main.run(until: .now.addingTimeInterval(0.4))
        host.layoutSubtreeIfNeeded()
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: url)
    }

    // MARK: - Popover self-test

    private static func selfTestPopover() {
        let copy = FileManager.default.temporaryDirectory.appending(path: "hpcbar-selftest-\(UUID().uuidString)")
        try? FileManager.default.copyItem(at: Storage().directory, to: copy)
        // No network and no SSH: the test only cares about layout, and uses whatever the cache
        // holds. Opening the popover asks for jobs, so the SSH runner is replaced too.
        let store = StatusStore(
            storage: Storage(directory: copy), notifier: Notifier(available: false),
            fetch: { _ in throw FeedError(message: "self-test") },
            runSSH: { _, _, _ in throw SSHError(message: "self-test") })
        let controller = StatusItemController(store: store)
        retained = [store, controller]

        Task { @MainActor in
            @MainActor func pause() async { try? await Task.sleep(for: .seconds(0.8)) }
            @MainActor func report(_ label: String) {
                let size = controller.popover.contentViewController?.view.frame.size ?? .zero
                print(
                    "\(label): \(store.visibleClusters.count) visible, popover shown=\(controller.popover.isShown) \(Int(size.width))x\(Int(size.height))"
                )
            }
            let screen = NSScreen.main?.visibleFrame.height ?? 0
            print("screen: \(Int(screen)) usable, list capped at \(Int(MenuView.listHeight(fitting: NSScreen.main)))")
            let names = store.clusters.map(\.name)
            for name in names { await store.setCluster(named: name, enabled: true) }
            await pause()

            controller.toggle(nil); await pause(); report("open, all shown")
            controller.toggle(nil); await pause()

            for name in names.dropFirst() { await store.setCluster(named: name, enabled: false) }
            controller.toggle(nil); await pause(); report("reopened after hiding while closed")

            for name in names.dropFirst() { await store.setCluster(named: name, enabled: true) }
            await pause(); report("showed all again while open")

            if let last = names.last { await store.setCluster(named: last, enabled: false) }
            await pause(); report("hid one while open")

            try? FileManager.default.removeItem(at: copy)
            exit(0)
        }
    }
}
