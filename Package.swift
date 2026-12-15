// swift-tools-version: 6.2

//===----------------------------------------------------------------------===//
//
// This source file is part of the routefilter project.
//
// Copyright (c) 2026 Craig A. Munro
//
// Licensed under the Apache License, Version 2.0.
// See the LICENSE file for details.
//
// SPDX-License-Identifier: Apache-2.0
//
//===----------------------------------------------------------------------===//

import PackageDescription

let package = Package(
    name: "routefilter",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "RouteFilterKit", targets: ["RouteFilterKit"]),
        .executable(name: "routefilter", targets: ["RouteFilterExecutable"]),
    ],
    dependencies: [
        .package(url: "https://github.com/RouteObjects/swift-cidr.git", .upToNextMinor(from: "0.11.0")),
        .package(url: "https://github.com/RouteObjects/prefixlist.git", .upToNextMinor(from: "0.1.0")),
        .package(url: "https://github.com/RouteObjects/aspathfilter.git", .upToNextMinor(from: "0.1.0")),
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.7.0"),
    ],
    targets: [
        // CHANGE: Keep IRRd and transport dependencies in the separate AS-LAB consumer.
        .target(
            name: "RouteFilterKit",
            dependencies: [
                .product(name: "CIDR", package: "swift-cidr"),
                .product(name: "PrefixListKit", package: "prefixlist"),
                .product(name: "ASPathFilterKit", package: "aspathfilter"),
            ]),
        // CHANGE: Keep JSON, stdin and Argument Parser in a testable adapter, not the library.
        .target(
            name: "RouteFilterCLI",
            dependencies: [
                "RouteFilterKit",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
                .product(name: "CIDR", package: "swift-cidr"),
                .product(name: "PrefixListKit", package: "prefixlist"),
            ]),
        .executableTarget(name: "RouteFilterExecutable", dependencies: ["RouteFilterCLI"]),
        .testTarget(name: "RouteFilterCLITests", dependencies: ["RouteFilterCLI"]),
        .testTarget(
            name: "RouteFilterKitTests",
            dependencies: [
                "RouteFilterKit",
                .product(name: "CIDR", package: "swift-cidr"),
                .product(name: "PrefixListKit", package: "prefixlist"),
                .product(name: "ASPathFilterKit", package: "aspathfilter"),
            ]),
    ],
    swiftLanguageModes: [.v6]
)
