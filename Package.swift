// swift-tools-version: 5.9
// SPDX-License-Identifier: Apache-2.0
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
    ],
    dependencies: [
        .package(url: "https://github.com/AtomGradient/chronos-kit.git", from: "0.6.15"),
    ],
    targets: [
        .target(
            name: "WatchHealthCore",
            dependencies: [
                .product(name: "ChronosLearnKit", package: "chronos-kit"),
            ],
            path: "Sources/WatchHealthCore"
        ),
        .testTarget(
            name: "WatchHealthCoreTests",
            dependencies: ["WatchHealthCore"],
            path: "Tests/WatchHealthCoreTests"
        ),
    ]
)
