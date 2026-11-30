import AppKit
import SwiftUI

/// The bundle's icon. A bare `swift run` binary has none, so it falls back to a symbol.
struct AppIcon: View {
    var body: some View {
        if Bundle.main.object(forInfoDictionaryKey: "CFBundleIconFile") != nil {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 80, height: 80)
        } else {
            Image(systemName: "server.rack")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(.tint)
        }
    }
}
