# Closed arcs and shared elementary intersections

## Status and evidence

This module continues the existing elementary intersection implementation. It
adds closed circular arcs to that implementation; it does not introduce a new
geometry engine or a separate UI/agent solver. The subsequently completed native Build 72 ran 27 named arc methods across
ArcSourceTests, ArcIntersectionTests and ArcGeometryOperationTests successfully
on clean source a9ec8d0. The actual native arc, planar-geometry and complex
hyperbolic reference scripts also returned zero. Exact method identities,
original XML hashes and the actual source are in
[ModuleMethodReadback.json](Evidence/NativeBuild72-a9ec8d0/ModuleMethodReadback.json).
These source-specific checks cover closed endpoints, support overlap, tangency,
range/topology, document reopening and transformations; they do not establish
full geometry or physical acceptance. That whole native job still failed in
other protocol and Finder steps. Build 76 has not executed, and no older result
is attributed to it.

The clean retained **Build 55** main executable was rechecked at the start of
this continuation. It still returned an empty list for the closed start endpoint
and an unsupported-operation error for the arc and the line `x=0`. The actual
version output, requests, stdout/stderr, exit status, source commit and binary
SHA-256 are retained in `Docs/Evidence/ArcIntersections-Build55-Before.json`.

The recorded **Build 52** executable returned an empty list for each endpoint
of `arcCenter((0,0),(1,0),(0,1),true)` when intersected with that endpoint. It
reported an unsupported operation for an arc and a line. The unmodified raw
responses, executable version/hash, source identity and request times are in
`Docs/Evidence/ArcIntersections-Build52-Before.json`, copied byte-for-byte from
the original development receipt (SHA-256
`d6038dd38eec581bf067bf4dbe11c3a837ad4a2586e6f142d7a66e0f6e3143d8`). That old
executable is evidence of the defects, not evidence for the new implementation.

## Mathematical data and compatibility

`MathGeometryObject.arcSource` and native `GeometryArc.source` are optional.
Values written before this addition continue to decode as raw-radian arcs.
New source-backed constructions retain one of these actual definitions:

| Source | Retained definition | Boundary meaning |
| --- | --- | --- |
| `arcCenter(C,P,Q,ccw)` | Original center and endpoint coordinates, orientation | Closed path from P to Q in the requested direction; identical endpoints give a singleton |
| `arc(P,M,Q)` | All three original points | The closed arc from P to Q through M; the exact orientation of the triple selects its direction |
| `arcAffine(A,M,T[,inputExact])` | Original arc, nonsingular similarity matrix and translation | Image of the original path, including reflection of its direction |
| `arcRadians(C,r,a,s)` or legacy JSON | Actual radius, starting angle and signed sweep | Closed path for the supplied radian values; no inferred symbolic endpoints |

The centered construction requires equal **exact squared distances**. Stored
binary64 coordinates are converted to their actual rational values for this
test; an absolute tolerance cannot accept endpoints on different circles.
The through-three-points construction reuses the existing rational
circumcenter formula before any radius is rounded. Its retained `radiusSquared`
is used directly by the intersection predicates.

An affine arc image requires equal squared column lengths, zero column dot
product and nonzero scale, all checked with the supplied rational values.
Translations, dilations and reflections keep the exact intermediate matrix
already computed by the shared transformation code. Native document reflection
derives that matrix from the actual stored line coefficients. An arbitrary
matrix that is only approximately a similarity is rejected for an arc because
its exact image would be an ellipse. Other geometric object paths are unchanged.
Native arc transformation enters this exact check before the old unscaled
binary64 validation. This avoids rejecting true similarities whose individual
column products overflow, and avoids accepting nonorthogonal columns whose
products underflow. The regression uses columns `(3q,4q),(-4q,3q)` with
`q=2^900` and `q=2^-900`, original radius `1/q`, and exact expected image radius
5/start point `(3,4)`. Equal-length nonorthogonal columns `(5q,0),(3q,4q)` must
be rejected. No general non-arc transform algorithm was changed.

The optional `inputExact` argument defaults to `true`. It can only lower an
image's exact-input classification: the base arc, matrix and translation must
also be exact for the image to be marked exact. This retains approximate-input
provenance when exact accumulation is needed to avoid introducing a shear.
It never authorizes a false support or an invalid matrix.

Every decoded source is validated and consumed. Cached center/radius data must
match the derived support. Drawing angles are recomputed from the source,
rather than trusted as an alternative definition of its boundaries. They are
still ordinary binary64 rendering values, so source-backed mathematical
endpoints do not depend on a platform `atan2` last bit. Native arc fields are
immutable after validation. Legacy field names and layouts remain readable.

`constructor` exposes editable source arguments. JSON and the existing
`WorkspaceActions.literal` serializer preserve nested sources, real-vs-exact
inputs and affine provenance. Saved arc constructors and their affine matrix
arguments explicitly select builtins, so user functions named `arc`,
`arcCenter`, `arcAffine` or `matrix` remain legal without intercepting a saved
arc's reconstruction. `description` remains a human-readable display;
callers serializing a typed value must use its constructor arguments or the
existing typed serializer, as documented by `MathGeometryObject`.

## Intersection classification

The shared elementary helper now handles an arc paired with a point, line,
segment, ray, circle or another arc. It first uses the existing rational
line/circle and circle/circle formulas. The candidates remain rational or
quadratic algebraic numbers until arc membership has been determined. Segment
and ray parameter bounds remain exact and closed.

Endpoint-defined arcs use the standard cyclic direction order: a half-plane
test followed by the exact sign of the two-dimensional cross product. These
tests operate on the retained endpoint vectors and unrounded candidate
coordinates. They do not compare approximate `atan2` values or merge nearby
directions. Rational outputs retain exact coordinates in the typed API, even
when distinct rationals share one binary64 display coordinate.

Raw-radian endpoints use the existing directed MPFR-backed real evaluator for
trigonometric values and sign decisions. Their actual rational radian inputs
are retained under affine images. In particular, `Double.pi / 2` lies below
the mathematical quarter-turn, and `2 * Double.pi` lies below one full turn;
neither value is upgraded to a symbolic multiple of pi. A raw sweep whose
absolute value is at least the mathematical `2*pi` covers the full supporting
circle. Additional turns do not duplicate point intersections.

Coincident supporting circles receive explicit set classification:

| Intersection of the two closed paths | Result |
| --- | --- |
| Disjoint paths | Empty point list |
| One common endpoint, or a contained singleton arc | One point |
| Complementary proper arcs | The two common endpoints |
| Positive-length common subarc | Existing `GeometryError.nonUniqueIntersection` |
| Full supporting circle and a proper/full arc | Existing non-unique error |
| Any zero-radius arc | Its center is handled as a point |

Positive overlap is established from exact/certified boundary order, including
shared starts or ends and strict endpoint containment. It is not inferred from
a small distance or from samples. An uncertain comparison, cancellation,
resource limit or failed coordinate projection aborts the **whole operation**.
No accepted subset is returned as if it were a complete intersection set.

Final binary64 coordinates use the existing GMP/MPFR correctly rounded
projection. Nonzero values outside the available range, and two distinct
intersections that would collapse into the same output point, produce explicit
errors. The typed API can preserve distinct rational output coordinates that
the native drawing API cannot represent separately.

## Gliders, length and rendering

Typed arc gliders use the same validated descriptor. Fractions zero and one
return the original closed endpoints directly for endpoint-defined arcs.
Interior points use the shared directed-precision evaluator. Source-backed
length uses the retained squared radius and oriented sweep; full raw sweeps
retain their multiplicity for length even though their point set is a circle.
Raw `arcRadians` length retains its existing scalar behavior.

The half-way point of an endpoint-defined arc uses the ordinary angle-bisector
construction before projection: normalize `u+v`, reverse it for a long arc,
or rotate one endpoint by a quarter-turn for antipodal endpoints. Rational
square-root checks preserve proven zero/rational coordinates. This addresses a
static review finding: independently evaluating `cos(pi/4)-sin(pi/4)` cannot
certify zero merely because both intervals overlap. The new midpoint regression
is still awaiting the coordinated executable run; it is not recorded as an
observed Build 52 failure. Other interior fractions remain subject to the
shared precision engine's ability to certify a coordinate, and may report
non-convergence for an exact cancellation it cannot prove. They do not use a
near-zero threshold to invent a coordinate.

Native drawing uses the cached binary64 angles and radius. Its public
`GeometryArc.length` remains a binary64 rendering measurement. Its endpoint
samples use the stored closed endpoints where available. Drawing is not used
to decide intersection membership. A nonzero coordinate or radius outside
native drawing range is reported rather than silently turned into zero.

## Limits and verification

The existing elementary input bound of 4096 decimal bytes per integer also
applies to arc source coordinates and raw angles. Source images allow at most
32 construction levels. Directed comparisons use the established precision
budget of `MathEngine.highPrecisionBinary64`, and propagate its uncertainty or
resource diagnostics. No additional factor search or external process is used.

Arc/ellipse, arc/hyperbola, arc/parabola and general arc/conic intersections
remain explicitly unsupported by this module. Existing requirements remain in
the coverage matrix. Adding the elementary arc pairs is not full geometry
acceptance and does not change release gates.

Focused regressions are in `ArcSourceTests`, `ArcIntersectionTests` and
`ArcGeometryOperationTests`. They cover closed endpoints, squared-radius
preservation, clockwise/long arcs, very small and large scales, coincident arc
classification, raw binary64 bounds on both sides of a quarter/full turn,
multiple turns, original argument domains, user overrides, cancellation,
source budgets, native document reflection, JSON and workspace reopening.
The former unsupported arc-line regression in `ElementaryIntersectionTests`
now keeps its original input and checks the actual bounded arc result; an
arc/conic assertion retains the explicit remaining limitation.

The parent integration runner can use:

```sh
swift test --jobs 2 --filter 'ArcSourceTests|ArcIntersectionTests|ArcGeometryOperationTests|ElementaryIntersectionTests|ElementaryGeometryOperationTests|GeometryTests|GeometryBindingTests|GeometryProjectionTests|GeometryProjectionOperationTests'
```

The complete shared suite and actual CLI/MCP requests must follow before
recording these changes as verified. This document deliberately records no
untested pass count.

The fixed `Docs/ValidationCases/ArcIntersections.json` contains 24 independent
analytic cases. `script/test_arc_intersections_reference.py` uses the existing
executables and never builds Swift. It preserves both raw protocol transcripts,
checks errors, exact/real metadata and protocol agreement, then submits each
protocol's actual returned action documents for 14 further evaluation requests.
The action documents keep same-named user functions to test builtin binding
across editable source round trips. Expected values are never sent to the
engine. Run it after the coordinated build:

```sh
python3 script/test_arc_intersections_reference.py --skip-build
```

The actual receipt is written to `artifacts/arc-intersections/ReferenceResults.json`
with source, fixture and executable hashes, versions, raw responses and times.
Only Python syntax/import, fixture structure, the two inline documents against
the existing JSON Schema, and unchanged historical receipt bytes were checked
while preparing these files. The new executable reference run is still pending.

## Existing technology reused

The implementation reuses Axiom's linked GMP rational operations, existing
quadratic intersection formulas, exact square-root check and directed MPFR
evaluation/projection. MPFR's specified rounding modes and transcendental
operations are documented in the [MPFR manual](https://www.mpfr.org/mpfr-current/mpfr.html).
No additional third-party code was copied or added.

CGAL's circular kernel was considered in the earlier review. Its
[arc constructor semantics](https://doc.cgal.org/6.1.3/Circular_kernel_2/classCGAL_1_1Circular__arc__2.html)
and [package license](https://doc.cgal.org/6.1.3/Circular_kernel_2/group__PkgCircularKernel2Ref.html)
do not make it a drop-in replacement for Axiom's existing zero-sweep and
through-middle-point contracts. The new implementation therefore extends the
already linked native arithmetic and existing elementary geometry path.
