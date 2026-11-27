import AppKit
import HPCBarCore
import SwiftUI

@main
struct HPCBarApp: App {
    @State private var store: StatusStore

    init() {
        let store = StatusStore()
        // Development aid: `HPCBar --snapshot out.png` renders the menu from
        // cached data to an image and exits, without any network request.
        if let index = CommandLine.arguments.firstIndex(of: "--snapshot"),
           CommandLine.arguments.indices.contains(index + 1) {
            Self.writeSnapshot(of: store, to: CommandLine.arguments[index + 1])
            exit(0)
        }
        store.start()
        _store = State(initialValue: store)
    }

    var body: some Scene {
        MenuBarExtra {
            MenuView(store: store)
        } label: {
            Image(systemName: symbol)
                .accessibilityLabel("HPCBar: \(store.overallHealth?.label ?? "no health information")")
        }
        .menuBarExtraStyle(.window)
    }

    private var symbol: String {
        switch store.overallHealth {
        case .down: "xmark.octagon.fill"
        case .major, .degraded: "exclamationmark.triangle.fill"
        case .ok, nil: "server.rack"
        }
    }

    private static func writeSnapshot(of store: StatusStore, to path: String) {
        let renderer = ImageRenderer(content: MenuView(store: store).background(.background))
        renderer.scale = 2
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
        else {
            FileHandle.standardError.write(Data("snapshot failed\n".utf8))
            exit(1)
        }
        try? png.write(to: URL(fileURLWithPath: path))
    }
}
