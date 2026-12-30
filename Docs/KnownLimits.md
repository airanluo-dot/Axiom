# Observed implementation limits

This supplements the complete requirements in `Coverage.json`; it is not an
exhaustive scope list or permission to omit unfinished first-Beta capabilities.

## Build 49 scope defects and Build 50 corrections

These are real read-only calls to the Build49 CLI, not hypothetical gaps inferred
from the coverage status. The three unchanged transcripts are
`Evidence/Build49-Scope-Audit-1.json`, `-2.json`, and `-3.json`. Each first requests
the running version and records executable SHA256
`05d595437709a3e9483afb7addf7defd7d73bf7f986ab5c62a6545adf168fd1f`.
The shared 728 XCTest/55 Swift Testing and existing reference suites passed;
they do not cover these newly discovered counterexamples. The affected coverage
rows originally remained failed/pending. Build50 corrects these bounded cases
and supplies real independent checks below; complete acceptance remains pending.

| Scope | Reproduction and observed defect | Required correction |
| --- | --- | --- |
| Equation-system domains | With `f(t)=1`, `solve.system` for `f(1/x)=1, x+y=1` claims a complete infinite affine family including `(0,1)`. Direct `evaluate f(1/x)` correctly rejects `x=0`. | Preserve eager evaluation of every argument and the original domain over the whole solution family, not only one particular point. |
| Tangent-plane scale invariance | At `(0,0,0)`, `1e-8*(z-1)=0` wrongly returns the plane `z=0`; `z-1=0` rejects that point. At the correct point `(0,0,1)`, scaling by `1e-20` wrongly reports zero gradient. | Remove coefficient-dependent absolute membership/gradient thresholds while retaining genuine singularity and original-domain checks. |
| Unit conversion range | Identity conversions of finite `1e308` from `km` to `km` and `Wh` to `Wh` fail on an intermediate product. | Keep representable final values without intermediate overflow, including affine temperature conversions. |
| High-precision function scope | `root(8,3)` at 80 decimal places returns a wrong unary-arity error; `cbrt` and `coth` are unsupported in that path. | Reuse the existing native precision/interval machinery, preserve domains and original function semantics, and add independent decimal references. |
| Full-text table search | `document.search` finds a cell `1` but misses column headers `temperature` and `pressure` in the same in-memory table. | Use the same searchable table content in the native workspace and shared document operation. |
| Standard deviation and variance | `stdevp([1e-200,3e-200])` returns zero and the scaled `1e200` case errors, although the standard deviations are representable. Summary variance also silently becomes zero. | Compute standard deviation before narrowing variance; distinguish true zero from an unrepresentable nonzero moment. |
| Quantile parity | `evaluate quantile([-1e308,1e308],0.5)` errors, while the statistics operation and median return zero. | Reuse shared stable interpolation and preserve consistent exact/range semantics across entry points. |

### Current correction evidence and remaining boundaries

Build50 passes 774 XCTest and 55 Swift Testing, 95 independent precision cases,
and 51 cross-module boundary cases plus 12 returned-domain-guard evaluations
through each actual CLI/MCP protocol. Original Build49 failure transcripts remain
unchanged. `Evidence/Build50-ReferenceResults.json` identifies the tested source,
binaries, commands, initial failures and their corrections.

The system solver retains original eager argument domains across the complete
parameterized family. It returns guarded sets, with conditional status where
nonemptiness/completeness is unproved. General nonrational/multivariate domain
proofs remain incomplete. Tangent construction first certifies that the exact
supplied coordinate lies on the original equation, then normalizes the symbolic
gradient before binary64 narrowing; it does not project approximate coordinates
onto a surface. The lower callback mesh API remains a numerical approximation.

List statistics share exact centered moments and type-7 interpolation. Standard
deviation is computed before narrowing variance; unrepresentable nonzero summary
moments are omitted with reasons, not silently zeroed. Required summary fields
can still cause an explicit range error. Unit transformations are exact until
final output, using documented decimal constants and input round-trip semantics.
GMP/MPFR roots and reciprocal hyperbolics reuse directed intervals; precision
remains real-only, bounded and able to report indeterminate convergence. See
`ListStatisticsArithmetic.md`, `PrecisionAndUnitBoundaries.md`, `TangentPlanes.md`.
Table headers now use the shared search path. None of these local checks grants
native/physical acceptance or narrows the original feature scope.

The audit created no user document and changed no source. These fixes remain
part of this same first-Beta goal. No release or accepted feature status follows
from the separately successful formula-image work.

## Exact roots of reducible higher-degree polynomials

### Historical observation

Observed on 2026-12-31 through the actual Build 42 Linux debug CLI while checking
the native bundle verifier's mathematical assertions:

```sh
.build/debug/axiom request '{"operation":"solve","arguments":{"expression":"(3*x+1)^3=0"}}'
```

The real response reported `status="finite"`, the numerical coordinate
`-0.3333333333333333`, `exactRoots=[]` and `isComplete=false`, with method
`rational polynomial isolation with original-domain validation`. It explicitly
said higher-degree roots are approximate unless an exact root is supplied.
The same input passed to `factor` produced an exact rational factorization.

Thus this is an honestly reported incomplete solve, **not** completion of exact
algebraic solving. Future work must connect verified rational factor/root
information to the higher-degree solver while preserving the original domain,
repeated roots, resource bounds and completeness semantics. Do not change its
flag to true merely because numerical sampling finds the expected coordinate.

The packaging smoke check uses `(3*x+1)^2=0`, which actually returns exact root
`-1/3` with `isComplete=true` and still invokes the native polynomial-power path.
This keeps deployment verification within an existing verified operation without
hiding the cubic limitation or changing the solver implementation.

### Current source repair

`NumericalCalculus.swift` now reuses the bounded exact `rationalRoot` search that
already backs `factor`. After excluding all common factors with original
denominator and zero-power restrictions, it verifies each rational candidate in
the original equation and removes its linear factor with exact arithmetic,
including repeated multiplicities. A remaining linear or quadratic polynomial
uses the existing algebraic solver. These operations can establish a complete
root set for examples such as `(3*x+1)^3=0`; a sampled coordinate alone cannot.

Interval membership is checked against the exact rational values of the supplied
binary64 interval endpoints, before projecting roots for display. Exact roots are
deduplicated by rational value, so distinct fractions sharing one binary64
coordinate remain distinct. Cancellation and resource failures propagate instead
of becoming rejected candidates or no-solution results.

Independent review then found that the pre-existing irrational quadratic branch
still tested interval membership using its rounded display coordinate. The actual
CLI incorrectly included `sqrt(2)` in `[0, 1.414213562373095]`, whose upper endpoint
is strictly below that root. Both the direct quadratic and the new rational
deflation path exhibited this error; the original responses are preserved in
`Evidence/QuadraticInterval-Before.json`.

That branch now compares the algebraic root
`(-b ± sqrt(b²-4ac))/(2a)` directly with each exact rational endpoint. It classifies
the signs before comparing the rational discriminant with a rational square and
reverses the inequality for negative `a`; it does not approximate the square root
for this decision. Only an exact membership proof can bypass the display
coordinate's interval check. Original-equation domain and residual validation
still run, and an unverified candidate still prevents a completeness claim.
Distinct irrational roots sharing a display coordinate are independently checked
against each endpoint.

The shared low-degree polynomial root routine uses the same exact membership
rules for `excludedPoints`, including linear roots, repeated quadratic roots and
original zero-power holes. A high-degree numerical search may use those low-degree
roots as critical sampling points; only when building that numerical sampling
grid are their display coordinates clipped, sorted and deduplicated. This keeps
the grid inside its interval without turning display coordinates into an
algebraic membership proof or a completeness claim.

Large polynomial products also exposed a scale limitation in original-equation
residual validation. Only when **both entire original equation sides** are proven
to be polynomials with no variable denominator or original domain hole does the
validator allow the exact sum of absolute polynomial coefficient terms as a
product's scale. The original expression is still evaluated first and the
requested tolerance is unchanged. Any side with a variable denominator or
reciprocal factor retains the stricter existing path for the whole equation;
division and multiplication by an inverse near a pole remain unverified rather
than acquiring a false complete result. The intermediate implementation's local
subtree permission was insufficient: two large cancelling polynomial terms could
mask an unrelated near-pole residual. Its actual failure is preserved in
`Evidence/PolynomialResidualScale-Before.json`, and the regression includes the
rational term on either equation side.

The existing search bound has not changed: after clearing coefficient
denominators, the absolute integer constant and leading coefficients must fit
the bounded search (at most `1_000_000` each), except for its existing zero-root
and linear special cases. Failure to find a bounded rational factor proves
neither irreducibility nor absence of real roots. A remaining polynomial of
degree greater than two stays numerical and `isComplete=false`; an unverifiable
quadratic candidate near a pole also keeps the result incomplete. General exact
algebraic root representation and complete isolation remain unfinished scope.

`Tests/AxiomMathTests/RationalFactorSolverTests.swift` adds analytical regressions
for repeated rational factors, a quadratic remainder, an unresolved cubic,
original-domain holes, exact interval boundaries, coincident display coordinates,
unverified irrational candidates, unchanged search bounds, resource errors and
cancellation. The final coordinated Build 45 Linux Swift 6.2 run passed **654
XCTest cases**, including all **16 new regression methods**, and **49 Swift
Testing cases**, with zero failures or errors. The actual final receipts are
`artifacts/continuation/build45-verified-tests.xml`,
`artifacts/continuation/build45-verified-tests-swift-testing.xml` and the matching
log. To reproduce the solver-focused subset after verifying the fixed native
dependencies:

```sh
swift test --jobs 2 --filter 'RationalFactorSolverTests|RationalFactorSolverCancellationTests|SolverDomainPrecisionTests|SolverCancellationPropagationTests|MathEngineTests|NativeMathIntegrationTests'
```

This records portable mathematical validation. It does not establish macOS
execution, the whole feature matrix or release acceptance; the full checkpoint
and protocol evidence belongs in `DevelopmentProgress.md` and
`Verification-2026-12-31.md`.

Six additional boundary regression methods cover the direct and deflated
quadratic paths, positive and negative roots and coefficients, neighboring
binary64 endpoints, irrational roots sharing the display coordinate `1`, and
coefficient scales of `1e-300` and `1e300`, plus denominator and zero-power domain
exclusions and a mixed polynomial/rational residual. The existing near-pole test
now also checks three equivalent inverse or division product arrangements. These
additions are included in the final 654-case XCTest result above. Earlier
49-case and 54-case targeted runs preceded the later repairs and do not serve as
validation of the final source.

## Repeated irrational factors: recorded gap and exact GCD reuse

The Build 45 actual CLI request `solve("(x^2-2)^2=0")` returns two numerical
coordinates, no `exactRoots`, and `isComplete=false`. The result is honestly
incomplete; the full response and executable hash are retained in
`Evidence/RepeatedQuadratic-Before.json`.

Build 46 now reuses the existing `Polynomial.gcd(P,P′)` only after the existing
bounded rational search returns no factor. It verifies zero remainder and a
strict degree decrease before continuing with the exact linear/quadratic path.
Original-domain factor removal precedes this reduction. The same calculation
records a `square-free-distinct-roots` learning step: the two equations have the
same distinct zero set, but the polynomials are not identical. No search bound
or integer-factorization algorithm was extended.

Actual shared tests and CLI/MCP calls now return two exact quadratic roots and
`isComplete=true` for `(x²−2)²=0`, while the original denominator-excluded roots
remain absent. `(x³−x−1)²=0` reduces to an unresolved cubic and stays incomplete.
`(1001x+1)³=0` can now be solved exactly by the verified GCD reduction, so its
old bounded-search example is retained as a success regression; the genuinely
square-free `(1000001x+333333)(x²+1)=0` still verifies the unchanged search bound
and incomplete result. Cancellation after the actual reduction and resource
errors remain errors. These cases are included in the final **682 XCTest + 49
Swift Testing** Build 46 run and `Evidence/Build46-ReferenceResults.json`.

General exact algebraic representation, complete higher-degree isolation and
all original acceptance requirements remain unfinished. This selected repair
does not establish unrestricted symbolic solving or complete product acceptance.
