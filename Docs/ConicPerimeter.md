# Ellipse and bounded-conic perimeter

## Scope and immutable baseline

The isolated branch starts from `7e5d5de170e7d8e96d9f226b215a5476473f23cb`,
which preserves the completed conic-area implementation and all its original
failed and successful records. This change addresses the existing GEO-006 conics
and GEO-021 perimeter requirements; it does not mark either accepted.

Before changing product code, this checkpoint freezes 34 actual CLI/MCP requests
and 16 shared/document/automation XCTest methods. The first actual result is
pending. The original 36 conic-area requests, 152 planar geometry requests,
24 arc requests with 14 document round trips, 25 area/scientific XCTest methods
and 15 area C ABI controls run independently. A failure does not prevent the
other diagnostics or original-byte capture.

The specific original input is `perimeter(ellipse((0,0),2,1))`, with independent
perimeter 9.688448220547676198428503196391829... before binary64 projection.
Zero rotation exercises a second representation:
`perimeter(rotate(ellipse((0,0),2,1),(0,0),0))`. Direct
`GeometryMeasurements.length`, saved/reopened GeometryDocument, the workspace
property and numeric measure operation exercise their actual shared adapters.

The current source routes ellipse/general-conic perimeter to the polygon check;
this is a source finding until the baseline runner records its real failure.
Desmos's current public Supported Functions page lists perimeter for polygons,
not ellipses. This extension is therefore described as Axiom's own original
conic/measurement scope, not as a fabricated public Desmos ellipse contract.

## Independent reference

The reference keeps rational input and stored binary64 coefficient ratios
explicit. It solves the exact 2x2 center equations, obtains the positive
normalized quadratic's inverse trace and determinant, and uses the standard
AGM formula for complete elliptic E at 220 and 300 decimal digits.
Both final binary64 projections must agree. Every product success has a
zero-ULP comparison and remains approximate; no product result supplies a
reference value. Three moderate ratios independently cross-check the AGM
against the complete-E binomial series. Empty, point, hyperbolic, parabolic
and line loci are distinct from a nonzero finite perimeter's range failure.

The actual `.real` coefficient contract is explicit: a separate request constructs
all six conic coefficients through the existing binary64 constructor path, checks
their exact IEEE bits/types, then measures that polynomial. It does not infer a
coefficient from the measured length or assume a scale for a transformed conic.

Parallel commit `e295924ce906c6a009cf00039463c8396dc9bf62` changes only the
native transform's ordinary projection to try a common exact ratio scale before
falling back to arbitrary finite coefficients. Its exact -3 dilation can return
[1,0,4,0,0,-36]; those ratios differ from explicitly rounded [1/36,0,1/9,0,0,-1].
That change and `feaca9d7f7974adc7a34dd9bb7379c6d89f31378` were read before
freezing this suite. This branch still uses the immutable 7e5d5de product baseline;
it does not merge parallel release policies or reinterpret any previous area
receipt. The new perimeter inputs avoid the changing ordinary-scale assumption.
Missing exact conic-source provenance remains separate from these measurements.

## Mature native implementation candidate

The locked FLINT 3.6.0 `acb_elliptic.h` actually declares
`acb_elliptic_rg`, the Carlson symmetric integral of the second kind.
For positive semiaxes, the whole perimeter is `8*RG(0,b*b,a*a)`.
A native implementation can keep the squared axes in Arb without first
projecting a semiaxis or `1-b*b/(a*a)` to binary64. This avoids a premature
zero complement or overflow/underflow. The existing native scalar ABI's
128..32768-bit enclosure and MPFR final-projection contract can be reused.
This checkpoint does not yet change product code.

Sources read:

- https://help.desmos.com/hc/en-us/articles/212235786-Supported-Functions
- https://github.com/flintlib/flint/blob/v3.6.0/src/acb_elliptic.h
- https://github.com/flintlib/flint/blob/v3.6.0/src/acb_elliptic/rg.c
- https://github.com/flintlib/flint/blob/v3.6.0/doc/source/acb_elliptic.rst
- https://dlmf.nist.gov/19.8#E6
- https://dlmf.nist.gov/19.25#E1

No extra dependency, Python product runtime, new Mac job, version, public
registry, coverage acceptance, or release-policy change is included.

## Actual baseline: 2d2184f

[Run 52993902917](https://github.com/airanluo-dot/Axiom/actions/runs/52993902917)
completed with failure on Linux x86_64 / Swift 6.2.4. The actual checkout and the
7e5d5de base have the same Sources tree,
`f8e2050429f8ecdd5a8f79397fa9a85d408cdca0`.

The original XML contains **41 unique XCTest methods, 13 failure elements,
0 errors and 0 skips**. The 25 existing area/scientific methods all passed;
13 of the 16 new perimeter methods failed. The full stdout contains
33 raw failure diagnostics; that count is not a method count.
Both actual machine interfaces passed **9/34 requests**, failing the same
25 requests with no verifier-level issues. Direct ellipse, identity-rotated
conic and saved document property/measure all really returned
`domain_error: A planar polygon or triangle is required`.
Direct native GeometryMeasurements.length rejected the ellipse/quadratic as
unsupported. These are observed failures, not solely source inspection.

All 29 independent reference controls passed. The original area native ABI
15/15, area CLI/MCP 36/36, planar CLI/MCP 152/152 and circular arc 24 requests
plus 14 returned-document round trips passed. The dependency cache explicitly
missed and the locked dependencies were built and checked.

[Before/Summary.json](Evidence/ConicPerimeter/Before/Summary.json) preserves
the complete job log, exact original XML/JSON bytes and SHA256 values, checkout
identity and the original artifact metadata. The absent new NativeResults.json
is recorded as missing: no perimeter native implementation was run yet.
No existing reference, tolerance, requirement, product version or native result
has been changed to obtain this baseline.

## Targeted shared implementation

The candidate adds `GeometryMath.ellipsePerimeter` and routes only explicit
ellipses and general quadratics from the existing perimeter/length property
and native GeometryMeasurements.length adapter. Existing circle, arc, polygon,
segment and vector behavior stays on its original path.

For a general quadratic, GMP-backed Rational arithmetic proves delta=4AC-B²>0
and the nonempty, nonpoint definite locus from H=delta*F+BDE-AE²-CD².
With s=H/delta, the sum and product of squared semiaxes are
T=-4s(A+C)/delta and P=4s²/delta. A common nonzero equation scale does not change
either invariant. Stored .real coefficients are lifted to their actual rational
IEEE values; the returned perimeter remains .real.

The existing `axiom_scientific_binary64` ABI accepts an internal
`ellipse_perimeter` operation with rational T and P. It computes the exact
discriminant T²-4P, then Arb values L=(T+sqrt(T²-4P))/2 and S=P/L. This avoids
subtracting nearly equal roots. Locked FLINT 3.6.0 evaluates 8*RG(0,S,L);
the unchanged two-directed-MPFR-bound rule projects only the whole perimeter.
It never forms a binary64 semiaxis or an elliptic parameter prematurely rounded
to one. The input domain is positive real, so no complex branch choice is made.

The prior conic-area implementation and its 36-request fixture are byte-for-byte
unchanged. The 34 perimeter requests, 16 XCTest methods and 29 independent
reference controls are unchanged from the real failing checkpoint. A dedicated
native checker adds 23 actual calls/input/MPFR-state controls and records the
loaded acb_elliptic_rg/Arb/MPFR/GMP image paths and hashes. The existing area ABI
15 checks still run independently.

Resource bounds remain the existing 100000-digit exact scalar guard, 200002-byte
C rational inputs and 128..32768-bit enclosure precision. Genuine underflow of a
nonzero final perimeter and overflow are resource errors; insufficient enclosure
is nonconvergence, not a guessed finite number. Empty, point and unbounded conics
are domain errors; zero-radius circle keeps its existing zero-length semantics.

The pre-submit parallel cloud head was 689b6c5afc13f5f33b0f8ce58c082cc0ab438e44.
All five existing product files changed here had exactly the same blobs as the
7e5d5de baseline, and no ConicPerimeter.swift existed there. The separate new
GeometryDocument common-ratio transform is not overwritten by this branch.

The product candidate has not yet produced after-test results at this checkpoint.
Mac, UI, complete conic construction/intersection and all release acceptance
remain pending.

Reproduction:

```sh
python3 script/build_native_math.py --check
python3 script/verify_swiftmath.py
python3 script/test_conic_perimeter_reference.py --self-test
python3 script/test_conic_perimeter_native.py
swift test --parallel --filter 'ConicPerimeterTests|ConicPerimeterDocumentTests|ConicPerimeterOperationTests|ConicAreaTests|ConicAreaDocumentTests|ConicAreaOperationTests|ScientificFunctionTests'
swift build --product axiom
swift build --product axiom-mcp
python3 script/test_conic_perimeter_reference.py
python3 script/test_conic_area_reference.py
python3 script/test_planar_geometry_reference.py
python3 script/test_arc_intersections_reference.py
```
