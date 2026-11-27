import AppKit
import HPCBarCore
import SwiftUI

@main
struct HPCBarApp: App {
    @State private var store: StatusStore

    init() {
        let store = StatusStore()
        // Development aid: `HPCBar --snapshot <folder>` renders the menu and each
        // settings pane from cached data to PNG files and exits, with no network request.
        if let folder = Self.argument(after: "--snapshot") {
            Snapshot.writeAll(of: store, to: URL(fileURLWithPath: folder, isDirectory: true))
            exit(0)
        }
        store.start()
        _store = State(initialValue: store)
    }

    var body: some Scene {
        MenuBarExtra {
            MenuView(store: store)
        } label: {
            MenuBarLabel(health: store.overallHealth)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(store: store)
        }
    }

    static func argument(after flag: String) -> String? {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }
}

private struct MenuBarLabel: View {
    let health: Health?
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Image(systemName: symbol)
            .accessibilityLabel("HPCBar: \(health?.label ?? "no health information")")
            .task {
                // Development aid: `HPCBar --settings` opens the Settings window at launch.
                guard CommandLine.arguments.contains("--settings") else { return }
                openSettings()
                NSApplication.shared.activate(ignoringOtherApps: true)
            }
    }

    private var symbol: String {
        switch health {
        case .down: "xmark.octagon.fill"
        case .major, .degraded: "exclamationmark.triangle.fill"
        case .ok, nil: "server.rack"
        }
    }
}

/// Renders views offscreen with real AppKit controls, for checking layout without the screen.
@MainActor
private enum Snapshot {
    static func writeAll(of store: StatusStore, to folder: URL) {
        _ = NSApplication.shared
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let paneSize = CGSize(width: 520, height: 460)
        write(MenuView(store: store), size: nil, to: folder.appending(path: "menu.png"))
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
}
