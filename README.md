# RouteFilterKit

An offline Swift library for one routing-policy question: does this exact
unicast announcement match a term for the ASN at the end of its path?

For AS-LAB, AS64496 registers both IPv4 /25s and AS64497 registers only the
first. Independent tests for “is this a known prefix?” and “is this a member
ASN?” permit either member to announce either prefix. One term per origin
keeps that association intact.

## Example

Use Swift 6.2 or newer. The package exports one library, `RouteFilterKit`.
A consumer importing these modules should also declare the `CIDR` and
`PrefixListKit` products directly. Resolving the dependencies requires
read access to the RouteObjects packages.

```swift
import CIDR
import PrefixListKit
import RouteFilterKit

func example() throws {
    guard let shared = IPv4Network("192.0.2.0/25"),
          let exclusive = IPv4Network("192.0.2.128/25") else { return }

    let a = AutonomousSystemNumber(64496)
    let b = AutonomousSystemNumber(64497)
    let first = try ExactPrefixList(name: PrefixListName("AS64496"), prefixes: [shared, exclusive])
    let second = try ExactPrefixList(name: PrefixListName("AS64497"), prefixes: [shared])
    let policy = try IPv4RouteFilter(terms: [
        RouteFilterTerm(origin: a, prefixes: first, action: .accept),
        RouteFilterTerm(origin: b, prefixes: second, action: .accept),
    ])

    let transit = AutonomousSystemNumber(64498)
    // The same origin and path, two different announcements.
    assert(policy.decision(for: shared, asSequence: [transit, b]) == .matched(termIndex: 1, action: .accept))
    assert(policy.decision(for: exclusive, asSequence: [transit, b]) == .defaultReject)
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
```

The [integration consumer](IntegrationTests/ASLabRouteFilterParity/README.md)
uses the real IRRd client against a loopback fixture, not a public server.
It checks all 16 cases against the saved FRR run. Neither IRRdClient nor
the loopback peer is part of the library target. No CLI, vendor renderers
or device configuration are included in this package.

## License

[Apache 2.0](LICENSE).
