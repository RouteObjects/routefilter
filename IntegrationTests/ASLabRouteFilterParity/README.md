# AS-LAB prefix/origin parity

Run `swift test --force-resolved-versions` in this directory. The package is a
standalone Swift consumer of the parent library, not a target in its build.
It needs loopback TCP, no live registry or router. The loopback peer and seed
adapter are adapted from the AS-LAB consumer in `prefixlist` 0.1.0.

[asLabPrefixOriginBindingParity](Tests/ASLabRouteFilterParityTests/ASLabPrefixOriginBindingParity.swift)
uses three separate inputs, copied without modification into
[Fixtures](Tests/ASLabRouteFilterParityTests/Fixtures):

- `LABA.rpsl` from `swift-irrd-client` 0.3.0, `Tests/Fixtures/AS-LAB`, supplies
  the synthetic IRRd responses. The adapter only reads this fixture's grammar.
  The real membership and origin clients explicitly select LABA on loopback.
- `as-lab-binding.json` from the RouteObjects IRR lab supplies the 16
  hand-written announcement/path cases and their expected decisions.
- `binding-2026-12-13.json` from the same lab is the recorded FRR 8.4.4 run.
  Its `fixture_sha256` and `registry.input_sha256["AS-LAB.rpsl"]` identify
  the case and seed bytes. The test never derives its policy from router output.

For each family, preserve exactly one result row per requested member in
request order. Construct one exact list and accept term per origin. A missing
or duplicate row is an input error. The example also fails on an empty list:
a valid registry result can be insufficient for this particular policy.
The separate control deliberately discards attribution and ANDs the two unions.

Check each prefix and complete path **within its family and round**. Reusing
a prefix with another origin is deliberate. Check matched term positions,
the independent and paired RIBs, all registered prefixes, counters, restoration
and session drops. The independent policy accepts eight cases; the paired one
accepts three IPv4 and two IPv6 cases. The other eleven default to rejection.

## Rendering and first-match order

[asLabFRRRendering](Tests/ASLabRouteFilterParityTests/ASLabFRRRendering.swift)
and the [Junos and IOS XE tests](Tests/ASLabRouteFilterParityTests/ASLabNativeRendering.swift)
exercise the same three policies per family. Start with the paired terms. Insert a reject
for AS64496's `192.0.2.0/25` or `2001:db8::/48` before its permit, then swap
just those two terms. The shared IPv4 prefix via `64497 64497` must still pass.

| Family | Baseline | Independent | Paired | Reject first | Permit first | Restored |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| IPv4 | 8 | 4 | 3 | 2 | 3 | 8 |
| IPv6 | 8 | 4 | 2 | 1 | 2 | 8 |

All three use the same frozen AS-LAB registration rows, checked separately
against the loopback IRRd client. A prefix alone does not identify an
observation: compare its family, round and complete AS sequence.

### FRRouting

The offline test compares
the new definitions with the exact commands in the
[FRR 8.4.4 recording](Tests/ASLabRouteFilterParityTests/Fixtures/swift-binding-2026-12-14.json).
It checks the selected paths and counters against the hand-written cases
and the two explicit exceptions, not against decisions inferred from the text.
This is a replay, not a live router test.

To export FRR definitions instead of replaying the recording, supply
`ipv4.json` and `ipv6.json` as `asroutes --json` snapshots matching the
AS-LAB registrations in order. This offline example uses `jq` to extract
only the input rows from the fixture. Run it from this package directory:

```sh
lab_dir=$(mktemp -d)
fixture=Tests/ASLabRouteFilterParityTests/Fixtures/binding-2026-12-13.json
jq '.registry.attribution.ipv4' "$fixture" > "$lab_dir/ipv4.json"
jq '.registry.attribution.ipv6' "$fixture" > "$lab_dir/ipv6.json"
ROUTEFILTER_ASLAB_DIRECTORY="$lab_dir" swift test --force-resolved-versions --filter asLabFRRRendering
```

The test writes new `ipv4.conf` and `ipv6.conf` files there without overwriting existing files.
It never uses the recorded configuration as input or contacts a device.

### Junos

With no export directory set, compare the generated definitions to the
[vJunos-router 26.2R1.7 recording](Tests/ASLabRouteFilterParityTests/Fixtures/junos-binding-2026-12-23.json).
It contains only the rendered policies and the synthetic announcement
observations. The live test classified each path as active or hidden under
each of the six phases. A hidden route also had to be rejected by import
policy. The final control reselected the baseline, not a new BGP session.
This is an offline replay, not a new deployment.

The Junos test exports the three policies as standalone `set` commands.
For a new lab run, give it an empty directory. No command connects to a
router or attaches a policy:

```sh
lab_dir=$(mktemp -d)
ROUTEFILTER_JUNOS_DIRECTORY="$lab_dir" swift test --force-resolved-versions --filter asLabJunosRendering
```

The two files, `ipv4.conf` and `ipv6.conf`, contain only the newly rendered
definitions. The first policy in each matches the output of the CLI for
the same attributed rows and name (`PAIRED4` or `PAIRED6`). The two
ordered exception policies require the Swift library.

### Cisco IOS XE

The [Catalyst 3850 recording](Tests/ASLabRouteFilterParityTests/Fixtures/ios-xe-binding-2026-12-23.json)
contains only the generated definitions and synthetic observations. In
IOS XE 16.12.14 the test checked each path in the neighbor's pre-policy
`received-routes` and post-policy `routes` views. Absence only counted as
rejection if the exact prefix and path were received. All 43 rejections
met that condition. The same two sessions carried the six phases; the
sender withdrew all announcements between rounds.

To regenerate just the policy definitions in an empty directory:

```sh
lab_dir=$(mktemp -d)
ROUTEFILTER_IOS_XE_DIRECTORY="$lab_dir" swift test --force-resolved-versions --filter asLabIOSXERendering
```

The paired, reject-first and permit-first policies start at ACLs 101,
111 and 121 for IPv4; 201, 211 and 221 for IPv6. Each uses two consecutive
numbers. These are test allocations, not defaults. The paired definitions
match the CLI with `--vendor ios-xe --name PAIRED4 --as-path-start 101`
or `--vendor ios-xe --name PAIRED6 --as-path-start 201`. Exporting never
contacts a switch; ordinary tests replay the observations offline.

### Fixture provenance

To refresh evidence, collect new observations in an isolated lab and review
the seed, cases and observations together. Keep the hand-written expected
decisions independent of the implementation. The fixture uses
documentation identifiers ([RFC 5398](https://www.rfc-editor.org/rfc/rfc5398.html),
[RFC 5737](https://www.rfc-editor.org/rfc/rfc5737.html) and
[RFC 3849](https://www.rfc-editor.org/rfc/rfc3849.html)).
