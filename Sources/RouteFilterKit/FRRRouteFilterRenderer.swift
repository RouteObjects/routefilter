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

import CIDR
import PrefixListKit

/// Renders a standalone FRRouting route-map and its supporting lists.
/// Use a fresh, distinct name for each policy and family. This snapshot
/// neither replaces existing definitions nor attaches policy to a peer.
public enum FRRRouteFilterRenderer {
    // CHANGE: Share the final-deny reservation with the CLI so it can reject
    // oversized snapshots before constructing thousands of terms.
    package static let maximumTerms = Int(UInt16.max) - 1

    public enum Error: Swift.Error, Equatable {
        /// Expected an ASCII letter followed by at most 49 letters, digits, hyphens or underscores.
        case invalidName
        /// FRR sequences are 1...65535. The last entry must be available for default rejection.
        case tooManyTerms
    }

    /// Renders exact IPv4 matches in declaration order, with a final deny and trailing LF.
    public static func render(_ policy: IPv4RouteFilter, name: String) throws -> String {
        try render(policy, name: name, keyword: "ip")
    }

    /// Renders exact IPv6 matches in declaration order, with a final deny and trailing LF.
    public static func render(_ policy: IPv6RouteFilter, name: String) throws -> String {
        try render(policy, name: name, keyword: "ipv6")
    }

    // CHANGE: Let the CLI reject an invalid name before it waits for stdin.
    package static func validate(name: String) throws {
        // Reuse the validated CLI token grammar. Reserve 13 bytes in the
        // 63-byte list name for "-AS" and a ten-digit, four-octet origin.
        guard name.utf8.count <= 50, (try? PrefixListName(name)) != nil else { throw Error.invalidName }
    }

    private static func render<F: IPAddressFamily>(
        _ policy: RouteFilter<F>, name: String, keyword: String
    ) throws -> String {
        try validate(name: name)
        guard policy.terms.count <= maximumTerms else { throw Error.tooManyTerms }

        var origins = Set<AutonomousSystemNumber>()
        var definitions = ""
        var entries = ""
        for (index, term) in policy.terms.enumerated() {
            let sequence = index + 1
            // CHANGE: Two input lists can share a label but differ in content.
            // Scope each list to one term; only the identical origin test is shared.
            let list = "\(name)-P\(sequence)"
            let path = "\(name)-AS\(term.origin)"
            for prefix in term.prefixes.prefixes {
                definitions += "\(keyword) prefix-list \(list) permit \(prefix)\n"
            }
            if origins.insert(term.origin).inserted {
                definitions += "bgp as-path access-list \(path) permit _\(term.origin)$\n"
            }

            // CHANGE: The predicates always permit a match. Only the ordered
            // route-map entry decides the disposition, including an explicit reject.
            let action = term.action == .accept ? "permit" : "deny"
            entries += "route-map \(name) \(action) \(sequence)\n"
            entries += " match \(keyword) address prefix-list \(list)\n"
            entries += " match as-path \(path)\n"
            entries += "exit\n"
        }
        entries += "route-map \(name) deny \(policy.terms.count + 1)\nexit\n"
        return definitions + entries
    }
}
