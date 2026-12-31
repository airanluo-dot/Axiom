# Elementary geometry intersections

The Build 51 executable audit in `artifacts/build51-scope/geometry.json`
(preserved unchanged in `Evidence/Build51-Scope-Audit.zip`)
recorded 30 actual CLI requests against source
`0f16e659933d2e6166da05b06938b9e87391134c`, binary SHA256
`d14a3080d9ed4cb67ffa92fbaade7fec34fec7ee454d0d98c1bfeb6913ff7753`.
It exercised representative operations for all 33 geometry rows whose
automated verification was `not_run`. Twenty-four cases matched independent
elementary references; six exposed a mathematical error or an explicit
capacity gap. This bounded audit is not acceptance of the full geometry
requirements or native interaction.

## Recorded errors and correction

The old line/circle intersection path compared a squared length with
`1e-10 * max(1, radius²)`. A diameter of a circle of radius `1e-6` returned an
empty list; radius `1e-12` returned the center as an alleged intersection;
radius `1e200` lost both intersections after an intermediate square overflowed.
Two circles of radius `5e-6` with centers `(0,0)` and `(6e-6,0)` also lost their
two analytically known intersections `(3e-6, ±4e-6)`.

The same numerical path treated sufficiently small nonzero line determinants
as zero. Segments `(0,0)—(1,0)` and `(0,-1e-12)—(1,1e-12)` incorrectly reported
infinitely many intersections. Their unique intersection is `(1/2,0)`.

The correction shares one elementary intersection implementation for points,
lines, closed segments, rays, and circles. Existing GMP-backed `Rational`
operations determine determinants, discriminant signs, equality, and parameter
interval membership. Collinear paths intersect their exact parameter intervals,
distinguishing a positive-length overlap, one shared endpoint, and a gap.
Zero-radius circles and zero-length segments are singleton points. Coincident
nonzero circles retain the explicit infinite-intersection error.

The formulas are the standard substitution of a parametric line into a circle
and subtraction of two circle equations. They do not introduce a factor search
or a new iterative solver. Perfect rational square roots use the existing GMP
integer square root. Irrational coordinates use the existing MPFR-backed
binary64 projection, including its outward bounds and precision budget. Domain
membership is decided before coordinate rounding; a rounded point cannot move
a true intersection across a segment or ray endpoint.

## Exact sources and numerical coordinates

The automation adapter invokes this shared path before converting typed
mathematical geometry to numerical render values. This is necessary even for
ordinary inputs: the line `3x+4y-5=0` is exactly tangent to the unit circle,
whereas independently rounded coefficients `(0.6,0.8,-1)` no longer preserve
the exact `3²+4²=5²` relation. Original exact input values and rational output
coordinates remain exact. Binary64 input is treated as its actual represented
rational value and is never relabeled as exact source data.

Direct `GeometryOperations.intersections` calls on numerical `GeometryValue`
objects operate on their actual stored coefficients and coordinates. They do
not reconstruct exact source data that has already been rounded away. These
calls return binary64 coordinates, so distinct mathematical points that project
to an indistinguishable pair cause an explicit representation error. Typed
rational points can remain distinct even when their binary64 displays coincide.
Nonzero coordinate underflow, overflow, and unresolved precision budgets remain
errors; they cannot silently become an empty or incomplete list.

The existing `tolerance` argument remains validated and continues to apply to
the numerical conic backend. It does not change exact elementary topology.
Input rational integers are limited to the established native conversion bound
of 4096 decimal bytes; cancellation and the shared evaluator's precision limits
are propagated.

## Remaining scope and validation status

Arc/line intersections remain explicitly unsupported. `GeometryArc` currently
stores a center, radius, start angle, and sweep angle, but there is no shared
closed-arc membership predicate to reuse. Implementing that capacity must
handle signed sweeps, angle wrapping, endpoints, zero/full sweeps, and coincident
supporting circles whose arcs can share an endpoint or an interval. Returning
all supporting-circle intersections would not complete arc intersections.

General conic intersections, constraints, and their existing numerical evidence
contracts are unchanged. The new focused tests cover analytic diameter and
3–4–5 constructions across scales, exact tangency versus adjacent binary64
inputs, near-parallel segments, collinear and ray domains, irrational endpoint
membership, original exact coefficients, representation limits, and cancellation.
They passed the root-controlled shared run reported below. Source inspection
and shared tests do not establish macOS or physical execution.

Focused verification command, after the locked native libraries are available:

```sh
swift test --jobs 2 --filter 'ElementaryIntersectionTests|ElementaryGeometryOperationTests|GeometryTests|ConicIntersectionTests|GeometryBindingTests'
```

Build52 actual shared verification passed 826 XCTest and 58 Swift Testing,
including all new elementary and projection regressions. All 21 independent
geometry/ordering cases passed through real CLI and MCP. The actual source
fingerprint, binaries, complete raw requests/responses and original failure
receipts are indexed by `Evidence/Build52-ReferenceResults.json`. Native
geometry rendering, gestures, constraints and full feature acceptance remain
separate requirements; the arc gap above is unchanged.
