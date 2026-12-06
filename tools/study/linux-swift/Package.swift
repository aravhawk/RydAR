// swift-tools-version:5.9
// Linux-only scratch package. It compiles the app's pure-logic Swift (the real TripEngine.swift, PassLog.swift,
// Study*.swift, ...) against tiny shims of CoreLocation, CoreMotion, UIKit and SQLite3, so the study logic and
// its XCTests can run without Xcode. It is not part of the iOS build.
import PackageDescription
let package = Package(
    name: "RydAR",
    targets: [
        .systemLibrary(name: "SQLite3", path: "Sources/SQLite3"),
        .target(name: "CoreLocation", path: "Sources/CoreLocation"),
        .target(name: "CoreMotion", path: "Sources/CoreMotion"),
        .target(name: "UIKit", path: "Sources/UIKit"),
        .target(name: "RydAR", dependencies: ["SQLite3", "CoreLocation", "CoreMotion", "UIKit"], path: "Sources/RydAR"),
        .testTarget(name: "RydARTests", dependencies: ["RydAR"], path: "Tests/RydARTests"),
    ]
)
