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
import Foundation
import IRRdClient
import PrefixListKit
import RouteFilterKit
import Testing

@Test("AS-LAB: render paired and opposite first-match policies for FRR", arguments: [4, 6])
func asLabFRRRendering(_ family: Int) throws {
    if family == 4 {
        try checkLab(family: 4, exception: #require(IPv4Network("192.0.2.0/25")), render: FRRRouteFilterRenderer.render)
    } else {
        try checkLab(
            family: 6, exception: #require(IPv6Network("2001:db8::/48")), render: FRRRouteFilterRenderer.render)
    }
}

private func checkLab<F: IPAddressFamily>(
    family: Int, exception: IPNetwork<F>, render: (RouteFilter<F>, String) throws -> String
) throws {
    let report: FRRReport = try fixture("binding-2026-12-13")
    let key = "ipv\(family)"
    let expected = try #require(report.registry.attribution[key])

    // CHANGE: Ordinary tests stay offline. The isolated lab supplies a fresh
    // asroutes --json snapshot per family after tearing down its registry.
    let directory = ProcessInfo.processInfo.environment["ROUTEFILTER_ASLAB_DIRECTORY"].map {
        URL(fileURLWithPath: $0, isDirectory: true)
    }
    let registrations: [FRRReport.Registration]
    if let directory {
        let data = try Data(contentsOf: directory.appendingPathComponent("\(key).json"))
        registrations = try JSONDecoder().decode([FRRReport.Registration].self, from: data)
        try #require(registrations == expected)
    } else {
        registrations = expected
    }

    let oracle: [BindingCase] = try fixture("as-lab-binding")
    let candidates = oracle.filter { IPNetwork<F>($0.prefix) != nil }
    try #require(candidates.count == 8)
    let configuration = try renderLab(
        registrations, candidates: candidates, exception: exception, family: family, render: render)
    if let directory {
        try Data(configuration.utf8).write(
            to: directory.appendingPathComponent("\(key).conf"), options: .withoutOverwriting)
    } else {
        // CHANGE: Offline runs must exercise the same commands as FRR saw.
        // Never feed a recorded configuration back into a live experiment.
        let measured: FRRReport = try fixture("swift-binding-2026-12-14")
        try #require(measured.registry.source == "LABA")
        try #require(measured.registry.attribution[key] == registrations)
        try #require(measured.filteredCounterOrder == ["independent", "paired", "exception", "reversed"])
        let start4 = try #require(measured.policy.firstIndex { $0.hasPrefix("ip prefix-list PAIRED4-") })
        let start6 = try #require(measured.policy.firstIndex { $0.hasPrefix("ipv6 prefix-list PAIRED6-") })
        try #require(start4 < start6)
        let lines = family == 4 ? measured.policy[start4..<start6] : measured.policy[start6...]
        #expect(configuration == lines.joined(separator: "\n") + "\n")
        let results = measured.results.filter { $0.family == family }
        try #require(results.map(\.round) == ["AS64496", "AS64497", "controls"])
        for result in results {
            try result.check(candidates.filter { $0.round == result.round }, exceptionPrefix: exception.description)
        }
    }
}

// CHANGE: Exercise both native renderers with exactly the same three typed
// policies, including the same one-term swap and per-announcement oracle.
func renderLab<F: IPAddressFamily>(
    _ registrations: [FRRReport.Registration], candidates: [BindingCase], exception: IPNetwork<F>, family: Int,
    render: (RouteFilter<F>, String) throws -> String
) throws -> String {
    let members = [AutonomousSystemNumber(64496), AutonomousSystemNumber(64497)]
    let rows = try registrations.map { row in
        let prefixes = try row.prefixes.map { try #require(IPNetwork<F>($0)) }
        return ASOriginIPRoutes(asn: AutonomousSystemNumber(row.asn), prefixes: prefixes)
    }
    let paired = try makePolicy(rows, members: members)
    let deny = try RouteFilterTerm(
        origin: members[0], prefixes: ExactPrefixList(name: PrefixListName("EXCEPTION"), prefixes: [exception]),
        action: .reject)
    // CHANGE: Swap only the two overlapping terms. The other origin's
    // registration, including the shared IPv4 prefix, must remain intact.
    let exceptionFirst = try RouteFilter(terms: [deny] + paired.terms)
    var swapped = exceptionFirst.terms
    swapped.swapAt(0, 1)
    let permitFirst = try RouteFilter(terms: swapped)

    var changes = 0
    for row in candidates {
        let prefix = try #require(IPNetwork<F>(row.prefix))
        let path = try row.path.split(separator: " ").map { try #require(AutonomousSystemNumber(String($0))) }
        let context = "\(row.round): \(prefix) via [\(row.path)]"
        let original = paired.decision(for: prefix, asSequence: path)
        let before = exceptionFirst.decision(for: prefix, asSequence: path)
        let after = permitFirst.decision(for: prefix, asSequence: path)
        let target = row.round == "AS64496" && prefix == exception
        #expect(original.action == (row.paired ? .accept : .reject), "\(context)")
        #expect(after.action == original.action, "\(context)")
        if target {
            #expect(before == .matched(termIndex: 0, action: .reject), "\(context)")
            #expect(after == .matched(termIndex: 0, action: .accept), "\(context)")
        } else {
            #expect(before.action == original.action, "\(context)")
        }
        if before.action != after.action { changes += 1 }
    }
    #expect(changes == 1)
    return try render(paired, "PAIRED\(family)") + render(exceptionFirst, "EXCEPTION\(family)")
        + render(permitFirst, "REVERSED\(family)")
}
