import AppKit
import SwiftUI

/// The menu bar icon and the popover it opens.
///
/// This is plain AppKit rather than SwiftUI's `MenuBarExtra`, whose window kept a
/// stale size after its content changed while it was closed. The popover gets a
/// fresh view every time it opens and follows its content's size while open.
@MainActor
final class StatusItemController: NSObject, NSPopoverDelegate {
    private let store: StatusStore
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let popover = NSPopover()
    /// What the item shows now, to leave it alone when a change in the store does not change it.
    private var shown: (look: MenuBarContent.Look, text: String, textIsStale: Bool, isPaused: Bool)?

    init(store: StatusStore) {
        self.store = store
        super.init()
        popover.behavior = .transient
        popover.delegate = self
        item.button?.target = self
        item.button?.action = #selector(toggle(_:))
        updateIcon()
    }

    @objc func toggle(_ sender: Any?) {
        if popover.isShown {
            popover.performClose(sender)
        } else {
            show()
        }
    }

    /// Opens the menu if it is closed, for instance to show a new user where HPCBar lives.
    func open() {
        if !popover.isShown { show() }
    }

    private func show() {
        guard let button = item.button else { return }
        let host = NSHostingController(
            rootView: MenuView(store: store, maxListHeight: MenuView.listHeight(fitting: button.window?.screen)) {
                [weak self] in
                guard let self else { return }
                popover.performClose(nil)
                SettingsWindow.show(store: store)
            })
        host.sizingOptions = [.preferredContentSize]
        popover.contentViewController = host
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        // A menu bar app is not active by default; activate so a click elsewhere closes the popover.
        NSApp.activate(ignoringOtherApps: true)
        Task {
            await store.refresh(manual: false)
            await store.refreshJobs(manual: false)
        }
    }

    /// A closed popover keeps no view: one left behind would go on following the store and
    /// work out the whole menu again on every tick, with nobody looking.
    func popoverDidClose(_ notification: Notification) {
        popover.contentViewController = nil
    }

    /// Redraws the item now and again whenever what it shows or how it should look changes.
    /// The store's clock moves every minute and mostly changes nothing here, so the item is
    /// only touched when the result differs: each touch redraws the menu bar.
    private func updateIcon() {
        let content = withObservationTracking {
            MenuBarContent(store: store)
        } onChange: { [weak self] in
            Task { @MainActor in self?.updateIcon() }
        }
        guard let button = item.button else { return }
        if let shown, shown.look == content.look, shown.text == content.text,
            shown.textIsStale == content.textIsStale, shown.isPaused == content.isPaused
        {
            return
        }
        shown = (content.look, content.text, content.textIsStale, content.isPaused)
        button.image = content.image
        button.appearsDisabled = content.isPaused
        button.imagePosition = content.text.isEmpty ? .imageOnly : .imageLeading
        button.attributedTitle = NSAttributedString(
            string: content.text,
            attributes: [
                .font: MenuBarContent.font,
                .foregroundColor: content.textIsStale ? NSColor.secondaryLabelColor : NSColor.labelColor,
            ])
    }
}
