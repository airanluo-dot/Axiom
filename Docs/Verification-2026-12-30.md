# Recorded verification: 30 December 2026

This is development evidence, not complete first-Beta acceptance. Every result
below belongs to its stated commit. Later working-tree changes require their own
run; a successful earlier run is not evidence for untested additions.

## Build 11

- Commit: [`b9f4b6585eaaffbf130c5ef44cfa1edf6ccdff27`](https://github.com/airanluo-dot/Axiom/commit/b9f4b6585eaaffbf130c5ef44cfa1edf6ccdff27).
- [Workflow run 52771129046](https://github.com/airanluo-dot/Axiom/actions/runs/52771129046).
- Portable job 163335895296: **passed**, Swift 6.2.4, x86_64 Linux,
  official `swift:6.2-noble` container.
- 124 XCTest cases and 4 Swift Testing recognition-contract cases passed.
- Actual CLI/MCP subprocess checks passed: exact rational evaluation, a 50-place
  square-root fixture, structured domain failure, revision-controlled disk save,
  MCP initialization/tool discovery/calculation/error response and clean stdout.
- [Portable xUnit artifact](https://github.com/airanluo-dot/Axiom/actions/runs/52771129046/artifacts/18248433386)
  is subject to the workflow's 14-day retention.
- Native job 163335895821: **failed during build** while opening
  `axiom-p.build/Objects-normal/arm64/main.d`. It did not reach a completed native
  test suite, bundle build, installer or launch verification.

Build 12 renames the SwiftPM app product to `AxiomApp`, eliminating its
case-insensitive name collision with `axiom`. The actual Xcode app remains
`Axiom.app`. Its native result must be recorded after the run finishes.

## Meaning of partial coverage evidence

`Coverage.json` may mark `automatedVerification: partial_pass` where the above
run executed relevant regression cases. This means that specific cases passed,
not that every input, UI route, mathematical behavior or public reference feature
is covered. Implementation and acceptance remain separate. Native interactions,
general two-dimensional math recognition, accessibility, actual frame pacing,
Shortcuts discovery and physical Mac acceptance have not been established by
these portable tests. No Beta release or installer has been published.
