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
import RouteFilterKit
import Testing

@Suite("Ordered prefix and origin terms")
struct RouteFilterTests {
    private let as64496 = AutonomousSystemNumber(64496)
    private let as64497 = AutonomousSystemNumber(64497)

    @Test("A terminal ASN must match the exact announcement in the same term")
    func binding() throws {
        let shared = try #require(IPv4Network("192.0.2.0/25"))
        let exclusive = try #require(IPv4Network("192.0.2.128/25"))
        let first = try ExactPrefixList(name: PrefixListName("A"), prefixes: [exclusive, shared, shared])
        let second = try ExactPrefixList(name: PrefixListName("B"), prefixes: [shared])
        let policy = try IPv4RouteFilter(terms: [
            RouteFilterTerm(origin: as64496, prefixes: first, action: .accept),
            RouteFilterTerm(origin: as64497, prefixes: second, action: .accept),
        ])

        #expect(policy.terms[0].prefixes.prefixes == [shared, exclusive])
        #expect(policy.terms[0].matches(exclusive, asSequence: [as64497, as64496]))
        #expect(!policy.terms[0].matches(exclusive, asSequence: [as64496, as64497]))
        #expect(policy.decision(for: shared, asSequence: [as64496]) == .matched(termIndex: 0, action: .accept))
        #expect(
            policy.decision(for: shared, asSequence: [as64497, as64497]) == .matched(termIndex: 1, action: .accept))
        #expect(policy.decision(for: exclusive, asSequence: [as64496, as64497]) == .defaultReject)
        #expect(policy.decision(for: shared, asSequence: []) == .defaultReject)
        for literal in ["192.0.2.0/24", "192.0.2.0/26"] {
            let network = try #require(IPv4Network(literal))
            #expect(policy.decision(for: network, asSequence: [as64496]) == .defaultReject)
        }
    }

    @Test("IPv6 exception order and explicit versus implicit rejection")
    func firstMatch() throws {
        let one = try #require(IPv6Network("2001:db8::/48"))
        let two = try #require(IPv6Network("2001:db8:1::/48"))
        let exception = try RouteFilterTerm(
            origin: as64496, prefixes: ExactPrefixList(name: PrefixListName("EXCEPTION"), prefixes: [one]),
            action: .reject)
        let permit = try RouteFilterTerm(
            origin: as64496, prefixes: ExactPrefixList(name: PrefixListName("BOTH"), prefixes: [one, two]),
            action: .accept)
        let policy = try IPv6RouteFilter(terms: [exception, permit])
        let reversed = try IPv6RouteFilter(terms: [permit, exception])

        let explicit = policy.decision(for: one, asSequence: [as64496])
        let implicit = policy.decision(for: one, asSequence: [as64497])
        #expect(explicit == .matched(termIndex: 0, action: .reject))
        #expect(implicit == .defaultReject)
        #expect(explicit.action == .reject)
        #expect(implicit.action == .reject)
        #expect(policy.decision(for: two, asSequence: [as64496]) == .matched(termIndex: 1, action: .accept))
        #expect(reversed.decision(for: one, asSequence: [as64496]) == .matched(termIndex: 0, action: .accept))
    }

    @Test("Four-octet origin and the default network are exact values")
    func fourOctets() throws {
        let origin = AutonomousSystemNumber(65536)
        let zero = try #require(IPv4Network("0.0.0.0/0"))
        let host = try #require(IPv4Network("192.0.2.1/32"))
        let list = try ExactPrefixList(name: PrefixListName("DEFAULT"), prefixes: [zero])
        let term = try RouteFilterTerm(origin: origin, prefixes: list, action: .accept)
        let policy = try RouteFilter(terms: [term])

        #expect(policy.decision(for: zero, asSequence: [as64496, origin]).action == .accept)
        #expect(policy.decision(for: host, asSequence: [origin]) == .defaultReject)
        #expect(policy.decision(for: zero, asSequence: [origin, as64496]) == .defaultReject)
    }

    @Test("Invalid policy inputs fail at construction, not as a routing decision")
    func invalidInputs() throws {
        #expect(throws: RouteFilterError.emptyFilter) { try IPv4RouteFilter(terms: []) }
        let name = try PrefixListName("LAB")
        #expect(throws: PrefixListError.emptyList) { try ExactPrefixList<V6>(name: name, prefixes: []) }
        let network = try #require(IPv6Network("2001:db8::/48"))
        let list = try ExactPrefixList(name: name, prefixes: [network])
        for value: UInt32 in [0, 23456, 65535, .max] {
            let invalid = AutonomousSystemNumber(value)
            #expect(throws: ASPathFilterError.unsupportedOrigin(invalid)) {
                try RouteFilterTerm(origin: invalid, prefixes: list, action: .accept)
            }
        }
    }
}
