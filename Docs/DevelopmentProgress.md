# Axiom development continuation

## Current source checkpoint

- Single goal: **Axiom 0.1.0 Beta 1**, `v0.1.0-beta.1`; **unreleased**.
- Existing branch: `main`; numeric build: **43**, exclusively sourced from
  `Sources/AxiomVersion/Resources/Version.json`.
- Restored base: `a13a8a105b863f65ab48b220f55c552b7e15feb4` (Build 39).
- Current implementation: **Build 43**,
  `f6758c8734336124905c85d224525f78c988925f` on `main`.
  [CI 52829338484](https://github.com/airanluo-dot/Axiom/actions/runs/52829338484):
  portable job `163534744243` passed, including all 631 XCTest, 49 Swift Testing,
  original executable checks and 40/40 independent precision cases on both CLI
  and MCP. Native job `163537119635` is queued; no native result is claimed.
  Resolve current source with `git log -1 --format=%H -- Sources`.
  Parent / preceding mathematical implementation: Build 42
  `fb7c5be73549d0eba8bec3501849e21e3fd0a34e`.
  [Build 42 CI 52828171458](https://github.com/airanluo-dot/Axiom/actions/runs/52828171458)
  passed 631 XCTest, 49 Swift Testing and the original executable interfaces,
  then failed to collect Git metadata in the new precision evidence script
  because the container UID differed from the checkout owner. Native was skipped.
  [Build 41 CI 52825307412](https://github.com/airanluo-dot/Axiom/actions/runs/52825307412)
  passed portable checks; its native dependency download timed out before Swift
  compilation. See the exact platform/log record in `Verification-2026-12-31.md`.
- The implementation checkpoint containing this file adds the native dependency
  integration and repairs below. Resolve current source with
  `git log -1 --format='%H %s'` and the latest implementation revision with
  `git log -1 --format='%H %s' -- Sources`.
- Complete scope: **358 preserved requirements** in `Coverage.json`. None has
  been promoted to complete physical/product acceptance by this checkpoint.

## Implemented and actually verified

The pre-existing parser, exact rationals, mathematical/domain semantics, plotting,
geometry, statistics, documents, native editor, sessions and UI/CLI/MCP/Intents
continue to be the project base. No duplicate project or reset to README occurred.

New implementation:

1. **GMP 6.3.0** replaces the original integer implementation behind its existing
   immutable Swift value/C ABI. Exact rational serialization and sign/remainder
   semantics stay intact.
2. **MPFR 4.2.2** supplies sqrt/exp/log/atan/sin/cos/pi inside the existing
   decimal interpreter. **SymEngine 0.16.1** supplies exact rational polynomial
   powers. Axiom retains lexical user functions, domains and extraneous-root
   checks. `axiom capabilities` reports running library versions.
3. Fixed native sources/licenses/build receipts; actual shared GMP/MPFR library
   packaging, relocation, corresponding sources and license copies. App/CLI/MCP
   have no Python or external process calculation dependency.
4. **SwiftMath 1.8.1** calls native Core Text for formula results and note
   attachments, with fixed Latin Modern Math resources. Structural editing and
   its existing IME/selection/undo remain. LaTeX negative-base/nested-power and
   indexed-root grouping is corrected with AST/value roundtrip tests.
5. Native 3D camera document/session consumers, real SceneKit pose/hit-testing
   paths and keyboard actions; coordinate-definition Inspector choice. Their
   portable semantics passed; Apple framework execution remains pending CI.
6. Geometry sampling compiler fix and typed-value regression; corrected geometry
   and MCP fixtures retain strong original assertions and add transport checks.

Build 42 adds propagated real intervals for high precision and an explicit
validated zero-exponent identity before SymEngine polynomial powers. See the
correctness checkpoint below.

Actual local tests: **631 XCTest + 49 Swift Testing cases passed** on Linux
Swift 6.2. Actual CLI/MCP transport passed. Independent ABI references: **629
integer, 15 MPFR, 6 SymEngine and 8 interval checks passed**. GMP upstream: **177 pass / 1 skip**;
MPFR: **198 pass**. SymEngine full upstream tests were not run. SwiftMath's **39
fixed files** passed hashes and mapped upstream byte comparisons.

These results do not cover every possible expression. The independent numerical
counterexamples below were discovered after the earlier Build 41 suite and are
now preserved as Build 42 regressions. The detailed record is
`Verification-2026-12-31.md`; source-selection details are `NativeMathLibraries.md`
and `FormulaTechnology.md`.

## Build 42 correctness checkpoint

Build 41 compared two fixed-point approximations, which could agree on a rounded
zero before resolving catastrophic cancellation. Its actual CLI and MCP each
failed 24 of 40 independent reference cases. Original failures remain in
`Evidence/HighPrecision-Build41-Counterexamples.json`.

The shared high-precision interpreter now propagates outward-rounded GMP rational
bounds and MPFR elementary bounds. It resolves comparisons, integral predicates
and domains before selecting branches; it increases working precision when a
bound remains ambiguous. It only returns a decimal when both bounds round to the
same requested value. Exact rational/elementary/π provenance retains genuine
zeros, known poles and identities; original definitions and lexical function
scope remain. Unresolved cases at the documented work limit return an explicit
non-convergence error.

The same **40 cases passed through both actual CLI and MCP**, including amplified
small values, cancellation, poles, rounding boundaries, lazy conditionals and
real-domain failures. `Evidence/HighPrecision-Build42-ReferenceResults.json`
records source fingerprint, fixture hash, actual version and every response.
`ValidationCases/HighPrecisionCancellation.json` retains full expected decimals
and analytic/reference provenance. CI runs this same transport check.

Independent native review additionally checked 31 interval values/statuses and
190 polynomial coefficients. Four zero-exponent subprocess checks prevent the
SymEngine 0.16.1 upstream `pow_upoly(..., 0)` nonterminating loop from recurring.
The adapter validates input before returning the constant polynomial one; user
expression `0^0` retains its separate domain error. Reproduction and full results
are in `Evidence/NativeArithmeticIndependentReview.json`.

These fixes close the recorded counterexamples, not the entire mathematical or
native acceptance scope. SCI-007 therefore remains partial and acceptance pending.

## Build 43 build-environment corrections

GMP/MPFR archives now have GNU official HTTPS mirrors with unchanged versions
and SHA256. Real mirror downloads matched the locks; a real HTTP failure fell
through to the next locked source, and an intentionally wrong checksum was
rejected before caching. Each attempt has finite connection/transfer/process
timeouts; the receipt records the actual selected/effective URL and failed
attempts. Existing cache provenance is explicitly unknown. See
`Evidence/NativeSourceMirrorReview.json`.

The precision evidence script now supplies only this selected repository as a
trusted path for its read-only Git metadata commands. It does not edit global
Git configuration or weaken trust for other directories. The source fingerprint,
fixture hash and exact result checks remain mandatory.

## Next numerical correctness work

Independent actual CLI review found two remaining scale defects in the existing
linear algebra implementation: symmetric eigenvalues for
`[[1e308,1e307],[1e307,-1e308]]` were returned as ±1e308 instead of approximately
±1.004987562112089e308, and the subnormal off-diagonal matrix
`[[0,1e-322],[1e-322,0]]` incorrectly returned zero eigenvalues. Well-conditioned
least squares `[[1e308]]` with RHS `[1e308]` also failed through an overflowing
intermediate even though its solution is one. These are open at this checkpoint.

The next source work is bounded to scaled symmetric eigendecomposition and
Householder QR/least squares, applicable Apple LAPACK calls, rank/residual
contracts and independent reference cases. Do not mark this work complete until
its actual tests and shared executable results have been obtained. Also add an
actual moved-bundle native helper check, preserving its distinction from physical
UI acceptance.

## Native/remaining blockers

- Run and inspect the Build 43 ARM64/macOS 27 workflow. Syntax-only parsing is
  not SDK type-checking, linking, resource loading or actual app testing.
- Validate local-package C/C++ link settings, actual shipped dylibs, ARM64-only
  architectures, SwiftMath bundles, moved-app execution and real signing state.
- Previous native OCR failed in Vision's accurate E5 compiler. The failed image
  fixtures remain enabled. See `RecognitionVerification.md`; no complete 2D
  formula/handwriting accuracy claim has been made. Native printed-text fallback
  candidates were evaluated separately and are not product dependencies. The
  direct native Tesseract probe preserved all 60 runs: 30 ordinary printed-text
  cases were exact; 30 mathematical-image cases retained substantial errors.
  The reproducible archive is `Evidence/OCR-PrintedFallback-2026-12-31.tar.gz`.
- All original coverage gaps remain. Continue source/test/evidence review per
  row; do not remove pending features or mark unsupported methods complete.
- Physical macOS 27: Chinese IME, keyboard/trackpad, VoiceOver, document conflicts,
  autosave, offline operation, recognition corpus, Shortcuts and measured
  performance. Neither CI process launch nor CPU timing substitutes for this.
- The complete `AcceptanceEvidence.json` is absent and `release_gate.py` blocks
  publication. No tag, Release or accepted installer has been published.

## Resume and validate

```bash
git fetch origin main
git status --short --branch
git log -5 --format='%h %ad %s' --date=iso-strict
# Preserve unrelated local work; update by fast-forward only.
python3 script/version.py
python3 script/build_native_math.py --check
python3 script/check_repository.py
python3 script/test_native_math.py
swift test --jobs 2 --parallel --xunit-output artifacts/tests.xml
python3 script/test_interfaces.py
python3 script/test_precision_reference.py
```

`build_native_math.py` accepts `--source-cache PATH` for already obtained locked
archives. It records compiler, SDK, architecture, source hashes and actual output
hashes, verifies the cache identity, and runs GMP/MPFR upstream checks with
`--check`. SwiftMath is fully vendored; `verify_swiftmath.py` verifies its files.
Apple Silicon macOS 27 / Xcode 27 uses `./script/build_and_run.sh` and
`./script/make_distribution.sh`. Publishing additionally requires the complete
`python3 script/release_gate.py` evidence gate.

CI uploads portable/native XML, reference JSON, native build receipts/upstream
logs and actual rendered fixtures. Native build artifacts are unreleased evidence,
not approval to publish. Inspect `.github/workflows/verify.yml` for current paths.

## Cross-thread persistence

After each verified module, record its real result and any discovered failures,
update affected coverage rows, commit to this repository and inspect CI. Record
implementation commit/run IDs here when available. Keep one coordinated Swift
build when agents share limited memory/temp disk. Module checkpoints do not split
this single full-scope first Beta into phased releases.
