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
        .testTarget(
            name: "HPCBarCoreTests",
            dependencies: ["HPCBarCore"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(name: "HPCBarTests", dependencies: ["HPCBar"]),
    ]
)
