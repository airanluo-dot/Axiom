# Exact conic intersections from native polynomial factors

This checkpoint continues the original 358 requirements and the single complete
`v0.1.0-beta.1` goal. It adds a bounded exact conic path; it does not establish
generic quartic root isolation, full Geometry acceptance, or a release.

## Actual Build 58 failures and executable identity

The isolated branch starts from pushed main
`1d0745ae81c70933db1561661dfa92bdc8ed5745`. Before another root build, the actual
Build 58 `axiom` and `axiom-mcp`, their adjacent resource bundles, and their native
libraries were copied to a separate baseline directory. The checkout at capture
was `94c93720ca92d29098ac535e813375109b251133`; that later checkout identifier is
not asserted to be the source compiled into the saved binaries. The observed
version responses report build `58`, version `0.1.0-beta.1`.

`Evidence/FactoredConicIntersections-Build58-Probes.json` retains the manifest,
all binary/resource/library SHA256 values, the original requests, and complete
stdout/stderr and structured replies from both interfaces. The CLI SHA256 is
`9db51992d67da3ed0a62f9d057fa1dbb3c4591f823d31aa2690c03647d73d7ac`; MCP is
`cb5420e464d4f89b742b821fd4e220cebe6154300f11997ca0a176083527a92b`.

For example, both interfaces reject this input with `non_convergence` because
its exact coefficient ratios cannot be preserved by the binary64 fallback:

```text
intersections(circle((0,0),1),conic(5,-6,5,0,0,-8+3e-20))
```

Subtracting eight times the unit-circle equation leaves
`(x+y)^2 = 10^-20`. With `δ=10^-10`, its four intersections are

```text
x = (s*δ + t*sqrt(2-δ²))/2
y = (s*δ - t*sqrt(2-δ²))/2,  s,t ∈ {-1,1}.
```

Their separation is representable in binary64. The prior coefficient-projection
guard is correct to refuse altered coefficients; the missing capability is an
exact path before that guard. The negative perturbation has
`(x+y)^2 = -10^-20` and no real intersection, but Build 58 also rejects it.
Separately, `conic(5,-6,5,0,0,-5)` intersects the unit circle at the four rational
axis points. Build 58 returns approximate coordinates, including nonzero
`±3.2311742677852644e-27` where the exact coordinate is zero.

The 25 new fixed cases retain these inputs and add rotated translated ellipses,
another conic, hyperbolas, degenerate quadratics, real-root field combinations,
closed arcs and honest unsupported outcomes. Actual Build 58 passes **CLI 5/25
and MCP 5/25**, with no transport/harness issues. The complete failing receipt
is `Evidence/FactoredConicIntersections-Build58-Before.json`. Counts describe this
fixed suite only, not the extent of product completion.

## Existing mature backend and narrow added access

The existing locked FLINT 3.6.0 QQ polynomial bridge remains unchanged. Its
`fmpz_poly_factor` call supplies primitive integer factors with multiplicities;
the existing C bridge exactly multiplies content and all factors back before it
returns. The new `RationalPolynomialFactorization` adapter exposes only those
typed coefficients to `AxiomGeometry`. It does not introduce expression parsing,
another factorization algorithm, a new dependency, a process, or a Python runtime.
The configured SymEngine path still serves the previously verified polynomial
power operation; no unimplemented general CAS capability is attributed to it.
See `PolynomialFactorBackend.md` and `ThirdParty/native-math.lock.json` for the
existing source, license, build and call-path records.

Actual Build 58 `factor` calls through CLI and MCP already split the near-tangent
resultant `36*x^4-36*x^2+9*(1-10^-20)^2` into two rational quadratics. They return
`9*(2*x^2-1)^2` at tangency and `36*x^2*(x-1)*(x+1)` for the four axis points.
Those raw factor calls are in the saved probe receipt. This establishes an
existing executable library capability, rather than inferring one from headers.

The negative perturbation's resultant is irreducible over QQ, so factorization
alone cannot prove it has no real roots. A separate narrow C ABI now calls
FLINT's existing `fmpz_poly_num_real_roots_sturm`. The fixed FLINT 3.6.0
`doc/source/fmpz_poly.rst` and `src/fmpz_poly/num_real_roots_sturm.c` state and
implement the squarefree precondition. The new bridge checks it with the
existing `fmpz_poly_is_squarefree` before calling the count routine. It accepts
nonzero integral polynomials of degree at most four, with explicit byte and
coefficient-bit limits. It does not construct or isolate roots. Primary-source
and installed-build-receipt hashes are retained in
`Evidence/PolynomialRealRootCount-UpstreamSources.json`; the public upstream
reference is [FLINT's fmpz_poly documentation](https://flintlib.org/doc/fmpz_poly.html).

## Exact topology and incidence

The previously verified finite-locus, line, circle, proportional-quadratic and
concentric axis-aligned reductions still run first. The new path uses both
existing exact rational coordinate resultants, and applies these rules:

1. An exactly zero resultant denotes a common component after the earlier
   empty/singleton/proportional classifications. It is not returned as a finite
   empty point set.
2. The established native factorizer supplies all factors. Linear and quadratic
   factors yield all of their real roots using the existing rational radical
   constructor. Repeated factor multiplicity does not duplicate a point.
3. A higher-degree factor may be excluded only when its exact native Sturm count
   is zero. A positive count returns `nil` to the existing backend: a root count
   does not supply coordinates or authorize a partial point list.
4. Every intersection must project to a real root of each nonzero resultant.
   Pairing the complete coordinate roots gives a finite candidate set. Each pair
   is substituted into **both original conics exactly**, removing projection
   artifacts caused by leading coefficients and spurious coordinate pairings.
5. Original closed-arc membership runs on those exact candidates before coordinate
   projection. Existing endpoint, singleton, common-arc and affine semantics are
   preserved. Existing representation-collision errors remain: two distinct
   points that round to one cannot be silently merged.

For a point `x=a+b√d, y=c+e√f`, exact conic incidence has coefficients in
`{1,√d,√f,√(df)}`. Rational square roots have already been reduced. If `f/d` is a
rational square, the existing GMP integer square-root operation detects that
fact exactly and puts both coordinates into one quadratic field. Otherwise the
four basis elements are linearly independent over the rationals; all four
coefficients must vanish. No numerical residual or smallness threshold decides
that equality. The same shared-field conversion strengthens existing exact
comparison and arc cross products when radicands differ by a rational square.

The optional exact path preserves the native resource limits. Exceeding that
backend's coefficient budget falls back to the existing numerical path rather
than tightening its previously supported coefficient range. Genuine backend
failures and cancellation still propagate. Numerical projection still refuses
unrepresentable coefficient ratios; generic numerical results retain their
existing convergence and non-completeness notes.

## Verification completed before the coordinating Swift build

`python3 script/test_polynomial_real_root_count.py` compiles the actual new C++
source against the installed native dependencies and calls that C ABI. On local
Linux x86_64 it passed **28/28**: 13 fixed exact counts, including the two opposite
near-tangency outcomes, plus 15 argument/domain/resource checks. Those checks
include zero polynomials, repeated factors, null pointers, embedded NUL, and
degree/byte/individual-bit/aggregate-bit limits. The bridge's loaded FLINT, GMP
and MPFR symbol origins are identified with `dladdr` and must equal the requested
installation; input library and source hashes remain unchanged across the run.
The complete receipt is `Evidence/PolynomialRealRootCount-Linux-Results.json`.
This run also succeeded with `GIT_TEST_ASSUME_DIFFERENT_OWNER=1`, using the shared
strict per-command repository trust helper to record the real source SHA.

The fixed mathematical references use elementary identities, exact signs, and
150-digit development-only Python Decimal square roots. Expected answers never
enter the product requests. No existing numerical tolerance was loosened.
One existing `ConicPrecision.json` case keeps its original ID and input but now
expects its four actual intersections: subtracting the circle from
`conic(1+1e-30,1e-30,1,0,0,-1)` yields `10^-30*x*(x+y)=0`. Its previous Build 58
rejection is preserved in the probe receipt. The direct projection API still
refuses those unrepresentable ratios, and its test continues to require that.

The new Swift tests, direct geometry API and CLI/MCP expectations have **not yet
been compiled or run against this new source by this checkpoint's author**.
The coordinating root owns the single Swift build and subsequent same-source
receipts. The commands for that step are:

```sh
swift test --filter 'FactoredConicIntersection|ConicPrecisionOperation|Conic|ElementaryIntersection|Arc'
swift build --product axiom
swift build --product axiom-mcp
python3 script/test_factored_conic_reference.py --binary-dir .build/debug
python3 script/test_conic_precision_reference.py --binary-dir .build/debug
python3 script/test_arc_intersections_reference.py --binary-dir .build/debug
python3 script/test_exact_geometry_reference.py --binary-dir .build/debug
python3 script/test_polynomial_real_root_count.py
```

Root must also run the normal required dependency checks and full suite. Native
Mac, packaged/relocated helpers, UI and physical acceptance remain separate.
No Darwin result is inferred from the Linux C tests.

## Remaining boundary

`conic(5,-6,5,0,0,-8+6e-20)` with the unit circle has four real intersections,
but its coordinate resultant is irreducible over QQ. The mature Sturm count is
positive; this implementation does not isolate its quartic coordinates. The
fixed reference explicitly retains the unresolved-precision diagnostic for that
case. General algebraic coordinates, arbitrary rotated parameterizations that
need transcendental coefficients, numerical completeness and native geometry
interaction remain unfinished parts of the original full goal.

## Coordinating integration result

The coordinating branch integrated this implementation at `1f5a551df6899da101f733fd5c32c40804cdddb0`. Actual Linux verification passed **70 targeted XCTest methods**, **CLI/MCP 25/25 new conic cases**, the existing **29/29 conic cases**, **24 arc cases and 14 returned-document checks**, **21 exact geometry cases**, and **28/28 native Sturm ABI checks**. See `Evidence/Build60-Conic-Results.json` and its unchanged raw archive.

The first targeted run recorded one XCTest helper failure: the required collision error was thrown inside `XCTUnwrap` before the outer `XCTAssertThrowsError` could inspect it. Moving the same product evaluation before the unwrap preserved the input and required error assertion; the subsequent actual 70-test run passed. The initial result is retained. Full integrated Build60, Darwin, native UI and physical acceptance remain pending.
