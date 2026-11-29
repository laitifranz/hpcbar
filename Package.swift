// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HPCBar",
    platforms: [.macOS(.v14)],
    targets: [
        // Models, feed parsers, refresh policy. No UI, fully testable.
        .target(name: "HPCBarCore"),
        // The menu bar app.
        .executableTarget(name: "HPCBar", dependencies: ["HPCBarCore"]),
        // The `hpcbar` command. Named differently because file names ignore case on macOS,
        // so a product called `hpcbar` would overwrite the app's `HPCBar`.
        .executableTarget(name: "HPCBarCLI", dependencies: ["HPCBarCore"]),
        .testTarget(
            name: "HPCBarCoreTests",
            dependencies: ["HPCBarCore"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(name: "HPCBarTests", dependencies: ["HPCBar"]),
    ]
)
