import AppKit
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
        for pane in SettingsPane.allCases {
            let size = pane.size
            let host = NSHostingController(
                rootView: pane.view(store: store).frame(width: size.width, height: size.height))
            host.sizingOptions = [.preferredContentSize]
            host.title = pane.title
            let item = NSTabViewItem(viewController: host)
            item.label = pane.title
            item.image = NSImage(systemSymbolName: pane.symbol, accessibilityDescription: nil)
            tabs.addTabViewItem(item)
        }

        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }
}
