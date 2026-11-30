import AppKit
import HPCBarCore
import SwiftUI

/// The single settings window, created on first use: a standard preferences window
/// with one toolbar button per pane.
@MainActor
enum SettingsWindow {
    private static var window: NSWindow?

    static func show(store: StatusStore) {
        if window == nil { window = make(store: store) }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    static func make(store: StatusStore) -> NSWindow {
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        func add(_ title: String, symbol: String, height: CGFloat, _ pane: some View) {
            let host = NSHostingController(rootView: pane.frame(width: 520, height: height))
            host.sizingOptions = [.preferredContentSize]
            host.title = title
            let item = NSTabViewItem(viewController: host)
            item.label = title
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            tabs.addTabViewItem(item)
        }
        add("General", symbol: "gearshape", height: 450, GeneralPane(store: store))
        add("Menu Bar", symbol: "menubar.rectangle", height: 520, MenuBarPane(store: store))
        add("Clusters", symbol: "server.rack", height: 400, ClustersPane(store: store))
        add("Jobs", symbol: "square.stack.3d.up", height: 480, JobsPane(store: store))
        add("Notifications", symbol: "bell.badge", height: 520, NotificationsPane(store: store))
        add("About", symbol: "info.circle", height: 500, AboutPane(store: store))

        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }
}
