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

/// Renders a new IOS XE route-map and its supporting lists, without attaching
/// it to a peer. Reserve a fresh name and consecutive, unused AS-path ACL
/// numbers across all policies and families. Requires decimal (asplain) ASNs.
public enum IOSXERouteFilterRenderer {
    package static let asPathNumbers = 1...500

    public enum Error: Swift.Error, Equatable {
        /// Expected an ASCII letter followed by up to 49 letters, digits, hyphens or underscores.
        case invalidName
        /// The first AS-path access-list number must be in 1...500.
        case invalidASPathStart
        /// Each distinct origin needs one number, and allocation cannot wrap past 500.
        case insufficientASPathNumbers
        /// Reserve the last route-map sequence for unconditional rejection.
        case tooManyTerms
    }

    /// Renders ordered IPv4 terms with a final deny and trailing LF. Assigns
    /// one ACL per distinct origin in first-seen order, starting at `asPathStart`.
    public static func render(_ policy: IPv4RouteFilter, name: String, asPathStart: Int) throws -> String {
        try render(policy, name: name, asPathStart: asPathStart, keyword: "ip")
    }

    /// Renders ordered IPv6 terms with a final deny and trailing LF. Assigns
    /// one ACL per distinct origin in first-seen order, starting at `asPathStart`.
    public static func render(_ policy: IPv6RouteFilter, name: String, asPathStart: Int) throws -> String {
        try render(policy, name: name, asPathStart: asPathStart, keyword: "ipv6")
    }

    package static func validate(name: String, asPathStart: Int) throws {
        guard RouteMap.validName(name) else { throw Error.invalidName }
        guard asPathNumbers.contains(asPathStart) else { throw Error.invalidASPathStart }
    }

    private static func render<F: IPAddressFamily>(
        _ policy: RouteFilter<F>, name: String, asPathStart: Int, keyword: String
    ) throws -> String {
        try validate(name: name, asPathStart: asPathStart)
        guard policy.terms.count <= RouteMap.maximumTerms else { throw Error.tooManyTerms }
        return try RouteMap.render(policy, name: name, keyword: keyword) { term, offset in
            // Using the term sequence here would waste numbers on repeated
            // origins. Never wrap, widen an ACL, or silently drop a later origin.
            let number = asPathStart + offset
            guard asPathNumbers.contains(number) else { throw Error.insufficientASPathNumbers }
            let definition = try ASPathFilterRenderer.iosXE(number: number).render(term.originFilter)
            return (String(number), definition)
        }
    }
}
