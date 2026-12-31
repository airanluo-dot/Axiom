# CAS-003: native rational-polynomial factorization checkpoints

The first checkpoint evaluates and executes a mature QQ[x] backend in isolation.
A separate source checkpoint prepares its product call path and focused tests;
that path has not yet been compiled as Axiom or validated through new CLI/MCP
binaries. Neither checkpoint changes the active dependency cache, package
manifest, version, coverage states or release gate. All original 358 requirements
remain. This work concerns ordinary univariate rational-polynomial factorization,
not integer factorization or any cryptographic task.

## Existing implementation and retained failure

Before this change, `MathEngine.factor` in `Sources/AxiomMath/Polynomial.swift`
extracts rational linear roots with a bounded search and returns the remaining
polynomial unchanged. The successful responses to `factor(x^4+4)` and
`factor(x^4+5*x^2+4)` are preserved verbatim in
`Evidence/MathBackendScopeAudit-Build55.json`, with the actual executable hashes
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

The first checkpoint's candidate lives in `script/native/` and is compiled
separately by `script/test_polynomial_factor_candidate.py`. The subsequent
product source checkpoint moves the same ABI into `Sources/CNativeMath/`; the
verifier continues to compile only that C++ bridge against the isolated library.
The local Linux x86_64 build used GCC 14.2, a shared FLINT library,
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

### Verification against the unified installed dependencies

After the root integration has completed `build_native_math.py --check`, run:

```bash
python3 script/test_polynomial_factor_candidate.py --installed
```

This mode compiles the actual product C sources against the unified
`.native-math/include` and `.native-math/lib`, and runs the same 18 fixed
factorizations, 12 ABI boundaries and 54 concurrent calls. It writes its test
library and `NativeResults.json` under `artifacts/polynomial-factor-native/`;
neither the test binary nor the receipt is written to the dependency cache.
`--output` may select another artifact directory, but a path inside the native
dependency prefix is rejected. `--native-prefix` selects a different complete
unified installation; `--prefix` is reserved for the original isolated mode.

Installed mode requires the ordinary `BuildReceipt.json`, not the isolated
candidate receipt. It checks the unified lock and build-script hashes, platform,
prefix, exact source entries, source-archive hashes and all recorded artifact
hashes, and requires `upstreamTests.flint`, `.gmp` and `.mpfr` to be `passed`.
It records those inputs before and after verification. Runtime version queries
and `dladdr` additionally identify the actual files supplying the FLINT, GMP and
MPFR calls; they must resolve to the verified installation's libraries. Merely
passing another installation's same-version library does not satisfy that check.

Results identify `mode: installed` or `mode: candidate` and carry the current
source, dependency and build-receipt hashes. The earlier isolated candidate
results remain separate evidence. An installed-mode C ABI pass does not itself
prove the Swift adapter, CLI/MCP app binaries or native bundle acceptance. The
new mode must be executed by the root after its unified builder finishes; no
success for that pending installed run is asserted here.

For native validation, use an authorized Apple Silicon Mac running macOS 27 and
Xcode 27. The script supplies `-arch arm64 -mmacosx-version-min=27.0`; it must be
executed there, followed by actual loaded-library, packaging and relocation
tests. Linux outputs do not establish any Darwin or real-machine result.

## Prepared product source and remaining integration

The separate product source change moves the ABI into
`CNativeMath/PolynomialFactorization.cpp`, exports it through the module map,
decodes its typed result in `NativePolynomial`, and replaces only the public
factor method's bounded rational-root loop. The solver's rational-root helper
and its verified learning traces remain unchanged. Axiom still parses the
original expression, resolves the selected canonical variable and exact
bindings, and retains the original `algebraicDomainRestrictions` guards. Only
typed rational coefficients enter FLINT; no variable names, user-function
bodies or source expressions enter an external parser. Zero and constant
handling retain the original early return in Axiom.

`NativePolynomialFactorTests` contains five focused methods for real factor
structure, rational content/multiplicity, exact large coefficients, selected
Unicode variables/bindings, original domain exclusions, constants and the limits
of the displayed learning steps. They are prepared but not executed in this
agent's worktree. `LearningAlgebra.explainFactor` keeps its existing rational-root
and synthetic-division steps, while its note accurately distinguishes those
displayed steps from the final native factorization. This does not claim a
complete new teaching derivation for the backend's quadratic/higher factors.

`script/test_polynomial_factor_reference.py` invokes actual factor and parse
operations through both CLI and MCP for 21 fixed cases. It checks primitive
factor structure, complete exact coefficient products, serialized expression
round trips, the selected Unicode variable, and actual evaluator behavior at
two excluded and two permitted domain points. The retained Build 55 executables
give **CLI10/21 and MCP10/21**, with no protocol/source-verification issues. The
11 failures retain an unfactored or incompletely factored polynomial; their
returned expressions remain mathematically equal to the inputs. Original
domain exclusions and permitted values passed. The original two requests are
preserved exactly. This is a before-fix baseline, not a result for the new Swift
call path. The complete transcript is retained losslessly in
`Evidence/PolynomialFactorProduct-Build55-Before.json.gz`, with a small companion
summary `Evidence/PolynomialFactorProduct-Build55-BeforeSummary.json` containing
the actual binary hashes and original two CLI/MCP responses. The uncompressed
transcript hash and byte count are recorded alongside the archive hash.

The prepared product source commit is
`191dc13a1ee431a45b4ed4d58ee697766153f5d9`. The C-only verifier was run from that
clean source state and its actual 18/18, 12/12, 54/54 result is preserved separately in
`Evidence/PolynomialFactorProduct-PortableABI.json`. The before-fix interface
verifier was also run from that clean source state while explicitly selecting
the old Build 55 executable directory. Its `sourceCommit` identifies the new
verifier; the binary hashes/version and separately inspected binary-source
checkout identify the old execution evidence. Neither record asserts that the
new Swift call path has been built or exercised.

The root integration must add the pinned FLINT entry to
`ThirdParty/native-math.lock.json`, add its configure/build branch and checks to
`script/build_native_math.py`, and add `flint` to `Package.swift` and the link
command in `script/test_native_math.py`. The existing SymEngine build can keep
`WITH_FLINT=OFF`: the new bridge directly uses FLINT without changing the
verified expansion backend. `NativeMathBackendInfo` adds
`polynomialFactorLibrary`/`polynomialFactorVersion` runtime queries and preserves
the original SymEngine `polynomialLibrary`/`polynomialVersion` fields.

The generic lock-driven `script/bundle_native_math.py` must include the new
shared library and matching source archive; its LGPL instructions in
`ThirdParty/NativeMathDistribution.md` need to name FLINT. Extend the explicit
math-library checks and actual factor request in `script/test_native_bundle.py`
to prove FLINT is relocated and used by the packaged CLI/MCP after moving the
app. Do not copy this Linux-built library into a Mac bundle. `Package.swift`,
the active cache and all ordinary build/packaging scripts remain intentionally
unchanged here so this work does not alter the frozen Build 57 handwriting and
numerical checkpoint. The prepared product source commit must be integrated
together with those dependency/link changes before a Swift build can succeed.

Before CAS-003 can be credited with product evidence, run focused Swift tests
for variable/domain semantics and exact factor structure, actual CLI/MCP fixed
references including the original two inputs, the full required engine tests,
and the source-specific Darwin bundle checks. Multivariate, nonrational,
transcendental or arbitrary complex symbolic factorization is outside this
ordinary QQ[x] backend claim and remains in the complete product scope.

After root has completed the dependency/link integration, the focused commands
are:

```bash
swift test --filter NativePolynomialFactorTests
python3 script/test_polynomial_factor_reference.py
```

These do not replace `build_native_math.py --check`, `verify_swiftmath.py`, the
required complete shared test/interface suite, or actual ARM64 bundle checks.

## Coordinated Build58 product validation

The root integration now includes FLINT in the ordinary fixed native lock,
shared-library build, Package linker settings and LGPL source distribution.
GMP/MPFR versions and the proven SymEngine power path are unchanged. The
ordinary dependency build actually passed GMP and MPFR upstream tests and the
two selected FLINT polynomial modules. All library/header/source hashes and
complete build logs are retained in `Evidence/Build58-Validation.zip`.

The integrated Swift factor and existing learning/native tests passed26/26.
Actual Build58 CLI/MCP each pass21/21, with no verifier issues. The final
same-source run includes937 XCTest, 58 Swift Testing
and all20 independent executable suites. `--installed` separately passes18/18
fixed factors,12/12 ABI boundaries and54/54 concurrent calls; `dladdr` confirms
the called FLINT/GMP/MPFR images are the verified unified installation. This is
new product-installation evidence, distinct from the earlier candidate receipt.

`Evidence/Build58-ReferenceResults.json` indexes the actual source fingerprint,
transcripts, returned factor ASTs, version, native load paths and binary hashes.
The first metadata check correctly rejected the still-Build57 continuation row;
only `Docs/Coverage.json` was corrected to58 and those two gates were rerun.
Those original failed commands/logs are retained under `build58-before-sdk`.
A later real Mac attempt exposed the separate native-host SDK compilation
blocker. After that script repair, the entire shared test/reference sequence
was rerun against the new unchanged-before/after source fingerprint.

The relocated Mac verifier now requires the actual FLINT runtime version,
packaged load path and nontrivial factor structure through both installed
helpers. That Darwin verification has not yet run for Build58. The numerical
solver still has separate exact-factor reuse work; successful factor requests
do not establish complete equation solving or general CAS acceptance.

## Build 58 CI metadata failure and isolated repair

The Build58 portable job163767874910 failed before compiling the standalone
factor bridge: direct `git rev-parse HEAD` was rejected by Git's ownership check
for the container-mounted checkout. Its source-specific raw logs and artifact
are preserved in `Evidence/Build58-PortableCIResults.json`; no native-factor
receipt was emitted. This is not a factor arithmetic failure. Subsequent
independent937 XCTest,58 Swift Testing and20 reference suites passed, while
the job correctly remained failed.

The verifier now uses the repository's existing `git_metadata` helper, which
sets `safe.directory` to exactly this checkout for each read-only Git command.
It still requires the actual commit/status; no global Git setting, wildcard
trust or placeholder commit is used. With `GIT_TEST_ASSUME_DIFFERENT_OWNER=1`,
the original unqualified Git read reproduced exit128 and the fixed verifier
actually compiled/loaded the verified libraries and passed18 factors,12 ABI
boundaries and54 concurrent calls. `Evidence/NativeFactor-GitOwnership-Results.json`
indexes the original rejection and new raw receipt. New CI/Darwin verification
remains separate and pending.
