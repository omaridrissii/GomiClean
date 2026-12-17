// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Tersivo",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "Tersivo", targets: ["Tersivo"])],
    targets: [
        .target(name: "TersivoCore"),
        .executableTarget(name: "Tersivo", dependencies: ["TersivoCore"]),
        .testTarget(name: "TersivoCoreTests", dependencies: ["TersivoCore"])
    ]
)
