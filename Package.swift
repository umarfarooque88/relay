// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Relay",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "MemoryKit"),
        .target(name: "ClockKit"),
        .target(name: "PRKit"),
        .executableTarget(name: "Relay", dependencies: ["MemoryKit", "ClockKit", "PRKit"]),
        .testTarget(name: "MemoryKitTests", dependencies: ["MemoryKit"]),
        .testTarget(name: "ClockKitTests", dependencies: ["ClockKit"]),
        .testTarget(name: "PRKitTests", dependencies: ["PRKit"]),
    ]
)
