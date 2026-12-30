# Continuation verification — 2026-12-31 (Asia/Shanghai)

## Build 42 current validation

Source: the Build 42 checkpoint on the existing `main`, parent
`be2a8e079dba32c441f6a235ea78ac23cfa5be9f`. Resolve the exact implementation
commit using `git log -1 --format=%H -- Sources`. No release was published.

| Check | Actual result |
| --- | --- |
| Full shared Swift suite | 631 XCTest cases, 0 failures/errors; 49 Swift Testing cases passed |
| Actual CLI and MCP | Original transport, document, domain and capability checks passed |
| Independent precision transport | 40/40 CLI and 40/40 MCP cases passed, with full decimal/error-code equality |
| Native ABI checks | 629 integer, 15 elementary, 6 polynomial, 8 interval checks passed |
| Additional independent interval/polynomial review | 31 interval cases; 8 polynomials with 190 coefficients; 4 zero-exponent calls passed |
| Native macOS 27 / physical use | Pending; Linux results do not establish this |

The precision repair uses outward-rounded real intervals, resolves predicates
before branches and requires both bounds to round to the same requested decimal.
Exact rational and supported elementary/π origins preserve genuine boundaries.
Actual CLI/MCP results and the source/fixture fingerprints are retained in
`Evidence/HighPrecision-Build42-ReferenceResults.json`. Detailed independent native
results and reproduction are in `Evidence/NativeArithmeticIndependentReview.json`.
The fixed reference fixture is `ValidationCases/HighPrecisionCancellation.json`.

The first full run detected one misleading generic note mentioning binary64 even
when exact source definitions were used. The text was corrected; the original
source-provenance assertion remains and the subsequent complete suite passed.
The SymEngine 0.16.1 polynomial exponent-zero loop was independently reproduced
with a subprocess timeout, then repaired in the adapter after input validation.
Actual zero-polynomial and nonzero-polynomial cases now return the unit polynomial
promptly; the expression evaluator still rejects undefined `0^0`.

The original Build 41 failures and their actual responses remain below and in
`Evidence/HighPrecision-Build41-Counterexamples.json`, preserving the full audit
trail. All 358 requirements remain mandatory; this is selected mathematical and
integration verification, not complete product acceptance.

## Build 41 historical checkpoint

The preceding implementation checkpoint was Build 41 of unreleased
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
job `163521055677`. Native job `163524624586` has started; its completed result is still pending.

## Build 41 defect, fixed by the Build 42 interval checkpoint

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
runs cannot certify zero or a branch predicate. This was a release-blocking
correctness issue. The Build 42 interval implementation and preserved reference
fixtures above fix the recorded failures without loosening their expected values. The expanded independent fixture contains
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
