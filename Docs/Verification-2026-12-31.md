# Continuation verification — 2026-12-31 (Asia/Shanghai)

## Scope and source

The current implementation checkpoint is Build 41 of unreleased
`0.1.0-beta.1`, on the existing `main` history. Its implementation commit is
`51a4b30bfd8ae28340aba49ecb0d801c6aaef297`, with parent
`b19d07e694f0f09d7d312a28446509ea024a1623` (Build 40). Resolve the exact
implementation commit with `git log -1 --format=%H -- Sources/CNativeMath`.
This record does not establish complete Beta acceptance.

## Actual local results

Environment: Linux x86_64, official Swift 6.2 release toolchain; C/C++ compiler
versions and source hashes are recorded in the native build receipt. A Linux
run does not type-check AppKit, SwiftUI, SceneKit, Vision or Apple Silicon paths.

| Check | Measured result |
| --- | --- |
| Integrated Swift tests | 624 XCTest cases passed; 49 Swift Testing cases passed |
| Actual CLI/MCP executables | Passed: versioned capabilities, actual library versions, exact rational and 50-place arithmetic, typed disk actions, dynamic slider save/reopen/MCP result equality, plots, domain analysis and cancellation |
| Independent C ABI arithmetic | 629 integer/edge/concurrent-read checks passed against Python integers and GCD |
| Independent MPFR checks | 15 checks passed against Decimal at 300 significant digits and domain-error expectations |
| Independent SymEngine checks | 2 checks passed: exact polynomial coefficients and bounded-work rejection |
| GMP upstream make check | 177 passed, 1 skipped, 0 failed |
| MPFR upstream make check | 198 passed, 0 failed |
| SymEngine upstream suite | Not run; real build and the downstream ABI/Swift checks above ran |
| SwiftMath 1.8.1 | 39 pinned files hashed; mapped upstream source/resource bytes matched |
| Repository metadata, schema mirrors, YAML and shell syntax | Passed |

Commands and output are retained under `artifacts/continuation/`,
`artifacts/native-math/`, and `.native-math/`; CI now uploads the test XML,
independent-reference JSON, dependency build receipt and upstream logs.
The latest native ABI reference library SHA256 recorded locally is
`ef29a5fdea104b9a1dcb80a09e8e9eb5fd8837a4b99f4d3ae477308c5e696f7b`.
Python is used only as a development-time reference, not by any application
calculation path.

The same 624 XCTest + 49 Swift Testing cases and executable checks also passed
in [Build 41 portable CI](https://github.com/airanluo-dot/Axiom/actions/runs/52825307412),
job `163521055677`. Native job `163524624586` is queued, not yet passed.

## Open correctness defect found after the suite

Independent review and a second actual CLI reproduction found a gap in the
existing adaptive fixed-point evaluator. At 20 requested decimal places:

```text
if(1-cos(1e-100)=0,1,2)       -> 1.00000000000000000000 (incorrect)
1/(1-cos(1e-100))             -> division_by_zero (incorrect)
(1-cos(1e-100))/1e-200         -> 0.50000000000000000000
```

For the exact positive input `1e-100`, `cos(x) < 1`; the conditional must choose
2. The first expression reported agreement at 191 working decimal places, but
the difference is of order `1e-200`. Agreement of two insufficient-precision
runs cannot certify zero or a branch predicate. This is a release-blocking
correctness issue, not a reason to loosen the tests. Fix cancellation-aware
precision requirements or bounded/uncertain predicate evaluation, then add the
reproductions and exact-zero controls before accepting this capability. The expanded independent fixture contains
40 cases; actual CLI and MCP each passed 16 and failed 24 on Build 41. Raw
results and precise version/source identity are in
`Evidence/HighPrecision-Build41-Counterexamples.json`; the fixed expected values
and analytic basis are in `ValidationCases/HighPrecisionCancellation.json`.

## Previously failing fixtures and the preserved contracts

Build 39's missing `MathValue.geometry` seed case was fixed in Build 40.
[Build 40 CI](https://github.com/airanluo-dot/Axiom/actions/runs/52822453260)
compiled and then exposed four geometry fixtures and one slider transport
fixture. The geometry fixtures omitted `isValueDefinition=true` for `r=2`;
ordinary coordinate equations intentionally remain plots. The corrected fixtures
retain exact values, cycle and collision assertions. The native Inspector now
also exposes the real coordinate-definition choice, with portable logic tests.
The slider fixture incorrectly expected an extra `result` wrapper inside MCP
`structuredContent`. Its replacement checks the documented object schema, exact
maximum/value/block identity, and equality of structured and text output. An
actual CLI-to-file-to-MCP test independently checks this same transport.

The initial new typesetting test exposed needless TeX base braces that became
piecewise AST nodes on reimport. Serialization now uses visible parentheses when
mathematically needed and retains strict AST/value equality tests.

## Native and physical acceptance still required

Run the new actual ARM64 workflow on the implementation commit. Verify Xcode's
local package linkage, SwiftMath resource loading and rendered PNG fixtures,
SceneKit pose/hit testing, dynamic-library relocation and launching away from the
build tree. Previous Vision accurate OCR failed with an E5 model compilation
error; no fabricated OCR result or weakened assertion has replaced it. See
`RecognitionVerification.md` for the exact evidence and alternative evaluation.

Physical macOS 27 trackpad/IME/VoiceOver, autosave/external editing, OCR accuracy,
Shortcuts discovery, offline use and performance are still unaccepted. All 358
coverage requirements remain in the same first-Beta scope. No release/tag or
accepted installation package was created by this checkpoint.
