// swift-tools-version:6.0
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import PackageDescription

// Sparkle updates the Developer ID (DMG) build. The Mac App Store build leaves it out entirely:
// scripts/appstore.sh builds with LENTO_APPSTORE=1, and the app code checks canImport(Sparkle).
let appStore = Context.environment["LENTO_APPSTORE"] == "1"

let package = Package(
    name: "Lento",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "Lento", targets: ["Lento"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift", from: "7.9.0"),
        .package(url: "https://github.com/nmdias/FeedKit", from: "10.1.0"),
    ] + (appStore ? [] : [.package(url: "https://github.com/sparkle-project/Sparkle", from: "2.11.0")]),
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
                + (appStore ? [] : [.product(name: "Sparkle", package: "Sparkle")]),
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(
            name: "LentoTests",
            dependencies: ["ReaderCore", "Storage", "AI"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
