// swift-tools-version: 5.9
// SPDX-License-Identifier: LicenseRef-MITNC-1.1-NoClaude
// Copyright (c) 2026 AtomGradient. All rights reserved.

import PackageDescription

let package = Package(
    name: "ChronosWatchHealth",
    platforms: [
        .macOS(.v14),
        .iOS("18.0"),
        .watchOS(.v10),
    ],
    products: [
        .library(
            name: "WatchHealthCore",
            targets: ["WatchHealthCore"]
        ),
        .executable(
            name: "ChronosPulse",
            targets: ["ChronosPulse"]
        ),
    ],
    dependencies: [
        .package(url: "https://github.com/AtomGradient/chronos-kit.git", from: "0.8.0"),
    ],
    targets: [
        .target(
            name: "WatchHealthCore",
            dependencies: [
                .product(name: "ChronosLearnKit", package: "chronos-kit"),
                .product(name: "ChronosInferKit", package: "chronos-kit", condition: .when(platforms: [.iOS])),
            ],
            path: "Sources/WatchHealthCore"
        ),
        .executableTarget(
            name: "ChronosPulse",
            dependencies: [
                "WatchHealthCore",
                .product(name: "ChronosLearnKit", package: "chronos-kit"),
                .product(name: "ChronosInferKit", package: "chronos-kit", condition: .when(platforms: [.iOS])),
            ],
            path: "iOSApp/Sources",
            linkerSettings: [
                .linkedFramework("ActivityKit", .when(platforms: [.iOS])),
                .linkedFramework("HealthKit", .when(platforms: [.iOS])),
                .linkedFramework("SwiftUI", .when(platforms: [.iOS])),
                .linkedFramework("UIKit", .when(platforms: [.iOS])),
                .linkedFramework("UserNotifications", .when(platforms: [.iOS])),
                .linkedFramework("WatchConnectivity", .when(platforms: [.iOS])),
                .linkedFramework("WidgetKit", .when(platforms: [.iOS])),
            ]
        ),
        .testTarget(
            name: "WatchHealthCoreTests",
            dependencies: ["WatchHealthCore"],
            path: "Tests/WatchHealthCoreTests"
        ),
    ]
)
