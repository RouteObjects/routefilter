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

@Suite("Junos policy-statement rendering")
struct JunosRouteFilterRendererTests {
    @Test("The exception and permit keep distinct prefix lists and share only their origin test")
    func orderedIPv4() throws {
        let shared = try #require(IPv4Network("192.0.2.0/25"))
        let exclusive = try #require(IPv4Network("192.0.2.128/25"))
        let label = try PrefixListName("INPUT_LABEL")
        let one = try ExactPrefixList(name: label, prefixes: [shared])
        let both = try ExactPrefixList(name: label, prefixes: [exclusive, shared, shared])
        let exceptionOrigin = AutonomousSystemNumber(64496)
        let otherOrigin = AutonomousSystemNumber(64497)
        let policy = try IPv4RouteFilter(terms: [
            RouteFilterTerm(origin: exceptionOrigin, prefixes: one, action: .reject),
            RouteFilterTerm(origin: exceptionOrigin, prefixes: both, action: .accept),
            RouteFilterTerm(origin: otherOrigin, prefixes: one, action: .accept),
        ])
        let expected = """
            set policy-options prefix-list LAB4-P1 192.0.2.0/25
            set policy-options as-path-group LAB4-AS64496 as-path AS64496 ".* 64496"
            set policy-options prefix-list LAB4-P2 192.0.2.0/25
            set policy-options prefix-list LAB4-P2 192.0.2.128/25
            set policy-options prefix-list LAB4-P3 192.0.2.0/25
            set policy-options as-path-group LAB4-AS64497 as-path AS64497 ".* 64497"
            set policy-options policy-statement LAB4 term T1 from prefix-list LAB4-P1
            set policy-options policy-statement LAB4 term T1 from as-path-group LAB4-AS64496
            set policy-options policy-statement LAB4 term T1 then reject
            set policy-options policy-statement LAB4 term T2 from prefix-list LAB4-P2
            set policy-options policy-statement LAB4 term T2 from as-path-group LAB4-AS64496
            set policy-options policy-statement LAB4 term T2 then accept
            set policy-options policy-statement LAB4 term T3 from prefix-list LAB4-P3
            set policy-options policy-statement LAB4 term T3 from as-path-group LAB4-AS64497
            set policy-options policy-statement LAB4 term T3 then accept
            set policy-options policy-statement LAB4 term DEFAULT then reject

            """
        #expect(try JunosRouteFilterRenderer.render(policy, name: "LAB4") == expected)
    }

    @Test("IPv6 retains exact default and host routes and a four-octet AS in decimal")
    func exactIPv6() throws {
        let zero = try #require(IPv6Network("::/0"))
        let host = try #require(IPv6Network("2001:db8::1/128"))
        let list = try ExactPrefixList(name: PrefixListName("INPUT"), prefixes: [host, zero])
        let policy = try IPv6RouteFilter(terms: [
            RouteFilterTerm(origin: AutonomousSystemNumber(65536), prefixes: list, action: .accept)
        ])
        let expected = """
            set policy-options prefix-list LAB-6-P1 ::/0
            set policy-options prefix-list LAB-6-P1 2001:db8::1/128
            set policy-options as-path-group LAB-6-AS65536 as-path AS65536 ".* 65536"
            set policy-options policy-statement LAB-6 term T1 from prefix-list LAB-6-P1
            set policy-options policy-statement LAB-6 term T1 from as-path-group LAB-6-AS65536
            set policy-options policy-statement LAB-6 term T1 then accept
            set policy-options policy-statement LAB-6 term DEFAULT then reject

            """
        #expect(try JunosRouteFilterRenderer.render(policy, name: "LAB-6") == expected)
    }

    @Test("Policy name reserves the complete AS-path suffix and rejects nonportable tokens")
    func nameValidation() throws {
        let prefix = try #require(IPv4Network("0.0.0.0/0"))
        let list = try ExactPrefixList(name: PrefixListName("INPUT"), prefixes: [prefix])
        let policy = try IPv4RouteFilter(terms: [
            RouteFilterTerm(origin: AutonomousSystemNumber(4_200_000_000), prefixes: list, action: .accept)
        ])
        let longest = String(repeating: "A", count: 50)
        let rendered = try JunosRouteFilterRenderer.render(policy, name: longest)
        #expect(rendered.contains("from as-path-group \(longest)-AS4200000000\n"))
        for name in ["", "1LAB", "-LAB", "LAB_A", "A B", "LAB\nexit", "A;", "LÅB", longest + "A"] {
            #expect(throws: JunosRouteFilterRenderer.Error.invalidName) {
                try JunosRouteFilterRenderer.render(policy, name: name)
            }
        }
    }
}
