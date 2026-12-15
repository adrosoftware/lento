// swift-tools-version:6.0
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import PackageDescription

let package = Package(
    name: "Lento",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "Lento", targets: ["Lento"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift", from: "7.9.0"),
        .package(url: "https://github.com/nmdias/FeedKit", from: "10.1.0"),
    ],
    targets: [
        .target(
            name: "ReaderCore",
            dependencies: [.product(name: "FeedKit", package: "FeedKit")]
        ),
        .target(
            name: "Storage",
            dependencies: ["ReaderCore", .product(name: "GRDB", package: "GRDB.swift")]
        ),
        .target(name: "AI"),
        .executableTarget(
            name: "Lento",
            dependencies: ["ReaderCore", "Storage", "AI"]
        ),
        .testTarget(
            name: "LentoTests",
            dependencies: ["ReaderCore", "Storage", "AI"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
