// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GomiClean",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "GomiClean", targets: ["GomiClean"])],
    targets: [
        .target(name: "GomiCleanCore"),
        .executableTarget(name: "GomiClean", dependencies: ["GomiCleanCore"]),
        .testTarget(name: "GomiCleanAppTests", dependencies: ["GomiClean", "GomiCleanCore"]),
        .testTarget(name: "GomiCleanCoreTests", dependencies: ["GomiCleanCore"])
    ]
)
