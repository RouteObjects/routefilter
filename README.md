# routefilter

`routefilter` generates BGP import policies that match **an exact prefix and
its origin ASN in the same term**. It reads [asroutes](https://github.com/RouteObjects/asroutes)
JSON on stdin and writes a route-map for FRRouting or Cisco IOS XE, or a
policy statement for Junos. It never connects to a router or applies policy.

Use the CLI for one permit per origin followed by a final deny. Use the
[Swift library](#swift-library) to evaluate announcements offline or to add
ordered reject exceptions.

## Install with Homebrew

The [RouteObjects tap](https://github.com/RouteObjects/homebrew-tap) provides
prebuilt binaries for macOS 15+ and Linux on ARM64 and x86_64. No Swift
toolchain is required.

```sh
brew install RouteObjects/tap/routefilter
routefilter --version
```

## Build from source

Use Swift 6.2 or later on macOS 15+ or Linux. The library also targets iOS 18+.

```sh
swift build -c release --product routefilter --force-resolved-versions
.build/release/routefilter --version
.build/release/routefilter --help
```

See the [0.1.0 release notes](Documentation/ReleaseNotes/0.1.0.md) for scope and validation.

## Command line

If you built from source, replace `routefilter` with `.build/release/routefilter`
in the examples below.

Try this synthetic AS-LAB snapshot without a registry or device:

```sh
printf '%s\n' '[{"asn":64496,"prefixes":["192.0.2.0/25","192.0.2.128/25"]},{"asn":64497,"prefixes":["192.0.2.0/25"]}]' |
  routefilter --vendor junos --name LAB4
```

| Exact announcement | Origin AS64496 | Origin AS64497 |
| --- | --- | --- |
| `192.0.2.0/25` | Permit | Permit |
| `192.0.2.128/25` | Permit | Deny |

Independent prefix and ASN lists would permit all four combinations.
The generated policy rejects the second /25 from AS64497 even though
both the prefix and ASN occur in the input. It also rejects the covering
`192.0.2.0/24` and unlisted more-specifics. Keep the origin association:
flattening or aggregating prefixes changes the policy.

### From an IRR AS-set

These pipelines require `irrresolve` and `asroutes` on your PATH. Replace
`AS-CUSTOMERS` with a set served by your chosen registry. Use `--json`
to preserve the origin of each prefix; the default flat output loses it.

```bash
set -o pipefail
irrresolve as-set AS-CUSTOMERS |
  asroutes -4 --stdin --json |
  routefilter --vendor frr --name CUSTOMERS4

irrresolve as-set AS-CUSTOMERS |
  asroutes -6 --stdin --json |
  routefilter --vendor junos --name CUSTOMERS6

irrresolve as-set AS-CUSTOMERS |
  asroutes -4 --stdin --json |
  routefilter --vendor ios-xe --name CUSTOMERS4 --as-path-start 101
```

Select the family upstream. Supply `--vendor frr`, `--vendor junos` or
`--vendor ios-xe` and a fresh `--name`. All three support IPv4 and IPv6.
Only IOS XE requires `--as-path-start`; reserve the [ACL numbers](#ios-xe-output) first.

### Input and failure behavior

Each row becomes one permit term, in input order, before a final
deny. Prefixes are sorted and deduplicated **within each ASN**. Covered
more-specifics remain distinct. Explicit exceptions are a library feature.

- Supply a nonempty UTF-8 JSON array (at most 16 MiB). Each object has exactly
  one numeric `asn` (unsigned decimal integer) and one nonempty `prefixes`
  array of canonical CIDR strings as printed by `asroutes`.
- Use one family and one row per ASN. Mixed families, noncanonical spelling,
  host bits, unsupported origins and unknown fields fail the whole snapshot.
  Even though a registry lookup can return an empty prefix list, the CLI
  will not silently omit that origin. Each list allows 85,325 distinct prefixes.
- Invalid input produces a nonzero status, a diagnostic on stderr and no
  configuration on stdout. Validate the entire pipeline's exit status before
  using its output. The CLI cannot detect an origin missing from a valid array.

## Swift library

The package exports one library, `RouteFilterKit`. For the example below,
declare all three products you import. In your Swift 6.2 package manifest:

```swift
// Package dependencies
.package(url: "https://github.com/RouteObjects/routefilter.git", .upToNextMinor(from: "0.1.0")),
.package(url: "https://github.com/RouteObjects/swift-cidr.git", .upToNextMinor(from: "0.11.0")),
.package(url: "https://github.com/RouteObjects/prefixlist.git", .upToNextMinor(from: "0.1.0")),

// Consumer target dependencies
.product(name: "RouteFilterKit", package: "routefilter"),
.product(name: "CIDR", package: "swift-cidr"),
.product(name: "PrefixListKit", package: "prefixlist"),
```

The library checks the final ASN of an ordered AS sequence together with
the exact announcement. The same path can have two different outcomes:

```swift
import CIDR
import PrefixListKit
import RouteFilterKit

func example() throws {
    guard let shared = IPv4Network("192.0.2.0/25"),
          let exclusive = IPv4Network("192.0.2.128/25") else { return }

    let as64496 = AutonomousSystemNumber(64496)
    let as64497 = AutonomousSystemNumber(64497)
    let first = try ExactPrefixList(name: PrefixListName("AS64496"), prefixes: [shared, exclusive])
    let second = try ExactPrefixList(name: PrefixListName("AS64497"), prefixes: [shared])
    let policy = try IPv4RouteFilter(terms: [
        RouteFilterTerm(origin: as64496, prefixes: first, action: .accept),
        RouteFilterTerm(origin: as64497, prefixes: second, action: .accept),
    ])

    let transit = AutonomousSystemNumber(64498)
    // The same origin and path, two different announcements.
    assert(policy.decision(for: shared, asSequence: [transit, as64497]) == .matched(termIndex: 1, action: .accept))
    assert(policy.decision(for: exclusive, asSequence: [transit, as64497]) == .defaultReject)

    let configuration = try JunosRouteFilterRenderer.render(policy, name: "CUSTOMERS4")
    print(configuration, terminator: "")
}
```

## Contract

- `IPv4RouteFilter` and `IPv6RouteFilter` specialize `RouteFilter<Family>`.
  Each term requires one ASN **and** one nonempty `ExactPrefixList<Family>`.
  Network bits **and length** must match. A /0 entry matches only the default
  announcement. No merging or automatic inclusion of more-specific routes.
- Supply an ordered AS sequence in displayed order, nearest AS first.
  `ASPathFilterKit` tests the final ASN, including prepends. Empty paths
  do not match. Input is already decoded; callers must not turn sets or
  confederations into ordinary sequences.
- Declaration order matters. The first matching term ends evaluation.
  `.matched(termIndex:action:)` identifies the zero-based position in this
  policy. No match gives `.defaultReject`. Both a matched reject and a
  default rejection have `.action == .reject`, but remain distinguishable.
- No terms throws `RouteFilterError.emptyFilter`. An empty list or unsupported
  origin fails construction in the corresponding predicate library. This is
  different from rejecting a route under a successfully constructed policy.
- The caller supplies the association and selects the policy for the peer,
  address family, routing context and snapshot. The library does not verify
  registration authority, freshness, reachability or the path's authenticity.

## Junos output

`JunosRouteFilterRenderer.render(_:name:)` returns LF-terminated `set`
commands. For example, the second AS-LAB term above permits the shared
/25 only when AS64497 is the final ASN:

```text
set policy-options prefix-list LAB4-P2 192.0.2.0/25
set policy-options as-path-group LAB4-AS64497 as-path AS64497 ".* 64497"
set policy-options policy-statement LAB4 term T2 from prefix-list LAB4-P2
set policy-options policy-statement LAB4 term T2 from as-path-group LAB4-AS64497
set policy-options policy-statement LAB4 term T2 then accept
```

The two [match conditions](https://www.juniper.net/documentation/us/en/software/junos/routing-policy/topics/concept/policy-configuring-match-conditions-in-routing-policy-terms.html)
belong to **one term**. Every term has its own exact prefix list. Terms for
the same origin share an AS-path group, not a prefix list or an action.
The renderer emits `T1`, `T2`, … in declaration order and finishes with
`term DEFAULT then reject`. An earlier matching reject stops evaluation,
even if a later term would accept the same announcement.

Use a new policy name starting with an ASCII letter and containing only ASCII
letters, digits or hyphens (50 bytes maximum). Reserve its generated
`-P<number>` lists and `-AS<asn>` groups too. The commands define policy;
they do not attach it, clear stale entries or reorder terms already present
on a device. Do not merge a new snapshot into an existing policy by name.

## IOS XE output

`try IOSXERouteFilterRenderer.render(policy, name: "CUSTOMERS4", asPathStart: 101)`
renders the same ordered policy as the library example. For example, the
second origin gets a separate prefix list and [AS-path ACL](https://www.cisco.com/c/en/us/td/docs/ios-xml/ios/iproute_bgp/command/irg-cr-book/bgp-m1.html).
These are the lines for that term, excerpted from the complete output:

```text
ip prefix-list CUSTOMERS4-P2 permit 192.0.2.0/25
ip as-path access-list 102 permit _64497$
route-map CUSTOMERS4 permit 2
 match ip address prefix-list CUSTOMERS4-P2
 match as-path 102
exit
```

Both predicates must match in the **same** entry. IPv6 uses `ipv6 prefix-list`
and `match ipv6 address prefix-list`, but still uses `ip as-path access-list`.
An explicit unconditional deny ends the route-map.

- Reserve a fresh route-map name and its `-P<number>` prefix lists. Use
  1–50 ASCII letters, digits, hyphens or underscores, starting with a letter.
- Supply the first AS-path ACL number as an unpadded decimal integer in
  1–500. Use a separate, consecutive, unused block **across policies and
  families**. The renderer cannot inspect existing device configuration.
  Reusing a number could add a permitted origin to an unrelated policy.
- Each distinct ASN takes one number in first-seen order. Two origins
  fit starting at 499 but fail at 500, with no configuration emitted.
  Repeated library terms for one ASN reuse that ACL, not their prefix lists.
  The renderer allows at most 65,534 terms plus the final deny.
- Use decimal (asplain) AS paths. The output defines objects only. It
  does not attach a policy, clear stale entries or configure a neighbor.

## FRRouting output

`FRRRouteFilterRenderer.render(_:name:)` returns a complete, LF-terminated
configuration fragment for one IPv4 or IPv6 policy. Each
[route-map](https://docs.frrouting.org/en/stable-8.4/routemap.html) entry
matches **both** a term-specific exact prefix list and a
[terminal-AS pattern](https://docs.frrouting.org/en/stable-8.4/bgp.html#as-path-access-lists).
The lists identify matches; the route-map decides permit or deny. Swapping a
reject exception and a permit can therefore change the result. An explicit
unconditional deny follows the last term.

- Use a **fresh name per policy and family** (for example, `CUSTOMERS4`
  and `CUSTOMERS6`). Start with an ASCII letter, then use ASCII letters,
  digits, hyphens or underscores, up to 50 bytes total.
- Sequence numbers start at 1 in declaration order. A maximum of 65,534
  terms leaves room for the final deny. An invalid name or too many terms
  throws before returning any configuration.
- Reserve the generated names too: `CUSTOMERS4-P1` for the first term's
  prefixes and `CUSTOMERS4-AS64496` for the shared origin test. Input list
  labels are not device names. Two lists with the same label cannot merge.
- Use decimal ASNs and ordinary AS sequences. The renderer does not configure
  peers, attach policies, remove stale entries or reconcile existing state.
  Appending definitions to an existing namespace may change the policy.

## Standards and limits

These are semantic references, not a claim to implement BGP or a YANG model.

| Reference | Application here |
| --- | --- |
| [RFC 9067 §5](https://www.rfc-editor.org/rfc/rfc9067.html#section-5) | Ordered statements, conjunction within a statement and terminating accept/reject. One policy with fixed default reject; no chains, subroutines, YANG encoding or attribute rewrites. |
| [RFC 4271 §§4.3, 5.1.2](https://www.rfc-editor.org/rfc/rfc4271.html#section-4.3) and [RFC 4760](https://www.rfc-editor.org/rfc/rfc4760.html) | Prefix and length in the appropriate address family, and an ordered AS path. The origin ASN is not the BGP ORIGIN attribute. |
| [RFC 6793](https://www.rfc-editor.org/rfc/rfc6793.html) and [RFC 9774](https://www.rfc-editor.org/rfc/rfc9774.html) | Four-octet ASN values. AS4_PATH reconstruction is upstream. AS_SET and AS_CONFED_SET path segments are out of scope. An IRR AS-set for membership is a different object. |
| [RFC 8212](https://www.rfc-editor.org/rfc/rfc8212.html) | Missing eBGP import/export policy is a speaker concern. This library evaluates an existing policy; it never attaches one. |
| [RFC 6811 §2](https://www.rfc-editor.org/rfc/rfc6811.html#section-2) | The rightmost ASN convention applies to the supported nonempty sequence. No local-AS substitution for empty paths, ROA validation or RPKI validation states. |

## Verification

```sh
swift test --force-resolved-versions
swift test --package-path IntegrationTests/ASLabRouteFilterParity --force-resolved-versions
python3 -B scripts/check-release.py .build/release/routefilter
```

The last command needs Python 3 and the [release build](#build-from-source).
It checks help, version, release notes, all six vendor/family outputs
against recorded definitions and failure without partial output.

The [integration consumer](IntegrationTests/ASLabRouteFilterParity/README.md)
uses the real IRRd client against a loopback fixture, not a public server.
It checks the 16 AS-LAB prefix/path cases against saved FRR, vJunos-router
26.2R1.7 and Catalyst 3850 IOS XE 16.12.14 results. On all three receivers,
swapping a reject and permit changed one decision per family. The shared /25 via AS64497 still
passed either way. This covers synthetic unicast iBGP, not forwarding,
scale or other software versions. Neither IRRdClient nor the loopback peer
is part of the library target. Ordinary tests never configure a device. CLI tests also
cover chunked stdin, malformed snapshots, exact output bytes and I/O failures.

## RouteObjects ecosystem

Other tools and libraries in **Swift for Network Infrastructure**:

- [swift-cidr](https://github.com/RouteObjects/swift-cidr) — Typed IP networks, prefix ranges and ASNs.
- [swift-irrd-client](https://github.com/RouteObjects/swift-irrd-client) — Swift library for IRRd queries.
- [irrresolve](https://github.com/RouteObjects/irrresolve) — Expand an AS-set into ASNs or a route-set into selectors.
- [asroutes](https://github.com/RouteObjects/asroutes) — Look up direct origin routes and retain their ASNs with `--json`.
- [prefixlist](https://github.com/RouteObjects/prefixlist) — Match exact announcements or permitted prefix lengths.
- [aspathfilter](https://github.com/RouteObjects/aspathfilter) — Match the terminal ASN of an ordered AS path.

## License

[Apache License 2.0](LICENSE). See [third-party notices](THIRD_PARTY_NOTICES.txt)
for dependency attribution and [SECURITY.md](SECURITY.md) for private reporting.
