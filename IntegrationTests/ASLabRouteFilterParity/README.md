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

To refresh evidence, rerun `Runbooks/irrresolve/lab/bgp/run.py --binding` in
the dedicated lab and review the seed, cases and observation together. Do not
regenerate expected decisions from the implementation. The fixture uses
documentation identifiers ([RFC 5398](https://www.rfc-editor.org/rfc/rfc5398.html),
[RFC 5737](https://www.rfc-editor.org/rfc/rfc5737.html) and
[RFC 3849](https://www.rfc-editor.org/rfc/rfc3849.html)).
