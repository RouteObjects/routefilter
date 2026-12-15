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

import ArgumentParser
import Foundation
import RouteFilterKit

package struct RouteFilterCommand: ParsableCommand {
    package static let configuration = CommandConfiguration(
        commandName: "routefilter",
        abstract: "Render an FRR route-map matching exact prefixes and their origin ASNs.",
        discussion: """
            Read an asroutes --json array from stdin. Use one nonempty list per ASN.
            All prefixes must be canonical and in one family (IPv4 or IPv6).
            Permit each origin's exact announcements, then deny everything else.
            Outputs definitions only; no peer attachment.

            Example: asroutes -4 --json AS701 | routefilter --vendor frr --name ISP4
            """,
        version: "0.1.0"
    )

    enum Vendor: String, ExpressibleByArgument {
        case frr
    }

    @Option(help: "Configuration syntax: frr.")
    var vendor: Vendor

    @Option(help: "Fresh route-map name: 1–50 ASCII letters, digits, hyphens or underscores; start with a letter.")
    var name: String

    package init() {}

    package func validate() throws {
        switch vendor {
        case .frr:
            do {
                try FRRRouteFilterRenderer.validate(name: name)
            } catch {
                throw ValidationError(
                    "Invalid --name. Use 1–50 ASCII letters, digits, '-' or '_', starting with a letter.")
            }
        }
    }

    package mutating func run() throws {
        try execute(
            read: { try FileHandle.standardInput.read(upToCount: $0) },
            write: { try FileHandle.standardOutput.write(contentsOf: $0) })
    }

    func execute(read: (Int) throws -> Data?, write: (Data) throws -> Void) throws {
        let configuration = try OriginInput.render(name: name, read: read)
        // CHANGE: Nothing reaches stdout until the last row and the complete policy are valid.
        try write(Data(configuration.utf8))
    }
}
