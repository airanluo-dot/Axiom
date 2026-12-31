# Centered affine final projection

This independent checkpoint extends GEO-005 and GEO-032 without changing the
358 original requirements or claiming native UI / physical acceptance.

## Unchanged-product baseline

Base: `0db7e9fb33459536316d4bfac8832db8e9a983ea`.
Branch: `codex/centered-affine-range-20261231`.

The first commit adds only fixed test inputs, independent reference checks,
this record and an Ubuntu focused workflow. Product source files are unchanged.
The completed run is [52978813563](https://github.com/airanluo-dot/Axiom/actions/runs/52978813563).
Its raw result bundle is preserved in `Docs/Evidence/CenteredAffine-Before/`.
The exact `Sources` tree is `4109dd9e5537f205ab44abfff255cb23f5451e7b`, identical
to strict 0db. Swift 6.2.4 on Linux executed 156 selected XCTest methods: nine
failed, zero XML errors or skips. Three failures belong to the shared evaluator
and six to the direct document API. CLI and MCP each passed 7/12; both original
circle inputs, negative scale and both stored requests failed with an explicit
range diagnostic. The direct subnormal center instead became zero, and two
required final underflow diagnostics were absent. The 14 conic-transform,
152 planar and 24 arc controls passed. The native cache actually missed; native
dependency verification and SwiftMath verification completed successfully.

Two original shared-interface inputs are frozen in
`Docs/ValidationCases/CenteredAffineRange.json`:

- `dilate(circle((real(complex(2^1023,0)),0),1),(real(complex(2^1023,0)),0),3)`
- `dilate(circle((real(complex(2^(-1074),0)),0),1),(real(complex(2^(-1074),0)),0),1/2)`

Both centers must remain the original nonzero binary64 value. The final radii
are 3 and 1/2. In the shared source, the affine translation is projected before
the final center is evaluated. The first translation is -2^1024, the second
2^-1075; neither intermediate value is representable as finite nonzero
binary64, although the final circles are representable.

The direct `GeometryDocument.evaluate` API has a separate Double construction
path. Its original failures must be distinguished from the shared evaluator:
one may reject an overflowing intermediate translation while another may
silently round an intermediate offset/coordinate to zero. This is not a native
UI execution result.

The fixed suite contains 12 actual requests per CLI/MCP, eight shared-math
XCTest methods and six direct-document/geometry methods. It includes exact
input and existing point controls, a negative scale, final center/radius range
errors, and stored-double document requests. An independent Fraction oracle
forms the complete result before converting once to binary64. It does not
accept zero in place of a nonzero unrepresentable result.

Commands, after checking dependencies and building the two actual helpers:

```sh
python3 script/build_native_math.py --check
python3 script/verify_swiftmath.py
swift test --parallel --filter 'CenteredDilationRangeTests|CenteredDilationDocumentRangeTests|ConicTransformRangeTests|GeometryTests|ArcGeometryOperationTests' --xunit-output artifacts/centered-affine/tests.xml
swift build --product axiom
swift build --product axiom-mcp
python3 script/test_centered_affine_reference.py --self-test
python3 script/test_centered_affine_reference.py
python3 script/test_conic_transform_reference.py
python3 script/test_planar_geometry_reference.py
python3 script/test_arc_intersections_reference.py
```

The focused workflow keeps independent diagnostics running after a test
failure. It preserves original XML, full helper transcripts, source identity
and result bytes through the existing evidence emitter. The original 14
conic-transform, 152 planar and 24 arc requests remain separate controls.
No extra Mac job is started.


## Integrated projection

Before the fix on the combined product, nine of 156 selected tests failed.
The two helpers each passed 7/12. The large, subnormal and negative centered
circle requests failed, as did the large and subnormal stored circles.

The expression engine retains both terms of the affine map through cancellation.
The document engine lifts finite stored values to their exact dyadic rationals
and composes the centered translation before invoking the existing kernel.
Points, segment and vector endpoints, rays, angles and polygons round their final
coordinates once. Circle radii use the entire squared scaled length, with the
existing MPFR square-root projection. The arc constructor still verifies its
exact similarity predicate. The implicit conic path consumes a rational offset
in its homogeneous matrix. Stored inputs retain their approximate provenance.

The shared expression convention for a zero dilation and the direct document
rejection of a zero similarity remain distinct. A genuinely unrepresentable
nonzero final component still raises an error. This does not change the public
document format or claim a physically measured drawing at extreme coordinates.

## Additional conic bridge baseline

The original 12 requests and all original test method bodies remain unchanged.
Two required conic bridge requests and three direct geometry methods were
added before changing product sources. Their original source is still strict
0db. The next focused run selects only the added conic class and the 14-request
fixture; it does not rerun the already completed planar/conic/arc control suites.
Those complete controls return for the product-fix verification.

For XY=0, dilation about (2^1023,0) by 3 gives XY/9 + 2^1024*Y/9:
the offset is unrepresentable, but both final coefficients are finite.
Dilation about (2^-1074,0) by 1/2 gives 4XY - 2^-1073*Y, whose final
nonzero linear coefficient is also representable. The independent Fraction
inverse-substitution verifier checks these identities and all original
homogeneous-ratio requirements. A finite-Double signed-zero control protects
the existing coordinate sign when the checked exact result is zero.

The baseline archives contain raw bytes recovered from complete verified
evidence frames, not generated expectations. The original GitHub ZIP digest
is recorded as API metadata; the ZIP was not downloaded. No native UI ran.


## Signed-zero check on the combined source

On bd79740 both conic bridge requests already passed, including the final
nonzero subnormal coefficient. The direct identity transform of a circle
centered at negative zero returned positive zero. Exact rationals have no
zero sign. When both products and the supplied translation are actual zeros,
the projection now keeps the sign of their IEEE sum. Exact cancellation
of nonzero terms still gives positive zero. A nonzero result that falls
below the representable range remains an explicit error.
