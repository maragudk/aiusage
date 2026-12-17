// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "AIUsage",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "AIUsage", targets: ["AIUsage"]),
        // Installed as `aiusage`. The product can't be called that, because it would clash with `AIUsage` on a
        // case-insensitive filesystem.
        .executable(name: "AIUsageCLI", targets: ["AIUsageCLI"]),
    ],
    targets: [
        .target(name: "AIUsageKit"),
        .executableTarget(name: "AIUsage", dependencies: ["AIUsageKit"]),
        .executableTarget(name: "AIUsageCLI", dependencies: ["AIUsageKit"]),
        .testTarget(
            name: "AIUsageTests",
            dependencies: ["AIUsage", "AIUsageKit"]
        ),
        .testTarget(
            name: "AIUsageCLITests",
            dependencies: ["AIUsageCLI", "AIUsageKit"]
        ),
        .testTarget(
            name: "AIUsageKitTests",
            dependencies: ["AIUsageKit"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
