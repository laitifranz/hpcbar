import AppKit
import SwiftUI

/// The single settings window, built each time it is opened and freed when it closes:
/// a standard preferences window with one toolbar button per pane.
@MainActor
enum SettingsWindow {
    private static let slot = WindowSlot()

    static func show(store: StatusStore) {
        slot.show { make(store: store) }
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
        // Freed by whoever holds it, not by AppKit on close.
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }
}
