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
