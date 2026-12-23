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

@Suite("IOS XE numbered origin ACLs and ordered route-maps")
struct IOSXERouteFilterRendererTests {
    @Test("A repeated origin reuses its number but never a term's list or action")
    func orderedIPv4() throws {
        let shared = try #require(IPv4Network("192.0.2.0/25"))
        let exclusive = try #require(IPv4Network("192.0.2.128/25"))
        let label = try PrefixListName("SAME")
        let one = try ExactPrefixList(name: label, prefixes: [shared])
        let both = try ExactPrefixList(name: label, prefixes: [exclusive, shared, shared])
        let first = AutonomousSystemNumber(64497)
        let second = AutonomousSystemNumber(64496)
        let policy = try IPv4RouteFilter(terms: [
            RouteFilterTerm(origin: first, prefixes: one, action: .reject),
            RouteFilterTerm(origin: second, prefixes: one, action: .accept),
            RouteFilterTerm(origin: first, prefixes: both, action: .accept),
        ])
        let expected = """
            ip prefix-list LAB4-P1 permit 192.0.2.0/25
            ip as-path access-list 499 permit _64497$
            ip prefix-list LAB4-P2 permit 192.0.2.0/25
            ip as-path access-list 500 permit _64496$
            ip prefix-list LAB4-P3 permit 192.0.2.0/25
            ip prefix-list LAB4-P3 permit 192.0.2.128/25
            route-map LAB4 deny 1
             match ip address prefix-list LAB4-P1
             match as-path 499
            exit
            route-map LAB4 permit 2
             match ip address prefix-list LAB4-P2
             match as-path 500
            exit
            route-map LAB4 permit 3
             match ip address prefix-list LAB4-P3
             match as-path 499
            exit
            route-map LAB4 deny 4
            exit

            """
        #expect(try IOSXERouteFilterRenderer.render(policy, name: "LAB4", asPathStart: 499) == expected)
        #expect(throws: IOSXERouteFilterRenderer.Error.insufficientASPathNumbers) {
            try IOSXERouteFilterRenderer.render(policy, name: "LAB4", asPathStart: 500)
        }
    }

    @Test("IPv6 uses an IPv6 prefix-list and a decimal IP AS-path ACL")
    func exactIPv6() throws {
        let zero = try #require(IPv6Network("::/0"))
        let host = try #require(IPv6Network("2001:db8::1/128"))
        let list = try ExactPrefixList(name: PrefixListName("LAB"), prefixes: [host, zero])
        let policy = try IPv6RouteFilter(terms: [
            RouteFilterTerm(origin: AutonomousSystemNumber(4_200_000_000), prefixes: list, action: .accept)
        ])
        let expected = """
            ipv6 prefix-list LAB_IN-6-P1 permit ::/0
            ipv6 prefix-list LAB_IN-6-P1 permit 2001:db8::1/128
            ip as-path access-list 1 permit _4200000000$
            route-map LAB_IN-6 permit 1
             match ipv6 address prefix-list LAB_IN-6-P1
             match as-path 1
            exit
            route-map LAB_IN-6 deny 2
            exit

            """
        #expect(try IOSXERouteFilterRenderer.render(policy, name: "LAB_IN-6", asPathStart: 1) == expected)
    }

    @Test("Bound names, ACL numbers and the final deny sequence independently")
    func limits() throws {
        let prefix = try #require(IPv4Network("0.0.0.0/0"))
        let list = try ExactPrefixList(name: PrefixListName("LAB"), prefixes: [prefix])
        let term = try RouteFilterTerm(origin: AutonomousSystemNumber(64496), prefixes: list, action: .accept)
        let policy = try IPv4RouteFilter(terms: [term])
        let longest = String(repeating: "X", count: 50)
        let last = try IOSXERouteFilterRenderer.render(policy, name: longest, asPathStart: 500)
        #expect(last.hasPrefix("ip prefix-list \(longest)-P1 permit 0.0.0.0/0\nip as-path access-list 500 "))
        for name in ["", "-A", "1", "A B", "_A", "A\nexit", "Å", "A;", longest + "X"] {
            #expect(throws: IOSXERouteFilterRenderer.Error.invalidName) {
                try IOSXERouteFilterRenderer.render(policy, name: name, asPathStart: 1)
            }
        }
        for start in [Int.min, -1, 0, 501, Int.max] {
            #expect(throws: IOSXERouteFilterRenderer.Error.invalidASPathStart) {
                try IOSXERouteFilterRenderer.render(policy, name: "LAB", asPathStart: start)
            }
        }
        let oversized = try IPv4RouteFilter(terms: Array(repeating: term, count: 65_535))
        #expect(throws: IOSXERouteFilterRenderer.Error.tooManyTerms) {
            try IOSXERouteFilterRenderer.render(oversized, name: "LAB", asPathStart: 1)
        }
    }
}
