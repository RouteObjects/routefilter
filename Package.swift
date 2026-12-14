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
        .library(name: "RouteFilterKit", targets: ["RouteFilterKit"])
    ],
    dependencies: [
        .package(url: "https://github.com/RouteObjects/swift-cidr.git", .upToNextMinor(from: "0.11.0")),
        .package(url: "https://github.com/RouteObjects/prefixlist.git", .upToNextMinor(from: "0.1.0")),
        .package(url: "https://github.com/RouteObjects/aspathfilter.git", .upToNextMinor(from: "0.1.0")),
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
