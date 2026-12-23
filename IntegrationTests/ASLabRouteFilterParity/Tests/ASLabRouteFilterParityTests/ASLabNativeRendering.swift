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
import RouteFilterKit
import Testing

@Test("AS-LAB: Junos binds each origin to its prefixes and respects term order", arguments: [4, 6])
func asLabJunosRendering(_ family: Int) throws {
    if family == 4 {
        try checkNative(
            .junos, family: 4, exception: #require(IPv4Network("192.0.2.0/25")), render: JunosRouteFilterRenderer.render
        )
    } else {
        try checkNative(
            .junos, family: 6, exception: #require(IPv6Network("2001:db8::/48")),
            render: JunosRouteFilterRenderer.render)
    }
}

@Test("AS-LAB: IOS XE binds each origin to its prefixes and respects term order", arguments: [4, 6])
func asLabIOSXERendering(_ family: Int) throws {
    // All six policies must coexist. Each receives its own two
    // ACL numbers even where ASNs and term positions happen to agree.
    let base = family == 4 ? 101 : 201
    let numbers = ["PAIRED\(family)": base, "EXCEPTION\(family)": base + 10, "REVERSED\(family)": base + 20]
    if family == 4 {
        try checkNative(.iosXE, family: 4, exception: #require(IPv4Network("192.0.2.0/25"))) {
            try IOSXERouteFilterRenderer.render($0, name: $1, asPathStart: #require(numbers[$1]))
        }
    } else {
        try checkNative(.iosXE, family: 6, exception: #require(IPv6Network("2001:db8::/48"))) {
            try IOSXERouteFilterRenderer.render($0, name: $1, asPathStart: #require(numbers[$1]))
        }
    }
}

private enum Receiver {
    case junos
    case iosXE

    var exportKey: String {
        self == .junos ? "ROUTEFILTER_JUNOS_DIRECTORY" : "ROUTEFILTER_IOS_XE_DIRECTORY"
    }

    var recording: String {
        self == .junos ? "junos-binding-2026-12-23" : "ios-xe-binding-2026-12-23"
    }
}

// Junos reports hidden paths; IOS XE records pre- and post-policy views.
private struct NativeRecording: Decodable {
    struct Observation: Decodable {
        let round: String
        let prefix: String
        let path: String
        let accepted: [String]
        let hidden: [String]?
        let received: [String]?
    }

    let policy: [String]
    let observations: [Observation]
}

private func checkNative<F: IPAddressFamily>(
    _ receiver: Receiver, family: Int, exception: IPNetwork<F>,
    render: (RouteFilter<F>, String) throws -> String
) throws {
    let report: FRRReport = try fixture("binding-2026-12-13")
    let key = "ipv\(family)"
    try #require(report.registry.source == "LABA")
    let registrations = try #require(report.registry.attribution[key])
    let oracle: [BindingCase] = try fixture("as-lab-binding")
    let cases = oracle.filter { IPNetwork<F>($0.prefix) != nil }
    try #require(cases.count == 8)
    let configuration = try renderLab(
        registrations, candidates: cases, exception: exception, family: family, render: render)

    // A live run takes newly rendered definitions only. Do not replay
    // a saved device configuration or overwrite evidence from another run.
    if let directory = ProcessInfo.processInfo.environment[receiver.exportKey] {
        let url = URL(fileURLWithPath: directory, isDirectory: true).appendingPathComponent("\(key).conf")
        try Data(configuration.utf8).write(to: url, options: .withoutOverwriting)
        return
    }

    let recordings: [String: NativeRecording] = try fixture(receiver.recording)
    let measured = try #require(recordings[key])
    #expect(configuration == measured.policy.joined(separator: "\n") + "\n")
    try #require(measured.observations.count == cases.count)
    let phases = ["baseline", "independent", "paired", "exception", "reversed", "restored"]
    for row in cases {
        // The same NLRI reappears with different paths. Absence from
        // the active table alone is not evidence of a policy rejection.
        let matches = measured.observations.filter { $0.round == row.round && $0.prefix == row.prefix }
        try #require(matches.count == 1)
        let observed = matches[0]
        let target = row.round == "AS64496" && row.prefix == exception.description
        let expected = [true, row.independent, row.paired, row.paired && !target, row.paired, true]
        let context = "\(row.round) \(row.prefix) via [\(row.path)]"
        #expect(observed.path == row.path, "\(context)")
        #expect(observed.accepted == zip(phases, expected).filter { $0.1 }.map(\.0), "\(context)")
        switch receiver {
        case .junos:
            #expect(observed.hidden == zip(phases, expected).filter { !$0.1 }.map(\.0), "\(context)")
        case .iosXE:
            #expect(observed.received == phases, "\(context)")
        }
    }
}
