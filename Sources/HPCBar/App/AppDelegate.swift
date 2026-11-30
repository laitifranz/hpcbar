import AppKit
import HPCBarCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: StatusStore?
    private var statusItem: StatusItemController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if DevTools.runIfRequested() { return }
        NSApp.mainMenu = Self.mainMenu()
        // Read before the store exists: creating it writes the first cluster list.
        let isFirstLaunch = Storage().isNew
        let store = StatusStore()
        // Launch at login starts on. Only ever set here, so switching it off in Settings holds.
        if isFirstLaunch, LoginItem.isAvailable { try? LoginItem.setEnabled(true) }
        store.start()
        self.store = store
        statusItem = StatusItemController(store: store)
        if isFirstLaunch {
            WelcomeWindow.show(store: store) { [weak self] in self?.statusItem?.open() }
        }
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
