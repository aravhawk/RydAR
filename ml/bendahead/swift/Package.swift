// swift-tools-version:5.9
// BendAhead on-device ranker. Research build only: see ../README.md for the license status.
import PackageDescription

let package = Package(
    name: "BendAhead",
    products: [
        .library(name: "BendAheadKit", targets: ["BendAheadKit"]),
        .executable(name: "bendahead-bench", targets: ["bendahead-bench"]),
    ],
    targets: [
        .target(name: "BendAheadKit"),
        .executableTarget(name: "bendahead-bench", dependencies: ["BendAheadKit"]),
        .testTarget(name: "BendAheadKitTests", dependencies: ["BendAheadKit"]),
    ]
)
