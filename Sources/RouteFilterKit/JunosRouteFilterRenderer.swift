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

import ASPathFilterKit
import CIDR

/// Renders Junos set commands for a new policy statement and its supporting lists.
/// Choose a fresh name for each policy and family. These commands do not remove
/// existing definitions, reorder existing terms, or attach a policy to a peer.
public enum JunosRouteFilterRenderer {
    public enum Error: Swift.Error, Equatable {
        /// Expected an ASCII letter followed by up to 49 letters, digits or hyphens.
        case invalidName
    }

    // CHANGE: Validate the stricter AS-path group grammar before reading stdin.
    // Reserve room for "-AS" and a ten-digit origin in the 63-byte group name.
    package static func validate(name: String) throws {
        guard name.utf8.count <= 50, (try? ASPathFilterRenderer.junos(name: name)) != nil else {
            throw Error.invalidName
        }
    }

    /// Renders exact prefix and terminal-AS matches in declaration order, ending
    /// with an unconditional reject and a trailing LF. Throws for an invalid name.
    public static func render<Family: IPAddressFamily>(
        _ policy: RouteFilter<Family>, name: String
    ) throws -> String {
        try validate(name: name)
        var origins = Set<AutonomousSystemNumber>()
        var definitions = ""
        var terms = ""
        let statement = "set policy-options policy-statement \(name) term"
        for (index, term) in policy.terms.enumerated() {
            let number = index + 1
            let list = "\(name)-P\(number)"
            let group = "\(name)-AS\(term.origin)"
            // CHANGE: Input labels can repeat with different contents. Scope the
            // already sorted exact entries to this term without rebuilding the list.
            for prefix in term.prefixes.prefixes {
                definitions += "set policy-options prefix-list \(list) \(prefix)\n"
            }
            if origins.insert(term.origin).inserted {
                definitions += try ASPathFilterRenderer.junos(name: group).render(term.originFilter)
            }

            // CHANGE: Both predicates must match in the same term. Sharing the
            // origin definition must never combine a reject with a later permit.
            let entry = "\(statement) T\(number)"
            terms += "\(entry) from prefix-list \(list)\n"
            terms += "\(entry) from as-path-group \(group)\n"
            terms += "\(entry) then \(term.action == .accept ? "accept" : "reject")\n"
        }
        terms += "\(statement) DEFAULT then reject\n"
        return definitions + terms
    }
}
