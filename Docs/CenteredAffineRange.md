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

The added conic baseline completed as source
`102125e388555d6d74697a4d8590da58fd042943`, run
[52980551129](https://github.com/airanluo-dot/Axiom/actions/runs/52980551129).
Both conic methods failed; the original finite-Double signed-zero behavior
passed. Actual CLI/MCP each passed 7/14. Raw members and the full job log are
preserved in `Docs/Evidence/CenteredConic-Before/`.

## Reuse of the concurrent verified implementation

Before pushing a product change, fresh remote reads found
`5a2afab5493f22652a424d224e5b0f9532562dd2` already changed the same three
source files and added four `AffineFinalProjectionTests` methods. Those
existing changes are selected without rewriting them. The unpushed alternative
prepared in this branch is discarded. No external version, release policy or
coverage field is imported.

The original `Cloud-AffineFinal69.zip` was read from the repository, verified
against its 144268-byte size and SHA-256
`234bdbde3a2adac288aa91bdd442f5cc5904fca1c081550bb2b468774ef48207`.
The selected original XML and JSON members independently match their byte counts
and hashes: 156/9 before, 160/0 after, and helper improvement from 7/12 to 12/12.
Those external receipts record parent `7b954eb5bd23566e0e222d838238f29d1815e595`
with working-tree changes and a separate source fingerprint; they are not
misattributed to this branch's workflow.

The strict-branch candidate now verifies those reused files against the original
12 requests, the two new conic requests, all original native methods, the four
external methods and the new finite-Double zero-sign control. The original
152 planar, 14 conic-transform and 24 arc controls are restored for this product
verification. This run completed as source `098f99e68f406ecb7e155d6d590cf3afc8f300a6`,
[run 52981322285](https://github.com/airanluo-dot/Axiom/actions/runs/52981322285).
All 14 CLI and 14 MCP requests passed, as did the existing 14 conic-transform,
152 planar and 24 arc requests plus 14 arc document round trips. The exact
XML contains 163 methods, one failure, zero errors and zero skips. Original
bytes and source identity are preserved in `Docs/Evidence/CenteredAffine-Reused/`.

## Signed-zero check on the combined source

On bd79740 both conic bridge requests already passed, including the final
nonzero subnormal coefficient. The direct identity transform of a circle
centered at negative zero returned positive zero. Exact rationals have no
zero sign. When both products and the supplied translation are actual zeros,
the projection now keeps the sign of their IEEE sum. Exact cancellation
of nonzero terms still gives positive zero. A nonzero result that falls
below the representable range remains an explicit error.

The independent 098f99e matrix of tests includes the same negative-zero
regression as the direct supplementary test on bd79740. The original
GeometryDocument.swift in both commits has the same bytes. The integrated
fix is [0f91bca](Evidence/Cloud-SignedGeometry70.json), which also preserves
the sign of an actual zero circle radius. Its 166 selected methods include
the original 163 plus mixed-sign, cancellation and zero-radius controls.

## Independent verification of the alternate implementation

Product commit: `a8ab9458d3767d28b5675523c47a3b238ee83a05`.
Completed workflow: [52982254076](https://github.com/airanluo-dot/Axiom/actions/runs/52982254076).
The original result members and full decoded job log are saved in
`Docs/Evidence/CenteredAffine-After/`. Every exported member was reconstructed
only after complete frame, byte-count and SHA-256 checks. The API ZIP digest
is retained separately; that ZIP was not downloaded.

The actual checkout is identical to GITHUB_SHA. The tested `Sources` tree
`ea58db83081de00a62e340e096d7c0e785386005` independently matches the immutable
Git tree. Source fingerprint:
`57c2c41b0ada916aeb39e9ce26d19705a50df51f94a3d6be6fb46baebbb0e046`.
Linux x86_64 used Swift 6.2.4. Both required native-dependency checks passed,
and the log records a genuine dependency cache restoration.

| Actual check | Result |
| --- | --- |
| Selected XCTest identities | 163/163; 0 failures, 0 errors, 0 skips |
| Centered-affine CLI requests | 14/14 |
| Centered-affine MCP requests | 14/14 |
| Independent exact Fraction controls | 11/11 |
| Existing conic-transform requests | CLI 14/14, MCP 14/14 |
| Existing planar geometry requests | CLI 152/152, MCP 152/152 |
| Existing arc requests | CLI 24/24, MCP 24/24 |
| Existing arc document round trips | CLI 14/14, MCP 14/14 |

The identical 163 test identities from the reused-source failure are present,
including every original 156 method, the additional three conic/zero methods,
and all four concurrent affine methods. The original 12 request objects remain
unchanged as the first 12 of the 14-case fixture. The product correction changes
no test body, fixture, expected mathematical value or tolerance.

Add this existing script as one 14-request suite in the shared reference runner:

```sh
python3 script/test_centered_affine_reference.py --binary-dir <binary-directory> --output artifacts/centered-affine/ReferenceResults.json
```

The complete focused selection used for this result is:

```sh
swift test --parallel --filter 'CenteredDilationRangeTests|CenteredDilationDocumentRangeTests|CenteredConicRangeTests|AffineFinalProjectionTests|ConicTransformRangeTests|GeometryTests|ArcGeometryOperationTests' --xunit-output artifacts/centered-affine/tests.xml
```

The three product files are identified in that run’s summary. The main
integration keeps the matching zero-term rule from 0f91bca and also covers
the sign of a zero radius. The current suite registers all 14 shared requests
in script/run_reference_checks.py. Results for these two sources are separate.
