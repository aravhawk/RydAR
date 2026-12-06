// swift-tools-version:5.9
// Compiles the app's multi-state sources plus the engine they feed on Linux and runs the real
// XCTest files (StatePackTests, MultiStateStoreTests). Platform frameworks come from tools/replay's
// shims; CryptoKit is a pure-Swift SHA-256 stand-in. App files are symlinked, never copied.
import PackageDescription

let package = Package(
    name: "RydARSwiftCheck",
    targets: [
        .systemLibrary(name: "SQLite3", path: "Sources/SQLite3"),
        .target(name: "CoreLocation", path: "Sources/CoreLocation"),
        .target(name: "CoreMotion", path: "Sources/CoreMotion"),
        .target(name: "UIKit", path: "Sources/UIKit"),
        .target(name: "CryptoKit", path: "Sources/CryptoKit"),
        .target(
            name: "RydAR",
            dependencies: ["SQLite3", "CoreLocation", "CoreMotion", "UIKit", "CryptoKit"],
            path: "Sources/RydAR"
        ),
        .testTarget(name: "RydARTests", dependencies: ["RydAR"], path: "Tests/RydARTests"),
    ]
)
