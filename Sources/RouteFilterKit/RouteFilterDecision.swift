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

/// The final disposition of an announcement in this policy.
public enum RouteFilterAction: Sendable, Equatable {
    case accept
    case reject
}

/// The disposition and its reason. Indices refer to the evaluated policy's
/// original term order, not a vendor sequence number or a persistent rule ID.
public enum RouteFilterDecision: Sendable, Equatable {
    /// The first matching term, indexed from zero.
    case matched(termIndex: Int, action: RouteFilterAction)
    /// No term matched. This is distinct from an explicit reject term.
    case defaultReject

    /// The effective action for callers that do not need the matching index.
    public var action: RouteFilterAction {
        switch self {
        case .matched(_, let action): action
        case .defaultReject: .reject
        }
    }
}
