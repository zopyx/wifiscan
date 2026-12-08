// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AirScan",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "AirScanCore", targets: ["AirScanCore"]),
        .executable(name: "AirScan", targets: ["AirScan"]),
    ],
    targets: [
        .target(
            name: "AirScanCore",
            path: "Sources/AirScanCore"
        ),
        .executableTarget(
            name: "AirScan",
            dependencies: ["AirScanCore"],
            path: "Sources/AirScan"
        ),
        .testTarget(
            name: "AirScanCoreTests",
            dependencies: ["AirScanCore"],
            path: "Tests/AirScanCoreTests"
        ),
    ]
)
