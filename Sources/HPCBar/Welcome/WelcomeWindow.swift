import AppKit
import SwiftUI

/// The welcome window, shown once on the first launch. Without it a new user would see nothing
/// but a small icon in the menu bar: HPCBar has no Dock icon and opens no other window.
@MainActor
enum WelcomeWindow {
    private static let slot = WindowSlot()

    /// `done` runs after the user closes the window with its Done button.
    static func show(store: StatusStore, done: @escaping () -> Void) {
        slot.show {
            make(store: store) {
                slot.close()
                done()
            }
        }
    }

    static func make(store: StatusStore, done: @escaping () -> Void) -> NSWindow {
        let host = NSHostingController(rootView: WelcomeView(store: store, done: done))
        host.sizingOptions = [.preferredContentSize]
        let window = NSWindow(contentViewController: host)
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.title = String(localized: "Welcome to HPCBar")
        // The view shows the title itself, under the app icon.
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        // Freed by whoever holds it, not by AppKit on close.
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }
}
