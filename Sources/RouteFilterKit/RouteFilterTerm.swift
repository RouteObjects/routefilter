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
import PrefixListKit

/// One origin and its exact unicast announcements, for a single address family.
/// The caller supplies the association; a match is not proof of authorization.
public struct RouteFilterTerm<Family: IPAddressFamily>: Sendable {
    /// The required terminal ASN in the displayed AS_SEQUENCE.
    public let origin: AutonomousSystemNumber
    /// Exact network and length matches for this origin only.
    public let prefixes: ExactPrefixList<Family>
    /// The disposition when both conditions match.
    public let action: RouteFilterAction

    // CHANGE: Let renderers use exactly the terminal-AS predicate evaluated by matches.
    let originFilter: OriginASFilter

    /// Creates a term, throwing `ASPathFilterError` for an unsupported origin.
    public init(
        origin: AutonomousSystemNumber,
        prefixes: ExactPrefixList<Family>,
        action: RouteFilterAction
    ) throws {
        // CHANGE: A union of origins paired with a union of prefixes would
        // permit combinations that were never present in the input rows.
        self.originFilter = try OriginASFilter(origins: [origin])
        self.origin = origin
        self.prefixes = prefixes
        self.action = action
    }

    /// Tests a single ordered path, nearest AS first and origin last.
    /// An empty sequence never matches. Do not flatten sets or confederations.
    public func matches(_ announcement: IPNetwork<Family>, asSequence: [AutonomousSystemNumber]) -> Bool {
        originFilter.matches(asSequence: asSequence) && prefixes.matches(announcement)
    }
}
