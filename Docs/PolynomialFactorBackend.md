# CAS-003: isolated native rational-polynomial factorization

This checkpoint evaluates and executes a mature QQ[x] backend. It does not
change the installed Axiom engine, its dependency cache, package manifest,
version, coverage states or release gate. All original 358 requirements remain.
The current product gap is ordinary univariate rational-polynomial
factorization, not integer factorization or any cryptographic task.

## Existing implementation and retained failure

`MathEngine.factor` in `Sources/AxiomMath/Polynomial.swift` currently extracts
rational linear roots with a bounded search and returns the remaining polynomial
unchanged. The successful responses to `factor(x^4+4)` and
`factor(x^4+5*x^2+4)` are preserved verbatim in
`Evidence/MathBackendScopeAudit-Build 55.json`, with the actual executable hashes
and reported Build 55. Those expressions are equal to the inputs, but they leave
the rational quadratic factors undiscovered:

- `x^4+4 = (x^2-2*x+2)*(x^2+2*x+2)`.
- `x^4+5*x^2+4 = (x^2+1)*(x^2+4)`.

The configured SymEngine 0.16.1 `URatPoly` actually provides Axiom's polynomial
power path, `NativePolynomial.power` → `axiom_polynomial_power` → `pow_upoly`.
Its `uratpoly.h/.cpp` does not provide the required factor operation. The
`factors` template in `polys/uintpoly_flint.h` delegates to the FLINT wrapper;
`flint_wrapper.h` calls `fmpz_poly_factor`. The installed
`symengine_config.h` leaves `HAVE_SYMENGINE_FLINT` undefined, consistently with
`WITH_FLINT=OFF` in `script/build_native_math.py`. This is a statement about the
actual fixed configuration, not a claim that optional SymEngine backends can
never factor polynomials.
The committed `PolynomialFactorCandidate-Linux-SymEngineProbe.json` also records
a real successful compile/run of `URatPoly` power and the compiler's rejection
of `factors(URatPoly)` in that same installed configuration.

## Locked candidate and why this API

The official [download index](https://flintlib.org/downloads.html) lists
FLINT 3.6.0, released 2026-06-29. The unmodified
[release archive](https://flintlib.org/download/flint-3.6.0.tar.gz) has SHA256
`b95e2c7792f5eea4a1c8d2d42c4098434756832e57a094b295eb5dfdc9b4c36b`.
`ThirdParty/flint-factor-candidate.lock.json` locks that origin, version, archive,
hash, shared linkage and LGPL-3.0-or-later selection. The complete upstream
COPYING and COPYING.LESSER texts are saved in `ThirdParty/Licenses/flint-*`.
This candidate is not declared to be an already shipped dependency.

FLINT's [official introduction](https://flintlib.org/doc/guide/getting-started/introduction.html)
documents C11 and ARM64 support; its
[build guide](https://flintlib.org/doc/guide/getting-started/building.html)
documents configure/GNU Make, GMP≥6.2.1 and MPFR≥4.1.0. The website's current
documentation is for a development version, so the downloaded 3.6.0 headers,
configure help, licenses and real calls are the version-specific authority here.
The 3.6.0 configure source explicitly handles aarch64/Apple Silicon. Existing
GMP 6.3.0 and MPFR 4.2.2 satisfy the documented prerequisites; no replacement of
their verified arithmetic is needed.

The narrow candidate calls `fmpq_poly_set_coeff_fmpq`, obtains the canonical
integral numerator/common denominator, and calls the established
`fmpz_poly_factor` ordinary-polynomial API. It returns a rational content and
primitive integral polynomial factors with multiplicities. This is a complete
rational-polynomial factor representation; no new general factorization
algorithm is implemented by Axiom. Enabling another SymEngine optional backend
adds no necessary capability to this typed bridge and would also rebuild the
existing expansion library, so direct FLINT calls keep that proven path intact.

## Actual independent checkpoint

The candidate lives in `script/native/` and is compiled separately by
`script/test_polynomial_factor_candidate.py`. It is not under the product's
`Sources/` tree. The local Linux x86_64 build used GCC 14.2, a shared FLINT library,
thread-local/reentrant support, and the existing read-only GMP/MPFR libraries.
It disabled direct GMP-internal calls. The build and tests did not invoke Swift.

The observed checkpoint results are:

| Check | Actual result | Evidence boundary |
| --- | --- | --- |
| Upstream ordinary-polynomial modules | `fmpq_poly` and `fmpz_poly_factor` passed | Not the complete FLINT test suite |
| Fixed factor/content/multiplicity references | 18/18 | Both original gaps, rational/negative content, nonmonic factors, repeated factors, degree 64 and a 120-digit coefficient |
| Input/status/output ownership boundaries | 12/12 | Invalid coefficients, zero denominator, null/empty input, degree/bit/byte budgets |
| Concurrent native calls | 54/54 across 4 workers | Actual overlapping calls, not a universal thread-safety claim |
| Actual shared-library calls | FLINT 3.6.0/GMP 6.3.0/MPFR 4.2.2 | Runtime version queries and the loaded library dependency listing |
| Existing dependency stability | Before/after hashes equal | GMP/MPFR headers, libraries and their build receipt unchanged |

For every fixed polynomial, the verifier independently multiplies all returned
factors and multiplicities with Python `Fraction` coefficient arithmetic and
compares every coefficient to the input. It also compares the known primitive
factors, so returning the unfactored input would not pass. The native bridge
separately multiplies its result back exactly before returning success. Python
is only a build/reference test tool; the candidate computation is entirely in
the calling native process.

The fixed references are in `Tests/Fixtures/polynomial-factor-reference.json`.
`artifacts/factor-native/BuildReceipt.json` records archive/configuration/compiler
and installed file hashes. `CandidateResults.json` records actual ABI outputs,
timings, source hashes, loaded dependency paths, statuses and independent checks.
Timings are single local verification observations, not a performance benchmark.
The native ABI verifier was rerun from clean source commit
`b86a44516fa6eaaeb44c5e5afba4eb77a3196a78` on branch
`codex/polynomial-factor-20261231`. Its committed evidence is
`Evidence/PolynomialFactorCandidate-Linux-Results.json`; the dependency build
receipt is `Evidence/PolynomialFactorCandidate-Linux-Build.json`, and the complete
build/test log is retained losslessly as
`Evidence/PolynomialFactorCandidate-Linux-Build.log.gz`. The build receipt's
`logSHA256` identifies the decompressed raw log. The source-specific result
records a clean worktree and verifies its source and dependency hashes before
and after execution. This code is based on `aa8635d`; no remote or native Mac
validation of this candidate is implied.

The bridge has explicit documented resource budgets: degree≤64; input≤262144
bytes; each reduced input numerator/denominator≤4096 bits; aggregate input bit
length≤65536; denominator-cleared coefficient≤8192 bits and degree times largest
coefficient bit length≤131072. Exceeding a budget returns a typed resource error,
not an incomplete factorization claimed as complete. These bounds do not imply
a hard wall-clock cancellation guarantee inside FLINT.

## Reproduction without modifying the shared dependency cache

```bash
python3 script/build_polynomial_factor_candidate.py --check --jobs 2
python3 script/test_polynomial_factor_candidate.py
```

Both default to `artifacts/factor-native/`. `--native-prefix` is a read-only
input for the existing locked GMP/MPFR installation. `--prefix` selects a separate
candidate directory; overlap with `.native-math` is rejected. No build products
are installed globally. HTTPS verification remains enabled; environments with
an authorized custom CA can set the standard `CURL_CA_BUNDLE` variable.

For native validation, use an authorized Apple Silicon Mac running macOS 27 and
Xcode 27. The script supplies `-arch arm64 -mmacosx-version-min=27.0`; it must be
executed there, followed by actual loaded-library, packaging and relocation
tests. Linux outputs do not establish any Darwin or real-machine result.

## Product integration still required

The subsequent product change should move this typed ABI into `CNativeMath`,
map it through `NativePolynomial`, and replace only the public factor method's
bounded rational-root loop. The solver's rational-root helper and its verified
learning traces need not change. Axiom must continue to parse the original
expression, resolve the selected canonical variable and exact bindings, and
retain the original `algebraicDomainRestrictions` guards. Only typed rational
coefficients enter FLINT; no variable names, user-function bodies or source
expressions enter an external parser. Constant input handling remains in Axiom.

Integration must then add FLINT to the ordinary native lock/build receipt,
add `flint` to the CNativeMath linker settings and native ABI verifier, and
include its shared library, source archive and license files in the bundle.
The existing LGPL replacement/source-distribution instructions need to name it.
Actual `capabilities.nativeMath` should report the additional factor backend
without mislabeling SymEngine expansion as FLINT. The bundle verifier must prove
the new dependency is relocated and actually used by CLI/MCP after moving the
app. `Package.swift`, the active cache and packaging scripts are intentionally
unchanged in this isolated checkpoint, coordinated with the ongoing handwriting
repair.

Before CAS-003 can be credited with product evidence, run focused Swift tests
for variable/domain semantics and exact factor structure, actual CLI/MCP fixed
references including the original two inputs, the full required engine tests,
and the source-specific Darwin bundle checks. Multivariate, nonrational,
transcendental or arbitrary complex symbolic factorization is outside this
ordinary QQ[x] backend claim and remains in the complete product scope.
