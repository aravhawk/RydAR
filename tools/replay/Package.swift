// swift-tools-version:5.9
// Builds the app's own Swift sources on Linux. See README.md for what is shimmed.
import PackageDescription

let package = Package(
    name: "RydARReplay",
    products: [.executable(name: "replay", targets: ["Replay"]), .executable(name: "rydu-build", targets: ["RydUBuild"])],
    targets: [
        .systemLibrary(name: "SQLite3", path: "Sources/SQLite3"),
        .target(name: "CoreLocation", path: "Sources/Shims/CoreLocation"),
        .target(name: "CoreMotion", path: "Sources/Shims/CoreMotion"),
        .target(name: "UIKit", path: "Sources/Shims/UIKit"),
        .target(name: "CryptoKit", path: "Sources/Shims/CryptoKit"),
        // The harness: the app sources plus main.swift, built in release mode for timing.
        .executableTarget(
            name: "Replay",
            dependencies: ["SQLite3", "CoreLocation", "CoreMotion", "UIKit", "CryptoKit"],
            path: "Sources/Replay"
        ),
        // The RYDU builder: the shared coder plus the packer (tools/rydu).
        .executableTarget(name: "RydUBuild", path: "Sources/RydUBuild"),
        // The same sources as a module named like the app, so the real XCTest file compiles with
        // "@testable import RydAR".
        .target(
            name: "RydAR",
            dependencies: ["SQLite3", "CoreLocation", "CoreMotion", "UIKit", "CryptoKit"],
            path: "Sources/RydAR"
        ),
        .testTarget(
            name: "RydUStoreTests",
            dependencies: ["RydAR"],
            path: "Tests/RydUStoreTests"
        ),
        .testTarget(
            name: "CompactCurveStoreTests",
            dependencies: ["RydAR"],
            path: "Tests/CompactCurveStoreTests"
        ),
        .testTarget(
            name: "SpeechRenderingTests",
            dependencies: ["RydAR"],
            path: "Tests/SpeechRenderingTests"
        ),
        .testTarget(
            name: "BendAheadTests",
            dependencies: ["RydAR"],
            path: "Tests/BendAheadTests"
        ),
        .testTarget(
            name: "PlatformTests",
            dependencies: ["RydAR"],
            path: "Tests/PlatformTests"
        ),
    ]
)
