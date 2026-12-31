# Native mathematical libraries and verified integration

Target: **Axiom 0.1.0 Beta 1**, continuing the existing `main` implementation.
This document records the actual native integration and its limits; it does not
mark the complete product or a physical Mac acceptance as finished.

## Selected libraries and actual calls

| Library | Locked version / license | Actual Axiom use | What remains outside it |
|---|---|---|---|
| GMP | 6.3.0; selected LGPL-3.0-or-later alternative | `BigInteger` immutable C handles call `mpz_add/sub/mul/tdiv_qr/gcd/pow_ui/sqrtrem`; exact rational normalization and arithmetic use these native integers | Axiom's public rational representation, decimal serialization, user-language semantics and resource diagnostics stay compatible |
| MPFR | 4.2.2; LGPL-3.0-or-later | High-precision expression evaluation calls `mpfr_sqrt/exp/log/atan/asin/acos/sin/cos/sinh/cosh/tanh/asinh/acosh/atanh/const_pi`; subnormal normal tails also use directed `mpfr_erfc` with explicit per-value precision and directed rounding; hand-written elementary-function series were removed | Outward interval arithmetic, exact provenance, domain checking, lexical user-function scope, original definition sources, decimal tie-away rounding and adaptive precision stay in Axiom |
| SymEngine | 0.16.1; MIT plus upstream BSD notices | `Polynomial.power` passes typed scalar rational coefficients to `URatPoly::from_vec` and `pow_upoly`, then returns exact normalized coefficients | Axiom's original expression parser, function binding, equation classifications, denominator restrictions and extraneous-root checks remain authoritative |
| FLINT | 3.6.0; LGPL-3.0-or-later | The factor bridge supplies rational polynomial coefficients to `fmpq_poly`, calls `fmpz_poly_factor` on the canonical numerator, and returns exact content, primitive factors and multiplicities after exact multiplication back; the conic bridge calls exact squarefree/Sturm predicates, and the normal quantile bridge uses integrated Arb `arb_hypgeom_erfcinv` with outward final projection; bounded Gaussian determinant/solve and rational-matrix inverse/product calls are verified against exact identities and final projected residuals | Original variable selection, bindings, expression parsing and domain guards remain in Axiom; this QQ[x] backend does not supply all symbolic algebra |
| Apple Accelerate / LAPACK | macOS system framework selected by the actual SDK | Existing `DGEEV` general eigenpairs and `DGESVD` SVD/pseudoinverse integration is retained; default symmetric eigenpairs call `DSYEV`, and full-rank QR calls `DGEQRF`/`DORMQR`/`DTRTRS` | Portable Linux paths deliberately have narrower capabilities; a Linux test is not a LAPACK-on-macOS verification |

The source URLs, exact SHA256 values and selected licenses are in
[`ThirdParty/native-math.lock.json`](../ThirdParty/native-math.lock.json).
`NativeMathBackendInfo.current` reports the versions reached by the running
engine. The independent C ABI test calls the libraries and verifies results;
merely having headers or a downloaded archive does not satisfy that test.

The Build58 FLINT integration continues the isolated, source-verified candidate
documented in [PolynomialFactorBackend.md](PolynomialFactorBackend.md). Its
product Swift, executable and relocated ARM64 checks must be recorded separately
from the candidate C ABI results. The source lock and ordinary build now include
FLINT; the existing SymEngine power path is retained. Its shared library and
exact corresponding archive/licenses are collected by the same lock-driven
bundle script. `test_native_bundle.py` requires the FLINT version actually called,
its relocated load path and the known nontrivial factor structure through both
helpers; simply finding the dylib is insufficient.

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
The high-precision scalar evaluator now propagates outward enclosures through
the expression, retaining exact rational values and selected proven identities.
A result is returned only when exact arithmetic determines its decimal value or
both enclosure endpoints round to the same requested decimal string. Overlap
with a comparison, rounding or domain boundary requests more working precision;
an unresolved result at the budget is `non_convergence`, never a guessed equality.
Binary64-origin constants retain their dedicated precision-warning notes. This
certifies rounding for the represented input, not extra measurement precision.
MPFR calls use per-value precision and a thread-safe build; no global precision,
exponent range or allocation callbacks are changed.

GMP values are immutable after creation. Swift ARC owns each C handle, and every
operation returns a fresh handle. Cancellation is cooperative at the entry/exit
of bounded native operations; a running GMP/MPFR call is not claimed to be
interruptible. SymEngine expansion checks input work and endpoint-power lower
bounds before allocating the power result. The bridge handles exponent zero
directly as the polynomial-ring constant one: SymEngine 0.16.1's internal
`Wrapper::pow` requires a positive exponent and otherwise fails to terminate.
This internal convention does not remove the user-expression `0^0` domain error.
GMP integer division truncates toward zero, with remainder sign matching the
dividend; interval division explicitly adjusts to floor and ceiling as needed.
Decimal-to-Double conversion retains the Swift
standard library's rounding rather than substituting GMP's truncating conversion.
`Int64.min`, leading signs, negative zero, invalid input, concurrent reads and
large exact values are explicitly checked.

### Precision repair and limits

Independent actual-CLI review of the first MPFR integration exposed an inherited
failure in the previous stability-based evaluator. For example,
`if(1-cos(1e-100)=0,1,2)` returned the wrong branch, and a reciprocal could report
division by zero because two insufficient-precision evaluations agreed after
cancellation. The following repair changes the error model across expressions;
it is not a rewrite of just those example formulas.

- Decimal endpoints are scaled GMP integers. Addition and subtraction propagate
  bounds; multiplication and division include all four endpoint combinations,
  using outward floor/ceiling. A divisor enclosure containing zero is unresolved
  unless exact provenance decides the case.
- Native elementary input conversion, function evaluation and conversion back
  to decimal endpoints all use explicit `MPFR_RNDD` / `MPFR_RNDU`. Monotone
  functions use the appropriate endpoints. `cosh` includes its interior minimum
  at zero. `sin` and `cos` use their global Lipschitz bound of one around a
  directed center evaluation, so the enclosure includes internal extrema and
  multiple periods rather than relying only on endpoint values.
- Exact rational values, rational multiples of pi, identical deterministic
  elementary functions at exact inputs and supported square-root identities
  retain mathematical provenance. Source domains are evaluated before common
  expressions cancel. Known true poles remain errors; an interval that merely
  includes a pole requests more precision. Lazy branches and user-function
  lexical scope are preserved.
- Integral exponents, factorial, Boolean comparisons and floor/ceil/trunc/round
  require a proven decision. Inverse trigonometric and hyperbolic functions call
  MPFR directly, retaining bounds at singular or nearly flat derivatives.
- Requested output remains 1–256 fractional places. Working precision grows
  adaptively up to 12000 places, with existing work, nesting and magnitude
  budgets. Dependency overestimation can leave a mathematically exact identity
  unresolved when it is not among the implemented proven identities. The
  evaluator reports that limitation rather than calling overlapping estimates
  equal. It is not a complete symbolic decision procedure or a complex-ball
  implementation.

The permanent reference fixture is
[`ValidationCases/HighPrecisionCancellation.json`](ValidationCases/HighPrecisionCancellation.json).
Its 40 cases cover branches, domains, integer decisions, powers, amplified
cancellation, true/near poles and exact/lazy controls. Analytic inequalities and
stable identities determine the branch/domain expectations; numeric constants
were independently computed with mpmath 1.3.0 at 900 significant digits. Python
and mpmath are verification tools only and are absent from the engine runtime.

## Verified extensions through Build 47

The library version locks above are unchanged. Build 47 additionally calls
MPFR's `asinh`, `acosh` and `atanh` with directed bounds, preserving the existing
real domains, user-function scope and output rounding. The fixed actual
CLI/MCP precision corpus now has **57 cases**, including 17 inverse-hyperbolic
cases; the earlier 40-case record above remains its original historical corpus.

For closed-form moments of 11 distribution families, exact binary64 inputs are
held in GMP-backed rationals. The native `axiom_rational_binary64` adapter uses
`mpfr_set_q`, optional directed `mpfr_sqrt`, and `mpfr_get_d(..., MPFR_RNDN)`;
a value is returned only when the outward endpoints agree on the nearest-even
binary64. Mean, variance and standard deviation retain independent range
checks, and deviation is taken before variance narrowing. The shared ABI
receipt passed **34 conversion/sqrt** and **21 interval** checks. Thirty
independent moment cases passed through both actual CLI and MCP. This scope
does not validate CDF, quantile, median or weighted-discrete accumulation.

The Build 44 ARM64 matrix references actually exercised the subsequent native
symmetric-eigen and QR paths. DSYEV is identified in the non-diagonal symmetric
responses; the QR array response has no separate backend trace. Exact evidence
and bounds of that result remain in `LinearAlgebraTechnology.md` and
`Evidence/LinearAlgebra-Build44-NativeResults.json`. Current complete packaging
and physical performance acceptance remain separate.

`DistributionMomentsAndInverseHyperbolic.md`,
`Evidence/NativeMathExtensions-ABI.json` and
`Evidence/Build47-ReferenceResults.json` preserve the new call boundaries and
actual reference results at that earlier checkpoint. They do not expand SymEngine's integration beyond the validated polynomial bridge. FLINT was subsequently
linked at Build58; the narrow integrated-Arb quantile calls are added at Build60.

## Evaluated additional libraries

The locked FLINT3.6.0 shared library is linked and supplies the verified rational-polynomial factor bridge. Build60 adds its existing squarefree/Sturm predicates for bounded exact conic resultants and the integrated Arb `erfcinv` function for normal quantiles. Per-call bounds must agree on one final binary64 rounding. See [FactoredConicIntersections.md](FactoredConicIntersections.md) and [NormalTailAccuracy.md](NormalTailAccuracy.md) for actual ABI/Swift/CLI/MCP receipts and remaining native acceptance.

These narrow calls do not integrate arbitrary complex ball arithmetic, all polynomial root isolation or a general CAS. Bounded complex determinant and inverse operations now call FLINT's Gaussian `gr_mat_det_fflu` / `gr_mat_nonsingular_solve_den_fflu` and rational `fmpq_mat_inv` / `fmpq_mat_mul` paths, with exact verification and checked final projection; see [ComplexMatrixInverseUnification.md](ComplexMatrixInverseUnification.md). This does not integrate every FLINT matrix operation or complete complex decompositions. The existing `build_native_math.py --check` receipt still names its two polynomial modules accurately. `test_native_flint_functions.py` separately runs the three newly used upstream test functions; neither receipt claims the entire FLINT/Arb suite.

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

The follow-up [linear algebra audit](LinearAlgebraTechnology.md) records actual
large/subnormal-scale failures, the scoped DSYEV/QR integration and retained
portable implementations. Its new Apple paths have their own native validation
gate; the earlier DGEEV/DGESVD results do not stand in for those new calls.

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
python3 script/test_precision_reference.py
```

The script downloads only the locked archives, verifies SHA256 before extraction,
and builds beneath `.native-math/`. `--source-cache /path/to/archives` permits a
build using the included source archives without downloading them. GMP and MPFR
are shared libraries. SymEngine is a position-independent static library linked
to those exact GMP/MPFR builds, with its thread-safe reference counting enabled.
No system-installed version is intentionally substituted.

GMP and MPFR each have an explicitly locked GNU HTTPS mirror. Both projects
identify the GNU FTP server as an official download location on their project
sites. Each transfer has a 10-second connection limit, a 90-second transfer limit
and a 100-second process limit. On a transfer failure the script tries the next
locked location; HTTPS certificate verification and HTTPS-only redirects remain
enabled. The archive enters the cache only after its unchanged locked SHA256
matches. A checksum mismatch stops the build rather than being treated as an
availability failure. The receipt's `sourceAcquisition` records the selected and
effective URL and failed attempts; pre-existing or provided archives are marked
as cache inputs without inventing a download URL.

This was added after Build 41's actual macOS CI
[`52825307412`](https://github.com/airanluo-dot/Axiom/actions/runs/52825307412)
confirmed Apple Silicon / Xcode 27.1 but timed out contacting the GMP primary
source before Swift compilation began. Actual downloads from the GNU mirrors
matched both original hashes. A real HTTP failure exercised fallback, and a
deliberately incorrect expected hash was rejected without a cache entry or a
remaining partial download. The source acquisition evidence is in
[`Evidence/NativeSourceMirrorReview.json`](Evidence/NativeSourceMirrorReview.json).
The mirror check does not claim that the subsequent native compilation passed.

The production downloader can be verified without rebuilding the native libraries:

```bash
python3 - <<'PY'
import importlib.util, json, pathlib, tempfile
root = pathlib.Path.cwd()
spec = importlib.util.spec_from_file_location("native_build", root / "script/build_native_math.py")
build = importlib.util.module_from_spec(spec)
spec.loader.exec_module(build)
for locked in json.loads((root / "ThirdParty/native-math.lock.json").read_text())["libraries"]:
    for mirror in locked.get("mirrors", []):
        source = dict(locked, source=mirror, mirrors=[])
        with tempfile.TemporaryDirectory() as directory:
            print(json.dumps(build.download_archive(source, pathlib.Path(directory) / source["archive"])))
PY
```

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

The dependency receipt records Linux x86_64 and the actual compilers
`cc (Debian 14.2.0-19) 14.2.0` / `c++ (Debian 14.2.0-19) 14.2.0`; the shared
Swift test run used Swift 6.2. Evidence is under `artifacts/native-math/` and
`artifacts/continuation/`, with dependency build logs under
`.native-math/logs/`. These files are generated evidence and are not source.

| Check | Observed result |
|---|---|
| GMP 6.3.0 upstream `make check` | 177 passed, 1 skipped, 0 failed, 0 errors |
| MPFR 4.2.2 upstream `make check` | 198 passed, 0 skipped, 0 failed, 0 errors |
| SymEngine native build | Completed with GMP/MPFR from `.native-math`; upstream suite not run |
| Real C ABI integer checks | 629 passed, using independent Python integer/GCD arithmetic and concurrent immutable-handle reads |
| Real C ABI elementary checks | 15 passed, including independent 300-digit Python Decimal references and rejection of invalid domains/unsupported operations |
| Real C ABI polynomial checks | 6 passed: exact cubic coefficients `(1/2+x/3)^3 = 1/8+x/4+x²/6+x³/27`, oversized endpoint-power rejection, and four zero-exponent inputs in a separate process with a five-second timeout |
| Real C ABI interval regression checks | 8 passed, covering enclosure values, domain/indeterminate status, and cleared outputs on error |
| Additional independent native interval review | 31 passed: 23 range-enclosure checks against 900-digit mpmath plus complete monotonic/trigonometric critical-point ranges, and 8 status/output checks; includes internal extrema, inverse-function boundaries and very small positive outputs |
| Additional independent polynomial review | 8 positive-exponent coefficient sets matched Python `Fraction` convolution; four zero-exponent inputs returned immediately after the bridge fix |
| Swift integration and domain/precision suites | Build 42 working tree: 631 XCTest cases and 49 Swift Testing cases passed. This includes 7 grouped regression methods consuming all 40 independent precision fixtures; exact-definition input notes and original domain restrictions remain checked |
| Actual CLI / MCP | Shared interface tests passed; each protocol passed all 40 precision fixtures. The result records the source fingerprint and fixture hash so uncommitted work is not attributed to an earlier commit |
| Apple Silicon build, relocation/signing and physical UI performance | Must be recorded by native CI and actual Mac acceptance; no Linux equivalence claimed |

An early local Swift attempt exhausted the temporary filesystem; it was stopped,
and the integrating thread runs the shared build on the workspace filesystem.
That environmental failure is not recorded as a passing Swift test. No Mac
latency or speedup is claimed from the portable bridge tests.

`artifacts/native-math/IndependentReferenceResults.json` records actual bridge
versions, its path and hash, and the check counts. The independent review files
`independent-interval-review.json` and `independent-polynomial-review.json` under
`artifacts/continuation/` preserve actual inputs, returned bounds and reference
results. The latter retains the original zero-exponent timeout as well as the
successful repair. The continuation document and CI artifacts carry the final
commit/build association; generated local evidence alone is not release approval.

## Primary sources reviewed

- [GMP 6.3.0 project, download and license](https://gmplib.org/)
- [GNU GMP source mirror](https://ftp.gnu.org/gnu/gmp/)
- [GMP 6.3.0 manual](https://gmplib.org/manual/)
- [MPFR 4.2.2 release](https://www.mpfr.org/mpfr-4.2.2/)
- [MPFR project and its official GNU download link](https://www.mpfr.org/)
- [GNU MPFR source mirror](https://ftp.gnu.org/gnu/mpfr/)
- [MPFR 4.2.2 manual and rounding contract](https://www.mpfr.org/mpfr-4.2.2/mpfr.html)
- [SymEngine project and build options](https://github.com/symengine/symengine)
- [SymEngine 0.16.1 exact source archive](https://codeload.github.com/symengine/symengine/tar.gz/refs/tags/v0.16.1)
- [SymEngine C++ solver API](https://symengine.org/symengine/solve_8h_source.html)
- [FLINT introduction, Arb merge and licensing](https://flintlib.org/doc/guide/getting-started/introduction.html)
- [FLINT release history](https://flintlib.org/doc/history/flint3/index.html)
- [curl transfer and connection timeout semantics](https://curl.se/docs/manpage.html)

The dependency lock pins the source actually built; these links are supporting
documentation, not a request to fetch or upgrade a floating latest version.


## Build61 relocation verification extension (native execution pending)

`test_native_bundle.py` now runs the existing50-case normal-tail/quantile and25-case factored-conic reference suites against the actual copied app helpers, after their version, signature, architecture and library load checks. The subprocess inherits the verifier's cleaned loader environment. Both suite results are retained even if one fails; they write dedicated relocated receipts rather than replacing the ordinary source-checkout results. This specifically exercises the new Arb and Sturm product paths after moving the application. The Python verifier is a development tool; it does not add a Python dependency to the app.

The Python source compiles and repository checks pass on Linux. The relocated ARM64 application check cannot run here and remains pending the next authorized native job. The earlier Build58 relocation pass predates these added calls and is not evidence for them.

## Circular functions, exact inputs and tails

[Scientific functions](ScientificFunctions.md) describes the additional FLINT/Arb calls, exact argument handling, directed binary64 bounds and executable references. Run `python3 script/test_scientific_native.py` after `python3 script/test_native_math.py` against the actual shared verification library.

## Gaussian integer matrices

The pinned FLINT 3.6.0 dynamic library also supplies
[`gr_mat_det_fflu` and `gr_mat_nonsingular_solve_den_fflu`](https://flintlib.org/doc/gr_mat.html)
over the [Gaussian integer ring](https://flintlib.org/doc/fmpzi.html).
`Sources/CNativeMath/GaussianMatrix.cpp` uses the same library and existing
license and source archive. `script/test_native_math.py` resolves both live
symbols to that installation, checks malformed data and limits, compares
determinants with closed forms and multiplies both inverse products with
independent integer arithmetic. See [matrix operations](MatrixOperations.md)
for denominator clearing and the binary64 interface contract.

For exceptional coefficient sizes and residual checks, the same FLINT
library supplies `fmpq_mat_inv` and `fmpq_mat_mul`. See the
[block representation](ComplexMatrixInverse.md). The direct checker
`python3 script/test_complex_matrix_inverse_native.py` compares 42
numeric and failure controls and verifies loaded library paths and hashes.

For rectangular complex row reduction, the same pinned FLINT library
provides `gr_mat_rref_den_fflu`. Its native result is checked for canonical
pivot structure and exact reconstruction. Run
`python3 script/test_complex_matrix_rref_native.py` and
`python3 script/test_complex_matrix_rref_reference.py` after building the
two helpers. The conic area operation uses Arb to enclose π times a
square root in one final projection. Run `python3 script/test_conic_area_native.py`
and `python3 script/test_conic_area_reference.py` for that boundary.
