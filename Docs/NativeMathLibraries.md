# Native mathematical libraries and verified integration

Target: **Axiom 0.1.0 Beta 1**, continuing the existing `main` implementation.
This document records the actual native integration and its limits; it does not
mark the complete product or a physical Mac acceptance as finished.

## Selected libraries and actual calls

| Library | Locked version / license | Actual Axiom use | What remains outside it |
|---|---|---|---|
| GMP | 6.3.0; selected LGPL-3.0-or-later alternative | `BigInteger` immutable C handles call `mpz_add/sub/mul/tdiv_qr/gcd/pow_ui/sqrtrem`; exact rational normalization and arithmetic use these native integers | Axiom's public rational representation, decimal serialization, user-language semantics and resource diagnostics stay compatible |
| MPFR | 4.2.2; LGPL-3.0-or-later | Existing high-precision expression evaluation calls `mpfr_sqrt/exp/log/atan/sin/cos/const_pi` with explicit precision; hand-written elementary-function series were removed | Domain checking, lexical user-function scope, original definition sources, decimal tie-away rounding, adaptive precision and result metadata stay in Axiom |
| SymEngine | 0.16.1; MIT plus upstream BSD notices | `Polynomial.power` passes typed scalar rational coefficients to `URatPoly::from_vec` and `pow_upoly`, then returns exact normalized coefficients | Axiom's original expression parser, function binding, equation classifications, denominator restrictions and extraneous-root checks remain authoritative |
| Apple Accelerate / LAPACK | macOS system framework selected by the actual SDK | Existing `DGEEV` general eigenpairs and `DGESVD` SVD/pseudoinverse integration is retained | Portable Linux paths deliberately have narrower capabilities; a Linux test is not a LAPACK-on-macOS verification |

The source URLs, exact SHA256 values and selected licenses are in
[`ThirdParty/native-math.lock.json`](../ThirdParty/native-math.lock.json).
`NativeMathBackendInfo.current` reports the versions reached by the running
engine. The independent C ABI test calls the libraries and verifies results;
merely having headers or a downloaded archive does not satisfy that test.

### Why these boundaries

SymEngine's canonical symbolic expressions do not encode every Axiom domain and
typed-value rule. Passing arbitrary user text to a second parser would risk
losing function shadowing, matrix/noncommutative meanings, and holes such as
`x/x` at zero. The implemented bridge therefore starts with an already validated
univariate scalar rational polynomial. The original source stays available to
the solver for exclusions. The replacement is inside the shared engine, so UI,
CLI, MCP and App Intents use exactly the same arithmetic path.

MPFR correctly rounds its individual binary operations at a chosen precision.
That fact alone does not certify the accumulated error of an entire expression.
Axiom retains its independent recomputation at increasing working precision and
states that the result is a numerical stability check, **not an interval proof**.
Binary64-origin constants retain their precision-warning notes. MPFR calls use
per-value precision and a thread-safe build; no global precision, exponent range
or allocation callbacks are changed.

GMP values are immutable after creation. Swift ARC owns each C handle, and every
operation returns a fresh handle. Cancellation is cooperative at the entry/exit
of bounded native operations; a running GMP/MPFR call is not claimed to be
interruptible. SymEngine expansion checks input work and endpoint-power lower
bounds before allocating the power result. Division truncates toward zero, with remainder
sign matching the dividend. Decimal-to-Double conversion retains the Swift
standard library's rounding rather than substituting GMP's truncating conversion.
`Int64.min`, leading signs, negative zero, invalid input, concurrent reads and
large exact values are explicitly checked.

## Evaluated additional libraries

FLINT's current documented 3.6 release and its integrated Arb components provide
exact polynomial/matrix algorithms and real/complex ball arithmetic. Arb was
merged into FLINT 3 rather than remaining an independently maintained current
dependency. FLINT is LGPL-3.0-or-later. These are candidates for a subsequent
internal implementation step within the same first-Beta scope: certified
enclosures and broader exact polynomial algorithms require a result model that
retains their error bounds and independent validation. FLINT/Arb are **not
currently linked**, and no existing coverage row should claim otherwise.

SymEngine is not assumed to be a drop-in implementation of all requested
integration, inequality solving, differential equations, assumptions and
geometry. Its actual upstream C++ solver source and APIs were reviewed; the
specific rational-polynomial bridge is considerably narrower than the library's
whole public API. Existing validated algorithms outside that bridge are retained.

The numerical matrix implementation already uses Apple's mature LAPACK backend
on macOS. Adding another BLAS distribution without a measured deficiency would
increase bundle and build complexity without proving an improvement. Remaining
binary64 statistical distributions, regression and ODE algorithms still need
their existing reference, boundary and convergence checks; selecting GMP/MPFR
does not automatically migrate or certify them.

Formula layout is handled separately in [FormulaTechnology.md](FormulaTechnology.md).
These math dependencies do not introduce a UI framework, a Python runtime or an
external process into the installed engine.

## Reproducible build

Requirements on Linux: C/C++ compiler, `make`, `m4`, `cmake`, `curl`, `tar`,
Python 3 for build orchestration and Swift 6.2 or newer. Requirements on macOS:
Apple Silicon, Xcode 27/macOS 27 SDK, `cmake` and the corresponding command-line
build tools. Python is used only by repository build/test scripts.

```bash
python3 script/build_native_math.py --check
python3 script/test_native_math.py
swift test --jobs 2
python3 script/test_interfaces.py
```

The script downloads only the locked archives, verifies SHA256 before extraction,
and builds beneath `.native-math/`. `--source-cache /path/to/archives` permits a
build using the included source archives without downloading them. GMP and MPFR
are shared libraries. SymEngine is a position-independent static library linked
to those exact GMP/MPFR builds, with its thread-safe reference counting enabled.
No system-installed version is intentionally substituted.

The build receipt records source hashes, actual artifact hashes and paths,
architecture, deployment target, compiler paths/versions, macOS SDK version and
the build-script hash. Cache reuse checks those fields and artifact contents.
Upstream testing is recorded separately per library: SymEngine's whole upstream
suite is not run by the current build recipe, and is explicitly marked not run.

On macOS, `script/bundle_native_math.py path/to/Axiom.app` runs after App/CLI/MCP
assembly and before outer code signing. It copies the actual dynamic libraries,
rewrites their load paths to `@rpath`, removes the checkout-specific search path,
ships the matching source archives and full licenses, and records the resulting
linked dependencies. It signs the embedded libraries using the configured
identity or an accurately recorded ad-hoc identity. See
[NativeMathDistribution.md](../ThirdParty/NativeMathDistribution.md) for local
library replacement and corresponding-source instructions.

## Actual verification in this continuation

The first dependency/bridge run used Linux x86_64, GCC 12.2 and Swift 6.2. Its
evidence is under `artifacts/native-math/`, with build logs under
`.native-math/logs/`. These files are generated evidence and are not source.

| Check | Observed result |
|---|---|
| GMP 6.3.0 upstream `make check` | 177 passed, 1 skipped, 0 failed, 0 errors |
| MPFR 4.2.2 upstream `make check` | 198 passed, 0 skipped, 0 failed, 0 errors |
| SymEngine native build | Completed with GMP/MPFR from `.native-math`; upstream suite not run |
| Real C ABI integer checks | 629 passed, using independent Python integer/GCD arithmetic and concurrent immutable-handle reads |
| Real C ABI elementary checks | 15 passed, including independent 300-digit Python Decimal references and rejection of invalid domains/unsupported operations |
| Real C ABI polynomial checks | 2 passed: exact cubic coefficients `(1/2+x/3)^3 = 1/8+x/4+x²/6+x³/27`, and oversized endpoint-power rejection before expansion |
| Swift integration and existing domain/precision suites | The integrating thread compiled the complete package and ran the suites; high-precision/domain regressions passed. A newly added factor fixture exceeded the pre-existing polynomial-only contract and was corrected to a genuine zero-power domain hole; its final result is recorded in the continuation evidence. |
| Apple Silicon build, relocation/signing and physical UI performance | Must be recorded by native CI and actual Mac acceptance; no Linux equivalence claimed |

An early local Swift attempt exhausted the temporary filesystem; it was stopped,
and the integrating thread runs the shared build on the workspace filesystem.
That environmental failure is not recorded as a passing Swift test. No Mac
latency or speedup is claimed from the portable bridge tests.

## Primary sources reviewed

- [GMP 6.3.0 project, download and license](https://gmplib.org/)
- [GMP 6.3.0 manual](https://gmplib.org/manual/)
- [MPFR 4.2.2 release](https://www.mpfr.org/mpfr-4.2.2/)
- [MPFR 4.2.2 manual and rounding contract](https://www.mpfr.org/mpfr-4.2.2/mpfr.html)
- [SymEngine project and build options](https://github.com/symengine/symengine)
- [SymEngine 0.16.1 exact source archive](https://codeload.github.com/symengine/symengine/tar.gz/refs/tags/v0.16.1)
- [SymEngine C++ solver API](https://symengine.org/symengine/solve_8h_source.html)
- [FLINT introduction, Arb merge and licensing](https://flintlib.org/doc/guide/getting-started/introduction.html)
- [FLINT release history](https://flintlib.org/doc/history/flint3/index.html)

The dependency lock pins the source actually built; these links are supporting
documentation, not a request to fetch or upgrade a floating latest version.
