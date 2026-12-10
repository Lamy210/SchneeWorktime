// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "WorktimeDomain",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "WorktimeDomain", targets: ["WorktimeDomain"]),
        .library(name: "WorktimeStore", targets: ["WorktimeStore"]),
        .executable(name: "SchneeWorktime", targets: ["SchneeWorktime"]),
        .executable(name: "WorktimeFaultProbe", targets: ["WorktimeFaultProbe"])
    ],
    targets: [
        .target(name: "WorktimeDomain"),
        .testTarget(name: "WorktimeDomainTests", dependencies: ["WorktimeDomain"]),
        .systemLibrary(name: "CSQLite", pkgConfig: "sqlite3"),
        .target(name: "WorktimeStore", dependencies: ["CSQLite", "WorktimeDomain"]),
        .testTarget(name: "WorktimeStoreTests", dependencies: ["WorktimeStore", "WorktimeDomain", "CSQLite"]),
        .target(name: "WorktimeApplication", dependencies: ["WorktimeStore", "WorktimeDomain"]),
        .testTarget(
            name: "WorktimeApplicationTests",
            dependencies: ["WorktimeApplication", "WorktimeStore", "WorktimeDomain", "CSQLite"]
        ),
        .target(name: "WorktimeSystemIntegrationPoC"),
        .testTarget(name: "WorktimeSystemIntegrationPoCTests", dependencies: ["WorktimeSystemIntegrationPoC"]),
        .executableTarget(name: "SchneeWorktime", dependencies: ["WorktimeApplication", "WorktimeDomain"]),
        .executableTarget(name: "WorktimeFaultProbe", dependencies: ["WorktimeStore", "WorktimeDomain"])
    ]
)
