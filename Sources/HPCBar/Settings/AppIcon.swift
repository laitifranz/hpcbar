import AppKit
import SwiftUI

/// The bundle's icon. A bare `swift run` binary has none, so it falls back to a symbol.
struct AppIcon: View {
    var size: Double = 80

    var body: some View {
        if Bundle.main.object(forInfoDictionaryKey: "CFBundleIconFile") != nil {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: size, height: size)
        } else {
            Image(systemName: "server.rack")
                .font(.system(size: size * 0.55, weight: .light))
                .foregroundStyle(.tint)
        }
    }
}
