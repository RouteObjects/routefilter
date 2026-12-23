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
        abstract: "Render an FRR, IOS XE or Junos policy matching exact prefixes and their origin ASNs.",
        discussion: """
            Read an asroutes --json array from stdin. Use one nonempty list per ASN.
            All prefixes must be canonical and in one family (IPv4 or IPv6).
            Permit each origin's exact announcements, then deny everything else.
            Outputs definitions only; no peer attachment.

            Example: asroutes -4 --json AS701 | routefilter --vendor frr --name ISP4
            Example: asroutes -6 --json AS701 | routefilter --vendor junos --name ISP6
            Example: asroutes -4 --json AS701 | routefilter --vendor ios-xe --name ISP4 --as-path-start 101
            """,
        version: "0.1.0"
    )

    enum Vendor: String, ExpressibleByArgument {
        case frr
        case iosXE = "ios-xe"
        case junos
    }

    @Option(help: "Configuration syntax: frr, ios-xe or junos.")
    var vendor: Vendor

    @Option(
        help: "Fresh policy name: 1–50 ASCII letters, digits or hyphens; start with a letter. FRR and IOS XE allow '_'."
    )
    var name: String

    @Option(
        name: .customLong("as-path-start"),
        help: """
            IOS XE only (required): first free AS-path ACL number (1–500). Reserve one consecutive number per origin.
            """)
    var asPathStart: String?

    package init() {}

    package func validate() throws {
        _ = try destination()
    }

    // Make the starting ACL number mandatory for IOS XE, never an
    // implicit device-wide allocation. Reject bad options before reading stdin.
    private func destination() throws -> OriginInput.Destination {
        if vendor != .iosXE && asPathStart != nil {
            throw ValidationError("--as-path-start is only valid for --vendor ios-xe.")
        }
        switch vendor {
        case .frr:
            do {
                try FRRRouteFilterRenderer.validate(name: name)
            } catch {
                throw Self.invalidRouteMapName
            }
            return .frr
        case .iosXE:
            guard let asPathStart, let start = Int(asPathStart), String(start) == asPathStart,
                IOSXERouteFilterRenderer.asPathNumbers.contains(start)
            else {
                throw ValidationError("IOS XE requires --as-path-start: an unpadded decimal number from 1 to 500.")
            }
            do {
                try IOSXERouteFilterRenderer.validate(name: name, asPathStart: start)
            } catch {
                throw Self.invalidRouteMapName
            }
            return .iosXE(asPathStart: start)
        case .junos:
            do {
                try JunosRouteFilterRenderer.validate(name: name)
            } catch {
                throw ValidationError(
                    "Invalid Junos --name. Use 1–50 ASCII letters, digits or '-', starting with a letter.")
            }
            return .junos
        }
    }

    private static let invalidRouteMapName = ValidationError(
        "Invalid --name. Use 1–50 ASCII letters, digits, '-' or '_', starting with a letter.")

    package mutating func run() throws {
        try execute(
            read: { try FileHandle.standardInput.read(upToCount: $0) },
            write: { try FileHandle.standardOutput.write(contentsOf: $0) })
    }

    func execute(read: (Int) throws -> Data?, write: (Data) throws -> Void) throws {
        let configuration = try OriginInput.render(vendor: destination(), name: name, read: read)
        // Nothing reaches stdout until the last row and the complete policy are valid.
        try write(Data(configuration.utf8))
    }
}
