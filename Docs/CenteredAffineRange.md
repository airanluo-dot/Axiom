# Centered affine final projection

This independent checkpoint extends GEO-005 and GEO-032 without changing the
358 original requirements or claiming native UI / physical acceptance.

## Unchanged-product baseline

Base: `0db7e9fb33459536316d4bfac8832db8e9a983ea`.
Branch: `codex/centered-affine-range-20261231`.

The first commit adds only fixed test inputs, independent reference checks,
this record and an Ubuntu focused workflow. Product source files are unchanged.
Actual results on the separate integrated source are recorded below.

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
