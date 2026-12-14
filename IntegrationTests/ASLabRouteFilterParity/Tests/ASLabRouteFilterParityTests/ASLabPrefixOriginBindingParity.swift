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
import IRRdClient
import PrefixListKit
import RouteFilterKit
import Testing

@Test("AS-LAB: paired policy agrees with the fixture and recorded FRR decisions", arguments: [4, 6])
func asLabPrefixOriginBindingParity(_ family: Int) async throws {
    try await withLabPeer(LabSnapshot.load()) { port in
        let session = IRRdSessionConfiguration(
            host: "127.0.0.1", port: port, sources: ["LABA"], connectTimeout: .seconds(3), queryTimeout: .seconds(5))
        let membership = try await IRRdASSetClient(configuration: session).resolveASSet(ASSetName("AS-LAB"))
        try #require(membership.selectedSources == ["LABA"])
        try #require(membership.members.map(\.rawValue) == [64496, 64497])
        let client = IRRdOriginRouteClient(configuration: session)
        if family == 4 {
            let rows = try await client.ipv4Routes(for: membership.members)
            try checkBinding(rows, members: membership.members, family: family)
        } else {
            let rows = try await client.ipv6Routes(for: membership.members)
            try checkBinding(rows, members: membership.members, family: family)
        }
    }
}

private enum SnapshotError: Error, Equatable {
    case inconsistentMembership
}

// CHANGE: This adapter belongs to the consumer. The shipping library has
// no registry dependency. Missing rows and present-but-empty lists both
// fail construction, but are distinct errors.
private func makePolicy<F: IPAddressFamily>(
    _ routes: [ASOriginIPRoutes<F>], members: [AutonomousSystemNumber]
) throws -> RouteFilter<F> {
    guard routes.map(\.asn) == members, Set(members).count == members.count else {
        throw SnapshotError.inconsistentMembership
    }
    let terms = try routes.map { row in
        let list = try ExactPrefixList(name: PrefixListName("AS\(row.asn)-PREFIXES"), prefixes: row.prefixes)
        return try RouteFilterTerm(origin: row.asn, prefixes: list, action: .accept)
    }
    return try RouteFilter(terms: terms)
}

private func checkBinding<F: IPAddressFamily>(
    _ routes: [ASOriginIPRoutes<F>], members: [AutonomousSystemNumber], family: Int
) throws {
    let policy = try makePolicy(routes, members: members)
    // CHANGE: Flatten only for the deliberately over-permissive control.
    let union = try ExactPrefixList(name: PrefixListName("ALL"), prefixes: routes.flatMap(\.prefixes))
    let origins = try OriginASFilter(origins: members)
    let oracle: [BindingCase] = try fixture("as-lab-binding")
    let report: FRRReport = try fixture("binding-2026-12-13")
    // CHANGE: Even an extra registration outside the candidate matrix would
    // widen this policy. Check the entire attributed input before its verdicts.
    let registrations = routes.map {
        FRRReport.Registration(asn: $0.asn.rawValue, prefixes: $0.prefixes.map(\.description))
    }
    try #require(report.registry.source == "LABA")
    try #require(report.registry.attribution["ipv\(family)"] == registrations)
    try #require(oracle.count == 16)
    try #require(report.results.count == 6)

    for round in ["AS64496", "AS64497", "controls"] {
        let groups = report.results.filter { $0.family == family && $0.round == round }
        try #require(groups.count == 1)
        let observed = groups[0]
        let rows = oracle.filter { $0.round == round && IPNetwork<F>($0.prefix) != nil }
        try observed.check(rows)
        for row in rows {
            let prefix = try #require(IPNetwork<F>(row.prefix))
            let path = try row.path.split(separator: " ").map { token in
                try #require(AutonomousSystemNumber(String(token)))
            }
            let context = "\(round): \(prefix) via [\(row.path)]"
            let independent = union.matches(prefix) && origins.matches(asSequence: path)
            let decision = policy.decision(for: prefix, asSequence: path)
            #expect(independent == row.independent, "\(context)")
            #expect(independent == (observed.independent[row.prefix] == row.path), "\(context)")
            #expect((decision.action == .accept) == (observed.paired[row.prefix] == row.path), "\(context)")
            if row.paired {
                let index = try #require(["AS64496", "AS64497"].firstIndex(of: round))
                #expect(decision == .matched(termIndex: index, action: .accept), "\(context)")
            } else {
                #expect(decision == .defaultReject, "\(context)")
            }
        }
    }
}

@Test("Never drop an absent or empty origin row to make a partial policy")
func incompleteOriginResults() throws {
    let members = [AutonomousSystemNumber(64496), AutonomousSystemNumber(64497)]
    let network = try #require(IPv4Network("192.0.2.0/25"))
    let first = ASOriginIPv4Routes(asn: members[0], prefixes: [network])
    let empty = ASOriginIPv4Routes(asn: members[1], prefixes: [])
    #expect(throws: SnapshotError.inconsistentMembership) {
        try makePolicy([first], members: members)
    }
    #expect(throws: SnapshotError.inconsistentMembership) {
        try makePolicy([first, first], members: members)
    }
    #expect(throws: PrefixListError.emptyList) {
        try makePolicy([first, empty], members: members)
    }
}
