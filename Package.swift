// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "PlugShelf",
    platforms: [.macOS(.v13)],
    targets: [
        .target(
            name: "CPlugHost",
            path: "Sources/CPlugHost",
            linkerSettings: [.linkedFramework("CoreFoundation")]
        ),
        .target(name: "CTracks", path: "Sources/CTracks"),
        .executableTarget(
            name: "PlugShelf",
            dependencies: ["CPlugHost", "CTracks"],
            path: "Sources/PlugShelf",
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        // the real plugin code inside the tests, played like a host does
        .target(name: "TrackProbe", path: "Tests/TrackProbe"),
        .testTarget(name: "PlugShelfTests", dependencies: ["PlugShelf", "TrackProbe"], path: "Tests/PlugShelfTests"),
    ]
)
