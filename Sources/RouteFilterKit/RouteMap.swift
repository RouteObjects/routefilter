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

// FRR and IOS XE share first-match route-map syntax, but not the
// naming, allocation or definition of a terminal-AS predicate.
enum RouteMap {
    static let maximumTerms = Int(UInt16.max) - 1

    static func validName(_ name: String) -> Bool {
        // Leave space for the longest suffix: "-AS" and a ten-digit origin.
        name.utf8.count <= 50 && (try? PrefixListName(name)) != nil
    }

    static func render<F: IPAddressFamily>(
        _ policy: RouteFilter<F>, name: String, keyword: String,
        defineOrigin: (RouteFilterTerm<F>, Int) throws -> (reference: String, definition: String)
    ) rethrows -> String {
        var paths = [AutonomousSystemNumber: String]()
        var definitions = ""
        var entries = ""
        for (index, term) in policy.terms.enumerated() {
            let sequence = index + 1
            // Input labels can repeat with different contents. Only
            // share the origin predicate, never a list or a disposition.
            let list = "\(name)-P\(sequence)"
            for prefix in term.prefixes.prefixes {
                definitions += "\(keyword) prefix-list \(list) permit \(prefix)\n"
            }
            let path: String
            if let existing = paths[term.origin] {
                path = existing
            } else {
                let next = try defineOrigin(term, paths.count)
                definitions += next.definition
                paths[term.origin] = next.reference
                path = next.reference
            }

            // Both lists permit a match. Only the ordered route-map
            // entry decides disposition, including an explicit reject.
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
