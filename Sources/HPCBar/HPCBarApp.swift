import AppKit
import HPCBarCore
import SwiftUI

@main
@MainActor
enum HPCBarApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: StatusStore?
    private var statusItem: StatusItemController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if DevTools.runIfRequested() { return }
        NSApp.mainMenu = Self.mainMenu()
        let store = StatusStore()
        store.start()
        self.store = store
        statusItem = StatusItemController(store: store)
        if CommandLine.arguments.contains("--settings") { SettingsWindow.show(store: store) }
    }

    /// Never visible (the app has no Dock icon or menu bar), but it is what makes
    /// ⌘C, ⌘V, ⌘W and ⌘Q work in the settings window.
    private static func mainMenu() -> NSMenu {
        let main = NSMenu()
        let appItem = NSMenuItem()
        appItem.submenu = NSMenu()
        appItem.submenu?.addItem(
            withTitle: "Quit HPCBar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        editItem.submenu = edit
        main.addItem(editItem)
        return main
    }
}

/// The menu bar icon and the popover it opens.
///
/// This is plain AppKit rather than SwiftUI's `MenuBarExtra`, whose window kept a
/// stale size after its content changed while it was closed. The popover gets a
/// fresh view every time it opens and follows its content's size while open.
@MainActor
final class StatusItemController: NSObject {
    private let store: StatusStore
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let popover = NSPopover()

    init(store: StatusStore) {
        self.store = store
        super.init()
        popover.behavior = .transient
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

    /// Redraws the item now and again whenever what it shows or how it should look changes.
    private func updateIcon() {
        let content = withObservationTracking {
            MenuBarContent(store: store)
        } onChange: { [weak self] in
            Task { @MainActor in self?.updateIcon() }
        }
        guard let button = item.button else { return }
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
