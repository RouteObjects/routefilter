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
import CIDR
import Foundation
import PrefixListKit
import RouteFilterKit

/// The wire format belongs to asroutes, not to the vendor-neutral policy model.
enum OriginInput {
    enum Destination {
        case frr
        case iosXE(asPathStart: Int)
        case junos

        // Each valid JSON row has a distinct origin. Check capacity
        // before building lists, even when the first ACL number is valid.
        func validateOriginCount(_ count: Int) throws {
            switch self {
            case .iosXE(let start):
                let numbers = IOSXERouteFilterRenderer.asPathNumbers
                guard numbers.contains(start), count <= numbers.upperBound - start + 1 else {
                    throw ValidationError(
                        "AS-path ACLs \(start)…\(numbers.upperBound) cannot fit \(count) origins."
                    )
                }
            case .frr:
                guard count <= FRRRouteFilterRenderer.maximumTerms else {
                    throw ValidationError(
                        "FRR supports at most \(FRRRouteFilterRenderer.maximumTerms) origins plus a final deny.")
                }
            case .junos:
                break
            }
        }
    }

    private struct Registration: Decodable {
        let asn: AutonomousSystemNumber
        let prefixes: [String]
    }

    // All renderers consume the same bounded, validated JSON document.
    private static func registrations(byteLimit: Int, read: (Int) throws -> Data?) throws -> [Registration] {
        var data = Data()
        while let chunk = try read(16 * 1024), !chunk.isEmpty {
            guard chunk.count <= byteLimit - data.count else {
                throw ValidationError("stdin exceeds \(byteLimit) bytes.")
            }
            data.append(chunk)
        }

        let rows: [Registration]
        do {
            rows = try JSONDecoder().decode([Registration].self, from: data)
        } catch is DecodingError {
            throw ValidationError("Expected asroutes --json on stdin: an array of numeric ASNs and prefix lists.")
        }
        try checkWireFormat(data, rowCount: rows.count)
        return rows
    }

    static func render(
        vendor: Destination, name: String, byteLimit: Int = 16 * 1024 * 1024, read: (Int) throws -> Data?
    ) throws -> String {
        let rows = try registrations(byteLimit: byteLimit, read: read)
        try vendor.validateOriginCount(rows.count)
        guard let first = rows.first else { throw ValidationError("Expected at least one origin on stdin.") }
        guard let prefix = first.prefixes.first else { throw ValidationError("AS\(first.asn) has no prefixes.") }
        guard let network = AnyIPNetwork(prefix) else {
            throw ValidationError("AS\(first.asn): expected a CIDR prefix.")
        }
        switch (network, vendor) {
        case (.v4, .frr):
            return try FRRRouteFilterRenderer.render(policy(rows) as IPv4RouteFilter, name: name)
        case (.v6, .frr):
            return try FRRRouteFilterRenderer.render(policy(rows) as IPv6RouteFilter, name: name)
        case (.v4, .iosXE(let start)):
            return try IOSXERouteFilterRenderer.render(policy(rows) as IPv4RouteFilter, name: name, asPathStart: start)
        case (.v6, .iosXE(let start)):
            return try IOSXERouteFilterRenderer.render(policy(rows) as IPv6RouteFilter, name: name, asPathStart: start)
        case (.v4, .junos):
            return try JunosRouteFilterRenderer.render(policy(rows) as IPv4RouteFilter, name: name)
        case (.v6, .junos):
            return try JunosRouteFilterRenderer.render(policy(rows) as IPv6RouteFilter, name: name)
        }
    }

    // JSONDecoder accepts trailing commas and discards duplicate keys.
    // After decoding, every row is known to have both required fields. Any
    // additional field separator therefore means a duplicate or unknown key.
    // Count only outside strings: IPv6 literals contain colons of their own.
    private static func checkWireFormat(_ data: Data, rowCount: Int) throws {
        var fields = 0
        var inString = false
        var escaped = false
        var afterComma = false
        for byte in data {
            if inString {
                if !escaped && byte == UInt8(ascii: "\"") { inString = false }
                escaped = !escaped && byte == UInt8(ascii: "\\")
                continue
            }
            switch byte {
            case 9, 10, 13, 32: continue  // JSON whitespace
            case UInt8(ascii: "\""): inString = true
            case UInt8(ascii: ":"): fields += 1
            case UInt8(ascii: "]"), UInt8(ascii: "}"):
                if afterComma { throw ValidationError("Trailing comma in asroutes JSON.") }
            case UInt8(ascii: "["), UInt8(ascii: "{"), UInt8(ascii: ","), UInt8(ascii: "0")...UInt8(ascii: "9"): break
            default: throw ValidationError("Expected UTF-8 asroutes JSON and unsigned decimal ASNs.")
            }
            afterComma = byte == UInt8(ascii: ",")
        }
        guard fields == rowCount * 2 else {
            throw ValidationError("Each row must contain exactly one 'asn' and one 'prefixes' field.")
        }
    }

    private static func policy<F: IPAddressFamily>(_ rows: [Registration]) throws -> RouteFilter<F> {
        var seen = Set<AutonomousSystemNumber>()
        // Preserve first-seen order and shared registrations. Only the
        // exact list for one origin may deduplicate or sort its own prefixes.
        let terms = try rows.map { row in
            guard seen.insert(row.asn).inserted else {
                throw ValidationError("Duplicate origin AS\(row.asn). Supply one row per ASN.")
            }
            guard !row.prefixes.isEmpty else { throw ValidationError("AS\(row.asn) has no prefixes.") }
            let prefixes = try row.prefixes.enumerated().map { index, literal in
                // An IPNetwork initializer masks host bits. Require an
                // exact canonical round trip before treating input as a route.
                guard let network = IPNetwork<F>(literal, policy: .strict), network.description == literal else {
                    throw ValidationError(
                        "AS\(row.asn), prefix \(index + 1): expected a canonical \(F.familyName) CIDR. "
                            + "Use one family per invocation.")
                }
                return network
            }
            let list = try ExactPrefixList(name: PrefixListName("AS\(row.asn)"), prefixes: prefixes)
            return try RouteFilterTerm(origin: row.asn, prefixes: list, action: .accept)
        }
        return try RouteFilter(terms: terms)
    }
}
