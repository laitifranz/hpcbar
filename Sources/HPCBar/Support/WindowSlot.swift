import AppKit

/// Holds a window only while it is open.
///
/// HPCBar's windows are opened rarely, the welcome window once ever, and a window that stays
/// around after closing keeps its whole view tree in memory for nothing. The slot lets go of
/// the window when it closes and builds a new one the next time it is shown.
@MainActor
final class WindowSlot {
    private var window: NSWindow?
    private var observer: (any NSObjectProtocol)?

    /// Brings the window to the front, calling `make` first if none is open. The window must
    /// not release itself when closed: the slot owns it, and dropping it is what frees it.
    func show(make: () -> NSWindow) {
        if window == nil {
            let new = make()
            observer = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: new, queue: .main
            ) { [weak self] _ in
                // After the close has finished: the window is still in use while it closes.
                Task { @MainActor in self?.release() }
            }
            window = new
        }
        window?.makeKeyAndOrderFront(nil)
        // An accessory app is not brought to the front by opening a window.
        NSApp.activate(ignoringOtherApps: true)
    }

    func close() {
        window?.close()
    }

    private func release() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        // The views go with their controller; without this the window can outlive the slot
        // for as long as AppKit still refers to it.
        window?.contentViewController = nil
        window = nil
    }
}
