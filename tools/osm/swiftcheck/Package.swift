// swift-tools-version:5.9
import PackageDescription
let package = Package(
    name: "RydARLogic",
    targets: [
        .target(name: "CryptoKit", path: "Sources/CryptoKit"),
        .target(name: "RydAR", dependencies: ["CryptoKit"], path: "Sources/RydAR"),
        .testTarget(name: "RydARTests", dependencies: ["RydAR"], path: "Tests/RydARTests"),
    ]
)
