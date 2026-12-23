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

/// Renders a standalone FRRouting route-map and its supporting lists.
/// Use a fresh, distinct name for each policy and family. This snapshot
/// neither replaces existing definitions nor attaches policy to a peer.
public enum FRRRouteFilterRenderer {
    // Share the final-deny reservation with the CLI so it can reject
    // oversized snapshots before constructing thousands of terms.
    package static let maximumTerms = RouteMap.maximumTerms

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

    // Let the CLI reject an invalid name before it waits for stdin.
    package static func validate(name: String) throws {
        guard RouteMap.validName(name) else { throw Error.invalidName }
    }

    private static func render<F: IPAddressFamily>(
        _ policy: RouteFilter<F>, name: String, keyword: String
    ) throws -> String {
        try validate(name: name)
        guard policy.terms.count <= maximumTerms else { throw Error.tooManyTerms }

        return RouteMap.render(policy, name: name, keyword: keyword) { term, _ in
            let path = "\(name)-AS\(term.origin)"
            return (path, "bgp as-path access-list \(path) permit _\(term.origin)$\n")
        }
    }
}
