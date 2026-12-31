# Native partial-fraction transport diagnostics

This isolated checkpoint preserves a real Mac failure before changing the product.

The original Build 70 source `cde98ecb453e29a3ab4c62e6c4ac1a24d56a7ce8`
reported an incomplete CLI response batch in its 20-case partial-fractions reference
during [run 52980778444](https://github.com/airanluo-dot/Axiom/actions/runs/52980778444).
The complete official early archive and all 73 suite-log hashes were verified by
the read-only reader `52987295709`; the source-bound original record is at
`d7c932c65e102fd31fe6627e9374e0e3180c5b26`, described in
`Docs/NativeInterfacesBuild70Readback.md`.

The old factor-named error was reused for integration, differentiation of the
returned primitive, and evaluation. It does not identify the failing phase.
Its shared invoker discarded the local process record before the caller could
persist it. No exit code, timeout or mathematical root cause is inferred from
the zero passing counters.

## Diagnostic-only change

The shared `invoke` accepts an optional original-record callback. It calls that
callback immediately after the subprocess returns, before parsing or reply-count
validation. Existing callers retain the same default behavior.

The partial-fraction checker writes each real command's exact captured stdin,
stdout, stderr, exit status or timeout together with request identities and
source/helper hashes before checking its replies. The three phases remain
integration, differentiating the actual returned primitive, and evaluating the
actual returned expressions. It also checkpoints its top-level receipt.
CLI and MCP verification have independent exception boundaries. An incomplete
protocol reports a null passing count and an explicit incomplete status; the
overall result remains failed. No missing mathematical observation is fabricated.

The original 20-case fixture, all mathematical assertions and tolerances,
`Sources/`, and the shared 180-second per-process budget remain unchanged in
this first diagnostic checkpoint. The five synthetic callback controls only
test preservation and failure propagation; they execute no Axiom helper and
are not mathematical verification.

## Focused native execution

The independent workflow requires the authorized `xcode-27` runner and records
actual ARM64, macOS, Xcode, SDK, Swift, checkout and source fingerprint. It runs
the existing locked dependency check and SwiftMath source verification, builds
both real debug helpers and executes the original reference. There is no model
preparation, UI run, full product rerun or release action.

```sh
python3 script/build_native_math.py --check
python3 script/verify_swiftmath.py
swift build --product axiom
swift build --product axiom-mcp
python3 script/test_rational_partial_fractions_reference.py --binary-dir .build/debug --output artifacts/native-partial-fractions/ReferenceResults.json
```

Every original exception still fails the required reference step. Its always-run
observer retains the raw receipts, stage transcripts, dependency/build logs and
source metadata in `artifacts/native-partial-fractions/`, with a bounded ZIP
and complete recoverable log frames. Collector success never changes the test
outcome. This checkpoint has not yet executed in the native runner; the first
actual result will be attached to its exact source.

All 358 final requirements and release conditions remain pending.
