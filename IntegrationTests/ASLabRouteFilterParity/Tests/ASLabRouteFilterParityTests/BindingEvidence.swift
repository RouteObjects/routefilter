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

/// Expected inputs and decisions, written independently of the FRR run.
struct BindingCase: Decodable {
    let round: String
    let prefix: String
    let path: String
    let independent: Bool
    let paired: Bool
}

/// Only the operational evidence is consumed; rendered command text is not an oracle.
struct FRRReport: Decodable {
    struct Registration: Decodable, Equatable {
        let asn: UInt32
        let prefixes: [String]
    }

    struct Registry: Decodable {
        let source: String
        let attribution: [String: [Registration]]
    }

    struct Result: Decodable {
        let round: String
        let family: Int
        let received: [String: String]
        let independent: [String: String]
        let paired: [String: String]
        let falseAccepts: [String]
        let filteredCounters: [Int]
        let restored: Int
        let sessionDrops: Int
    }

    let registry: Registry
    let results: [Result]
}

func fixture<T: Decodable>(_ name: String) throws -> T {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    return try decoder.decode(T.self, from: Data(contentsOf: url))
}

extension FRRReport.Result {
    func check(_ rows: [BindingCase]) throws {
        // CHANGE: A prefix is unique only within a round and family. Compare
        // entire received paths, including repeats and the empty sequence.
        try #require(rows.count == (round == "controls" ? 4 : 2))
        try #require(Set(rows.map(\.prefix)).count == rows.count)
        func paths(_ cases: [BindingCase]) -> [String: String] {
            Dictionary(uniqueKeysWithValues: cases.map { ($0.prefix, $0.path) })
        }
        #expect(received == paths(rows))
        #expect(independent == paths(rows.filter(\.independent)))
        #expect(paired == paths(rows.filter(\.paired)))
        #expect(falseAccepts == rows.filter { $0.independent && !$0.paired }.map(\.prefix).sorted())
        #expect(filteredCounters == [rows.count - independent.count, rows.count - paired.count])
        #expect(restored == rows.count)
        #expect(sessionDrops == 0)
    }
}
