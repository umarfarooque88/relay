// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Relay",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "MemoryKit"),
        .target(name: "ClockKit"),
        .target(name: "PRKit"),
        .target(name: "WatchdogKit"),
        .executableTarget(name: "Relay", dependencies: ["MemoryKit", "ClockKit", "PRKit", "WatchdogKit"]),
        .testTarget(name: "MemoryKitTests", dependencies: ["MemoryKit"]),
        .testTarget(name: "ClockKitTests", dependencies: ["ClockKit"]),
        .testTarget(name: "PRKitTests", dependencies: ["PRKit"]),
        .testTarget(name: "WatchdogKitTests", dependencies: ["WatchdogKit"]),
    ]
)
