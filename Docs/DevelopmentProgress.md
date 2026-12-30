# Axiom development continuation

## Current source checkpoint

- Single goal: **Axiom 0.1.0 Beta 1**, `v0.1.0-beta.1`; **unreleased**.
- Existing branch: `main`; numeric build: **41**, exclusively sourced from
  `Sources/AxiomVersion/Resources/Version.json`.
- Restored base: `a13a8a105b863f65ab48b220f55c552b7e15feb4` (Build 39).
- Latest implementation commit: `51a4b30bfd8ae28340aba49ecb0d801c6aaef297`
  (Build 41); [CI 52825307412](https://github.com/airanluo-dot/Axiom/actions/runs/52825307412).
  Its portable job `163521055677` passed; native job `163524624586` is queued.
  Prior Build 40 is `b19d07e694f0f09d7d312a28446509ea024a1623`.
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

Actual local tests: **624 XCTest + 49 Swift Testing cases passed** on Linux
Swift 6.2. Actual CLI/MCP transport passed. Independent ABI references: **629
integer, 15 MPFR, 2 SymEngine checks passed**. GMP upstream: **177 pass / 1 skip**;
MPFR: **198 pass**. SymEngine full upstream tests were not run. SwiftMath's **39
fixed files** passed hashes and mapped upstream byte comparisons.

These results do not cover every possible expression. An independent numerical
counterexample below was discovered after that suite. The detailed record is
`Verification-2026-12-31.md`; source-selection details are `NativeMathLibraries.md`
and `FormulaTechnology.md`.

## First next task: high-precision cancellation correctness

The actual CLI currently returns the wrong branch for
`if(1-cos(1e-100)=0,1,2)` at 20 digits (1 instead of 2), and reports division by
zero for `1/(1-cos(1e-100))`. The adaptive fixed-point layer can mistake a rounded
zero for an exact zero when two insufficient-precision passes agree. This is an
**open release blocker**. Preserve its reproduction and exact-zero controls;
implement appropriate precision escalation/uncertainty, rather than lowering
assertions or rewriting just this one expression. Two independent agents/root
have reproduced it. `ValidationCases/HighPrecisionCancellation.json` now records
40 independent analytic/900-digit reference cases. Actual Build 41 CLI and MCP
each passed 16 and failed 24; full before-fix results are retained in
`Evidence/HighPrecision-Build41-Counterexamples.json`. The interval-propagation
repair is in development and must pass these cases before this blocker closes. The mature MPFR primitive is actually invoked; the issue is
how the enclosing evaluator propagates precision and predicates.

## Native/remaining blockers

- Run and inspect the Build 41 ARM64/macOS 27 workflow. Syntax-only parsing is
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
