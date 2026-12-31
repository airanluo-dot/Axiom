# Ellipse and bounded-conic perimeter

## Scope and immutable baseline

The isolated branch starts from `7e5d5de170e7d8e96d9f226b215a5476473f23cb`,
which preserves the completed conic-area implementation and all its original
failed and successful records. This change addresses the existing GEO-006 conics
and GEO-021 perimeter requirements; it does not mark either accepted.

Before changing product code, commit `2d2184f` froze 34 actual CLI/MCP requests
and 16 shared/document/automation XCTest methods. The original failure and
successful repair are both preserved below. The original 36 conic-area requests, 152 planar geometry requests,
24 arc requests with 14 document round trips, 25 area/scientific XCTest methods
and 15 area C ABI controls run independently. A failure does not prevent the
other diagnostics or original-byte capture.

The specific original input is `perimeter(ellipse((0,0),2,1))`, with independent
perimeter 9.688448220547676198428503196391829... before binary64 projection.
Zero rotation exercises a second representation:
`perimeter(rotate(ellipse((0,0),2,1),(0,0),0))`. Direct
`GeometryMeasurements.length`, saved/reopened GeometryDocument, the workspace
property and numeric measure operation exercise their actual shared adapters.

The pre-repair source routed ellipse/general-conic perimeter to the polygon check;
the original baseline below records that real failure.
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

## Mature native implementation selection

The locked FLINT 3.6.0 `acb_elliptic.h` actually declares
`acb_elliptic_rg`, the Carlson symmetric integral of the second kind.
For positive semiaxes, the whole perimeter is `8*RG(0,b*b,a*a)`.
The implementation keeps the squared axes in Arb without first
projecting a semiaxis or `1-b*b/(a*a)` to binary64. This avoids a premature
zero complement or overflow/underflow. The existing native scalar ABI's
128..32768-bit enclosure and MPFR final-projection contract is reused.
The failing baseline was committed before any product implementation.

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

The repair adds `GeometryMath.ellipsePerimeter` and routes only explicit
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

The product source `93ffc8163b549b7149dc53ca7fd0c680e4d9605a` passed the
focused Linux checks documented below. Mac, UI, complete conic
construction/intersection and all release acceptance remain pending.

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

## Actual repair verification: 93ffc816

[Run 52995632703](https://github.com/airanluo-dot/Axiom/actions/runs/52995632703),
job `164088886758`, completed successfully on Linux x86_64 / Swift 6.2.4.
The actual product Sources tree is
`a6fa779735b313292110e57e80d7b9c90b603315`; its recorded fingerprint is
`b886182ddc60dbe4b7ae0cfc18ea9706c26167dfdd955a2e9966e7acffde7c99`.
The dependency cache actually hit its exact locked key and the native dependency
and SwiftMath checks passed. Cache-save was skipped because the restore hit;
this is not a skipped mathematical test.

| Actual check | Result |
| --- | --- |
| Original 41 unique XCTest identities | 41 passed, 0 failures/errors/skips; 16 perimeter plus 25 existing area/scientific methods |
| Frozen perimeter CLI / MCP requests | 34/34 each |
| Independent Fraction/Decimal reference controls | 29/29 |
| Actual Scientific.cpp perimeter ABI / input bounds / MPFR state | 23/23 |
| Existing area ABI | 15/15 |
| Unchanged area CLI / MCP requests | 36/36 each |
| Existing planar geometry CLI / MCP requests | 152/152 each |
| Existing arc requests | 24/24 each interface |
| Existing arc returned-document round trips | 14/14 each interface |

No test method was removed or renamed between the original failure and this
success. The three new test files, 34-request fixture and independent reference
checker are byte-for-byte identical to the failing checkpoint. All 318 preexisting
test files are unchanged; this statement concerns source preservation, not a claim
that all 318 files were executed in the focused run. The 17 protected source,
requirement, coverage, version, dependency and release/full-CI files listed in
[After/SourceScope.json](Evidence/ConicPerimeter/After/SourceScope.json) are unchanged.

The original direct ellipse now returns approximate binary64
`0x1.3607c49007bbbp+3` (9.688448220547675), the independently rounded value.
The direct C ABI's thin positive ellipse, extreme anisotropy, finite-large and
rescued-subnormal cases all match their independent reference bits. Genuine
nonzero underflow and overflow return resource status 3; the zero output storage
of that failed C call is never exposed as a successful zero perimeter.
Existing MPFR flags were 16 before and 16 after the actual successful call.
Loaded symbols resolve to the locked native prefix: `acb_elliptic_rg`,
`arb_sqrt`, and `arb_get_interval_mpfr` to FLINT, `mpfr_get_d` to MPFR,
and `__gmpq_canonicalize` to GMP. Original image paths and hashes are in
[After/NativeResults.json](Evidence/ConicPerimeter/After/NativeResults.json).

[After/Summary.json](Evidence/ConicPerimeter/After/Summary.json) records the
complete original job log (2,650,031 bytes, SHA256
`838288ea807538f9a55eb41ff9474f1e67a5a0a9eb13fb9428610ff9a287e686`),
the raw after-test XML (6,381 bytes, SHA256
`db259b27151c96bd2ce012ff7742a33a9a75ad3ce34e0312936d02a2f9066fd6`),
every original JSON member's byte count/hash, and API artifact metadata.
All available result bytes were recovered from complete numbered base64
envelopes and verified before this evidence commit. Artifact 18342229267 has
API-reported size 214,802 bytes and digest
`bec4c0068865a3fe5ec032e4eff15484072a6e6174b68131d3af6291b58f010b`;
a second ZIP download was not needed and is not claimed.

The independent integration still needs the separate `e295924` transformed-conic
projection change exercised in the combined source. This branch does not overwrite
GeometryDocument or revise earlier area results. A second agent read the native
formula and the fixed FLINT 3.6.0 implementation without reporting a concrete
blocker; that read-only review is not counted as execution.

## Unified batch registration

The main integrator owns the public reference registry and full verification
workflow. Add `test_conic_perimeter_reference.py` to
`script/run_reference_checks.py`'s suite list. Its normal invocation uses actual
built CLI/MCP helpers and the fixed **34 requests per interface**, writing
`artifacts/conic-perimeter/ReferenceResults.json`.
`python3 script/test_conic_perimeter_reference.py --self-test` runs the separate
**29 independent reference controls**, with no product execution.

Run `python3 script/test_conic_perimeter_native.py` in both the existing Linux and
native Mac batches after locked native dependencies are prepared. It writes
`artifacts/conic-perimeter/NativeResults.json` for **23 actual ABI/input/state
checks** and records its real compiled library and linked images. Keep the original
area native checker and all unrelated reference suites. The full Swift test job
will discover the 16 added XCTest methods normally.

No new Mac run, release tag, installable release, scope reduction or acceptance
claim was made for this focused repair.

## Named rotations of explicit ellipses

[Focused checks and original failures](Evidence/EllipseRotation78/Readback.json)
show why an isometry should retain the axes. Rotating an ellipse by 0.5 radians
and expanding its equation forced a coefficient projection before measurement.
At extreme scales, that projection could fail even though the final length fit
in binary64. With ordinary axes, 12 of the additional 80 direct and rotated
measurements shifted by one ULP.

The expression engine and document construction now rotate the center with
the existing rational affine image and compose the axis direction as a
directed angle. A change of direction leaves the two lengths and their order
intact. This does not infer a rotation from an arbitrary matrix or change
the interpretation of a stored quadratic. The identity case, original
quadratic controls and explicitly rounded coefficients remain covered.
