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

/// An invalid policy definition, not a decision about a route.
public enum RouteFilterError: Error, Equatable {
    /// A missing policy must not silently become an empty deny-all policy.
    case emptyFilter
}

/// An ordered, single-family policy over exact announcements and terminal ASNs.
/// Evaluation performs no registry access, rendering or device configuration.
public struct RouteFilter<Family: IPAddressFamily>: Sendable {
    /// The original declaration order, including exceptions and repeated origins.
    public let terms: [RouteFilterTerm<Family>]

    /// Creates a nonempty policy or throws `RouteFilterError.emptyFilter`.
    public init(terms: [RouteFilterTerm<Family>]) throws {
        guard !terms.isEmpty else { throw RouteFilterError.emptyFilter }
        self.terms = terms
    }

    /// Returns the first matching action, or `.defaultReject` if no term matches.
    /// Supply a complete, ordered AS_SEQUENCE in displayed order, origin last.
    public func decision(
        for announcement: IPNetwork<Family>,
        asSequence: [AutonomousSystemNumber]
    ) -> RouteFilterDecision {
        // CHANGE: Preserve first-match semantics. An explicit exception can
        // precede a broader permit for the same origin, or vice versa.
        for (index, term) in terms.enumerated() where term.matches(announcement, asSequence: asSequence) {
            return .matched(termIndex: index, action: term.action)
        }
        return .defaultReject
    }
}

/// A policy over IPv4 unicast announcements.
public typealias IPv4RouteFilter = RouteFilter<V4>

/// A policy over IPv6 unicast announcements.
public typealias IPv6RouteFilter = RouteFilter<V6>
