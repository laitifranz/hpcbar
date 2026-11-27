import AppKit
import HPCBarCore
import SwiftUI

/// Command-line aids for checking the UI without clicking through it.
///
/// - `HPCBar --snapshot <folder>` renders the menu and each settings pane to PNG
///   files from cached data and exits.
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
            writeSnapshots(of: StatusStore(), to: URL(fileURLWithPath: arguments[index + 1], isDirectory: true))
            exit(0)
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
        let paneSize = CGSize(width: 520, height: 460)
        write(MenuView(store: store) {}, size: nil, to: folder.appending(path: "menu.png"))
        write(GeneralPane(store: store), size: paneSize, to: folder.appending(path: "general.png"))
        write(ClustersPane(store: store), size: paneSize, to: folder.appending(path: "clusters.png"))
        write(NotificationsPane(store: store), size: paneSize, to: folder.appending(path: "notifications.png"))
        write(AboutPane(store: store), size: paneSize, to: folder.appending(path: "about.png"))
        write(ClusterEditor(store: store, original: nil), size: nil, to: folder.appending(path: "editor.png"))
    }

    private static func write(_ view: some View, size: CGSize?, to url: URL) {
        let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        host.frame = NSRect(origin: .zero, size: size ?? host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        // Give SwiftUI a few run loop turns to lay out lists and forms.
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        host.layoutSubtreeIfNeeded()
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: url)
    }

    // MARK: - Popover self-test

    private static func selfTestPopover() {
        let copy = FileManager.default.temporaryDirectory.appending(path: "hpcbar-selftest-\(UUID().uuidString)")
        try? FileManager.default.copyItem(at: Storage().directory, to: copy)
        // No network: the test only cares about layout, and uses whatever the cache holds.
        let store = StatusStore(storage: Storage(directory: copy), notifier: Notifier(available: false)) { _ in
            throw FeedError(message: "self-test")
        }
        let controller = StatusItemController(store: store)
        retained = [store, controller]

        Task { @MainActor in
            @MainActor func pause() async { try? await Task.sleep(for: .seconds(0.8)) }
            @MainActor func report(_ label: String) {
                let size = controller.popover.contentViewController?.view.frame.size ?? .zero
                print("\(label): \(store.visibleClusters.count) visible, popover shown=\(controller.popover.isShown) \(Int(size.width))x\(Int(size.height))")
            }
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
