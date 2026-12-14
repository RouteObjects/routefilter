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
    name: "ASLabRouteFilterParity",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(name: "routefilter", path: "../.."),
        .package(url: "https://github.com/RouteObjects/swift-irrd-client.git", .upToNextMinor(from: "0.3.0")),
        .package(url: "https://github.com/RouteObjects/swift-cidr.git", .upToNextMinor(from: "0.11.0")),
        .package(url: "https://github.com/RouteObjects/prefixlist.git", .upToNextMinor(from: "0.1.0")),
        .package(url: "https://github.com/RouteObjects/aspathfilter.git", .upToNextMinor(from: "0.1.0")),
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.100.0"),
    ],
    targets: [
        .testTarget(
            name: "ASLabRouteFilterParityTests",
            dependencies: [
                .product(name: "RouteFilterKit", package: "routefilter"),
                .product(name: "IRRdClient", package: "swift-irrd-client"),
                .product(name: "CIDR", package: "swift-cidr"),
                .product(name: "PrefixListKit", package: "prefixlist"),
                .product(name: "ASPathFilterKit", package: "aspathfilter"),
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "NIOPosix", package: "swift-nio"),
            ],
            resources: [.copy("Fixtures")]
        )
    ],
    swiftLanguageModes: [.v6]
)
