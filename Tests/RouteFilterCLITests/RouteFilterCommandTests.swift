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

import Foundation
import Testing

@testable import RouteFilterCLI

@Suite("routefilter stdin and policy output")
struct RouteFilterCommandTests {
    private let arguments = ["--vendor", "frr", "--name", "LAB"]

    @Test("AS-LAB IPv4 keeps the shared registration under both origins")
    func ipv4() throws {
        let input = """
            [
              {"asn":64496,"prefixes":["192.0.2.0/25","192.0.2.128/25"]},
              {"asn":64497,"prefixes":["192.0.2.0/25"]}
            ]
            """
        let expected = """
            ip prefix-list LAB-P1 permit 192.0.2.0/25
            ip prefix-list LAB-P1 permit 192.0.2.128/25
            bgp as-path access-list LAB-AS64496 permit _64496$
            ip prefix-list LAB-P2 permit 192.0.2.0/25
            bgp as-path access-list LAB-AS64497 permit _64497$
            route-map LAB permit 1
             match ip address prefix-list LAB-P1
             match as-path LAB-AS64496
            exit
            route-map LAB permit 2
             match ip address prefix-list LAB-P2
             match as-path LAB-AS64497
            exit
            route-map LAB deny 3
            exit

            """
        #expect(try output(input + "\n") == expected)
    }

    @Test("AS-LAB IPv6 infers the family and follows input order, not ASN order")
    func ipv6() throws {
        let input = """
            [{"asn":64497,"prefixes":["2001:db8:1::/48"]},{"asn":64496,"prefixes":["2001:db8::/48"]}]
            """
        let expected = """
            ipv6 prefix-list LAB-P1 permit 2001:db8:1::/48
            bgp as-path access-list LAB-AS64497 permit _64497$
            ipv6 prefix-list LAB-P2 permit 2001:db8::/48
            bgp as-path access-list LAB-AS64496 permit _64496$
            route-map LAB permit 1
             match ipv6 address prefix-list LAB-P1
             match as-path LAB-AS64497
            exit
            route-map LAB permit 2
             match ipv6 address prefix-list LAB-P2
             match as-path LAB-AS64496
            exit
            route-map LAB deny 3
            exit

            """
        #expect(try output(input) == expected)
    }

    @Test(
        "Junos infers the family and binds each exact list to the ASN in input order",
        arguments: ["192.0.2.0/25", "2001:db8::/48"])
    func junos(_ prefix: String) throws {
        let input = #"[{"asn":64497,"prefixes":["\#(prefix)"]},{"asn":64496,"prefixes":["\#(prefix)"]}]"#
        let expected = """
            set policy-options prefix-list LAB-P1 \(prefix)
            set policy-options as-path-group LAB-AS64497 as-path AS64497 ".* 64497"
            set policy-options prefix-list LAB-P2 \(prefix)
            set policy-options as-path-group LAB-AS64496 as-path AS64496 ".* 64496"
            set policy-options policy-statement LAB term T1 from prefix-list LAB-P1
            set policy-options policy-statement LAB term T1 from as-path-group LAB-AS64497
            set policy-options policy-statement LAB term T1 then accept
            set policy-options policy-statement LAB term T2 from prefix-list LAB-P2
            set policy-options policy-statement LAB term T2 from as-path-group LAB-AS64496
            set policy-options policy-statement LAB term T2 then accept
            set policy-options policy-statement LAB term DEFAULT then reject

            """
        #expect(try output(input, vendor: "junos") == expected)
    }

    @Test("A four-octet origin keeps its covered more-specific but not an exact duplicate")
    func exactPrefixes() throws {
        let result = try output(#"[{"asn":65536,"prefixes":["192.0.2.0/25","192.0.2.0/24","192.0.2.0/25"]}]"#)
        let expected = [
            "ip prefix-list LAB-P1 permit 192.0.2.0/24",
            "ip prefix-list LAB-P1 permit 192.0.2.0/25",
            "bgp as-path access-list LAB-AS65536 permit _65536$",
        ]
        #expect(result.split(separator: "\n").prefix(3).map(String.init) == expected)
    }

    @Test("Invalid options and unsafe names fail before stdin")
    func options() {
        #expect(RouteFilterCommand.configuration.version == "0.1.0")
        for options in [
            [], ["--vendor", "frr"], ["--name", "LAB"], ["--vendor", "ios-xe", "--name", "LAB"],
            ["--vendor", "junos", "--name", "LAB_4"], ["--vendor", "junos", "--name", "LAB\nexit"],
            ["--vendor", "junos", "--name", String(repeating: "A", count: 51)],
            arguments + ["--unknown"], ["--vendor", "frr", "--name", "LAB\nexit"],
            ["--vendor", "frr", "--name", String(repeating: "A", count: 51)],
        ] {
            #expect(throws: (any Error).self, "\(options)") {
                try RouteFilterCommand.parse(options)
            }
        }
    }

    @Test("Bad input fails the whole document, even after a valid registration", arguments: ["frr", "junos"])
    func invalidInput(_ vendor: String) throws {
        let command = try RouteFilterCommand.parse(["--vendor", vendor, "--name", "LAB"])
        let first = #"{"asn":64496,"prefixes":["192.0.2.0/25"]}"#
        var invalid = ["", "[]", "null", "192.0.2.0/25\n", first, "[\(first)", "[\(first)] garbage", "[\(first), ]"]
        for row in [
            "{}", #"{"asn":64497}"#, #"{"prefixes":["192.0.2.128/25"]}"#,
            #"{"asn":64497,"asn":64498,"prefixes":["192.0.2.0/25"]}"#,
            #"{"asn":64497,"prefixes":["192.0.2.0/25"],"prefixes":[]}"#,
            #"{"asn":64497,"prefixes":["192.0.2.0/25", ]}"#,
            #"{"asn":64497,"prefixes":["192.0.2.0/25"],}"#,
            #"{"asn":64497,"prefixes":"192.0.2.0/25"}"#, #"{"asn":64497,"prefixes":[1]}"#,
            #"{"asn":64497,"prefixes":[]}"#, #"{"asn":64496,"prefixes":["192.0.2.128/25"]}"#,
            #"{"asn":64497,"prefixes":["192.0.2.0/25"],"action":"reject"}"#,
            #"{"asn":64497,"prefixes":["2001:db8::/48"]}"#,
            #"{"asn":64497,"prefixes":["192.0.2.0/25","2001:db8::/48"]}"#,
        ] {
            invalid.append("[\(first),\(row)]")
        }
        for asn in [
            "0", "23456", "65535", "4294967295", "4294967296", "-1", "1.5", "1.0", "1e2", "true", "null", #""64497""#,
        ] {
            invalid.append(#"[{"asn":\#(asn),"prefixes":["192.0.2.0/25"]}]"#)
        }
        for prefix in ["", "bad", "192.0.2.1/25", "192.0.2.0/33", "2001:db8::1/48", "2001:DB8::/48", "192.0.2.0/25^+"] {
            invalid.append(#"[{"asn":64496,"prefixes":["\#(prefix)"]}]"#)
        }
        for input in invalid {
            var chunks = [Data(input.utf8)].makeIterator()
            #expect(throws: (any Error).self, "\(input)") {
                try command.execute(read: { _ in chunks.next() }, write: { _ in Issue.record("Partial output") })
            }
        }
    }

    @Test("Accept an exact byte budget; reject the next byte even when it arrives separately")
    func byteLimit() throws {
        let input = Data(#"[{"prefixes":["2001:db8::\/48"],"asn":64496}]"#.utf8)
        var valid = [input].makeIterator()
        let output = try OriginInput.render(vendor: .frr, name: "LAB", byteLimit: input.count) { _ in valid.next() }
        #expect(output.contains("ipv6 prefix-list LAB-P1 permit 2001:db8::/48\n"))

        var excessive = [input, Data([10])].makeIterator()
        #expect(throws: (any Error).self) {
            try OriginInput.render(vendor: .frr, name: "LAB", byteLimit: input.count) { _ in excessive.next() }
        }
    }

    @Test("Input and output failures propagate")
    func ioFailures() throws {
        enum Failure: Error { case read, write }
        let command = try RouteFilterCommand.parse(arguments)
        let valid = Data(#"[{"asn":64496,"prefixes":["192.0.2.0/25"]}]"#.utf8)
        var chunks = [valid].makeIterator()
        #expect(throws: Failure.read) {
            try command.execute(
                read: { _ in
                    guard let data = chunks.next() else { throw Failure.read }
                    return data
                }, write: { _ in Issue.record("Partial output") })
        }
        var complete = [valid].makeIterator()
        #expect(throws: Failure.write) {
            try command.execute(read: { _ in complete.next() }, write: { _ in throw Failure.write })
        }
    }

    private func output(_ input: String, vendor: String = "frr") throws -> String {
        let command = try RouteFilterCommand.parse(["--vendor", vendor, "--name", "LAB"])
        var bytes = input.utf8.makeIterator()
        var writes = [Data]()
        try command.execute(read: { _ in bytes.next().map { Data([$0]) } }, write: { writes.append($0) })
        try #require(writes.count == 1)
        return try #require(String(data: writes[0], encoding: .utf8))
    }
}
