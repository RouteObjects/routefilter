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
import RouteFilterKit
import Testing

@Suite("FRR route-map rendering")
struct FRRRouteFilterRendererTests {
    @Test("Repeated labels stay separate, repeated origins share an ACL, and the exception stays first")
    func orderedIPv4() throws {
        let shared = try #require(IPv4Network("192.0.2.0/25"))
        let exclusive = try #require(IPv4Network("192.0.2.128/25"))
        let label = try PrefixListName("SAME")
        let one = try ExactPrefixList(name: label, prefixes: [shared])
        let both = try ExactPrefixList(name: label, prefixes: [exclusive, shared, shared])
        let as64496 = AutonomousSystemNumber(64496)
        let as64497 = AutonomousSystemNumber(64497)
        let policy = try IPv4RouteFilter(terms: [
            RouteFilterTerm(origin: as64496, prefixes: one, action: .reject),
            RouteFilterTerm(origin: as64496, prefixes: both, action: .accept),
            RouteFilterTerm(origin: as64497, prefixes: one, action: .accept),
        ])

        let expected = """
            ip prefix-list LAB4-P1 permit 192.0.2.0/25
            bgp as-path access-list LAB4-AS64496 permit _64496$
            ip prefix-list LAB4-P2 permit 192.0.2.0/25
            ip prefix-list LAB4-P2 permit 192.0.2.128/25
            ip prefix-list LAB4-P3 permit 192.0.2.0/25
            bgp as-path access-list LAB4-AS64497 permit _64497$
            route-map LAB4 deny 1
             match ip address prefix-list LAB4-P1
             match as-path LAB4-AS64496
            exit
            route-map LAB4 permit 2
             match ip address prefix-list LAB4-P2
             match as-path LAB4-AS64496
            exit
            route-map LAB4 permit 3
             match ip address prefix-list LAB4-P3
             match as-path LAB4-AS64497
            exit
            route-map LAB4 deny 4
            exit

            """
        let rendered = try FRRRouteFilterRenderer.render(policy, name: "LAB4")
        #expect(rendered == expected)
        #expect(try FRRRouteFilterRenderer.render(policy, name: "LAB4") == rendered)
    }

    @Test("IPv6 uses exact lengths and a decimal four-octet origin")
    func exactIPv6() throws {
        let zero = try #require(IPv6Network("::/0"))
        let host = try #require(IPv6Network("2001:db8::1/128"))
        let list = try ExactPrefixList(name: PrefixListName("LAB"), prefixes: [host, zero])
        let policy = try IPv6RouteFilter(terms: [
            RouteFilterTerm(origin: AutonomousSystemNumber(65536), prefixes: list, action: .accept)
        ])
        let expected = """
            ipv6 prefix-list LAB-IN_6-P1 permit ::/0
            ipv6 prefix-list LAB-IN_6-P1 permit 2001:db8::1/128
            bgp as-path access-list LAB-IN_6-AS65536 permit _65536$
            route-map LAB-IN_6 permit 1
             match ipv6 address prefix-list LAB-IN_6-P1
             match as-path LAB-IN_6-AS65536
            exit
            route-map LAB-IN_6 deny 2
            exit

            """
        #expect(try FRRRouteFilterRenderer.render(policy, name: "LAB-IN_6") == expected)
    }

    @Test("Policy names are bounded ASCII tokens and leave room for generated suffixes")
    func nameValidation() throws {
        let policy = try IPv4RouteFilter(terms: [sampleTerm()])
        let longest = String(repeating: "A", count: 50)
        let rendered = try FRRRouteFilterRenderer.render(policy, name: longest)
        #expect(rendered.hasPrefix("ip prefix-list \(longest)-P1 permit "))
        for name in ["", "1LAB", "-LAB", "_LAB", "LAB A", "LAB\nexit", "LAB;", "LÅB", longest + "A"] {
            #expect(throws: FRRRouteFilterRenderer.Error.invalidName) {
                try FRRRouteFilterRenderer.render(policy, name: name)
            }
        }
    }

    @Test("The last route-map sequence is reserved for default rejection")
    func sequenceOverflow() throws {
        let policy = try IPv4RouteFilter(terms: Array(repeating: sampleTerm(), count: 65_535))
        #expect(throws: FRRRouteFilterRenderer.Error.tooManyTerms) {
            try FRRRouteFilterRenderer.render(policy, name: "LAB")
        }
    }

    private func sampleTerm() throws -> RouteFilterTerm<V4> {
        let network = try #require(IPv4Network("192.0.2.0/25"))
        let list = try ExactPrefixList(name: PrefixListName("LAB"), prefixes: [network])
        return try RouteFilterTerm(origin: AutonomousSystemNumber(64496), prefixes: list, action: .accept)
    }
}
