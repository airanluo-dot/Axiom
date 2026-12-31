# Conic similarity finite-range investigation

## Baseline checkpoint

- Base: `e4c96458d692b2eab46fbf87054f5ddba0d09819`, existing `codex/cloud-computation-20261231` history.
- Isolated branch: `codex/conic-transform-range-20261231`.
- The checkpoint adds 11 native geometry XCTest methods, 12 fixed CLI/MCP requests and 6 independent Fraction-reference controls. It changes no product source, version, original coverage row, or existing reference input.
- Original input: `dilate(ellipse((0,0),1,2),(0,0),2^520)`.
- Correct implicit coefficients up to a nonzero common factor: `[2^-1040,0,2^-1042,0,0,-1]`. All coefficients are representable. The current floating determinant first overflows to infinity and the inverse loses nonzero components; this is a source-derived finding awaiting actual baseline execution.
- The fixed boundary inputs also distinguish a subnormal/zero intermediate determinant, cancellation before projecting a large source constant, all four conic representations, negative scale, ordinary combined similarity and coefficient ratios that no finite nonzero binary64 homogeneous scale can represent.
- Retain all failures from the actual workflow before implementing a product change. A baseline job being queued or built is not a passed test.

## Commands

```bash
python3 script/build_native_math.py --check
python3 script/verify_swiftmath.py
python3 script/test_conic_transform_reference.py --self-test
swift test --parallel --filter 'ConicTransformRangeTests|GeometryTests|ArcIntersectionTests|ConicIntersectionTests|ConicPredicateTests|FactoredConicIntersectionTests|ArcGeometryOperationTests|ConicPrecisionOperationTests|GeometryBinary64BridgeTests'
swift build --product axiom
swift build --product axiom-mcp
python3 script/test_conic_transform_reference.py
python3 script/test_conic_precision_reference.py
python3 script/test_geometry_linear_projection_reference.py
python3 script/test_planar_geometry_reference.py
python3 script/test_arc_intersections_reference.py
```

The focused workflow uploads and prints source identity, raw test XML and every actual protocol response even when an independent check fails. Existing 152 planar, 29 conic, 22 linear and 24 arc requests plus 14 returned-document arc checks are controls. No macOS job, native UI or release acceptance is claimed. Original GEO-006/GEO-032 acceptance remains pending; root owns shared coverage/version changes.

### Baseline harness correction

The reopening comparison was changed to compare validated Rational coefficient arrays directly. An early source-only inference that the first comparison would fail compilation was incorrect: the actual `41fbf4c3f783eceb44174a5d3b291762f3527023` job compiled and executed all 156 selected XCTest methods, with nine mathematical failures in this new suite. There was no test compilation failure. The comparison edit changes neither product source nor any request, reference identity, range expectation or tolerance. Run 52941408969 for the intermediate comparison-only commit was cancelled while pending when the complete boundary baseline superseded it; it produced no test result.

### Exact homogeneous projection boundary

The corrected baseline also retains three focused XCTest methods and two additional machine requests for the identified projection risk. It now contains 14 XCTest methods, 14 fixed helper requests and 8 Fraction controls. The original 12 requests are unchanged. The direct existing GMP polynomial helper must preserve the exact ratio `greatestFiniteMagnitude / leastNonzeroMagnitude`; adding one to that ratio must retain its existing explicit nonconvergence error. Through the actual transform, source A coefficients `2^-51` and `2^-52` with scale `2^1023` lie on opposite sides of the last representable power-of-two homogeneous span. These are coefficient-ratio boundaries, not relaxed coordinate tolerances.

## Actual first baseline

- Commit: `41fbf4c3f783eceb44174a5d3b291762f3527023`; run [52941103359](https://github.com/airanluo-dot/Axiom/actions/runs/52941103359), job 163907260316, overall failure.
- The source identity proves both checkout and base share product Sources tree `29c5cd00ee50f86ab301aba567de379b65c8a897`.
- Actual environment: Linux x86_64, Swift 6.2.4. Native cache explicitly missed. The locked native dependency checks and SwiftMath verification passed.
- 156 selected XCTest methods ran; 9 failed in ConicTransformRangeTests. The original huge dilation produces a quadratic with no nonzero quadratic part; a subnormal determinant reaches an explicit intermediate matrix range failure; an underflowing determinant and expanded source-constant cancellation reach nonfinite matrix input failures. The source returning an invalid quadratic instead of the required range error is also retained.
- Actual CLI/MCP each passed 1/12 new requests. The ordinary combined similarity passed; all 11 range/cancellation requests failed their original expectations. This is actual product execution, not arithmetic-only inference.
- Controls: each helper passed the unchanged 152 planar, 29 conic and 22 linear requests; both passed 24 arc cases plus 14 total returned-document checks. All six Fraction-reference controls passed.
- Permanent raw log, source identity, test XML, all new requests/responses and summary are in `Docs/Evidence/ConicTransform-Before/`. The raw job log retains complete control outputs. The original artifact ID is 18320606864 with SHA256 `f1d700bbc500fd28e3d46ff9af7485230c3f440c5b8a826de58c47c6d943d1cc`.
- The 14-request/14-method boundary baseline at `dfa86c9b3429823a52f13ec23041a1802748d2c2` subsequently ran on the same unchanged product Sources tree; its actual result follows.

## Actual complete boundary baseline

- Commit `dfa86c9b3429823a52f13ec23041a1802748d2c2`; run [52942064531](https://github.com/airanluo-dot/Axiom/actions/runs/52942064531), job 163910910727, overall failure.
- 159 selected XCTest methods executed; 11 new conic methods failed. In addition to the original nine failures, the direct existing canonical GMP projection rejected the exactly representable greatest-finite/minimum-subnormal ratio, and the largest representable power-of-two transform lost its quadratic part.
- Actual CLI/MCP each passed 1/14 fixed requests. All eight test-only Fraction controls passed. The unchanged 152 planar, 29 conic and 22 linear requests and 24 arc/14 returned-document checks passed again.
- This run explicitly restored the matching native cache. Locked dependency and SwiftMath checks still executed and passed.
- `Docs/Evidence/ConicTransform-BoundaryBefore/` retains the raw job log, original test XML, source identity, complete 14 request/response records and summary. Artifact 18321000303 has SHA256 `b3feca1f656c77be6c3d8996b05fbcc5ae3779014dbb7a29bb91048e92ece3f4`.

## Implemented repair

Only two product files change. `GeometryDocument.swift` now represents native binary64 inputs as their exact dyadic Rational values, reuses `RationalConicPolynomial` for the source and the existing `MathMatrix.invertedExactly()` / exact multiplication kernel for the full homogeneous quadratic image. Finite cancellation occurs before MPFR binary64 projection. Ordinary finite coefficient scale and approximate result types remain; a necessary homogeneous rescale uses the existing ratio-preserving polynomial projection. A ratio beyond greatest-finite/minimum-subnormal range raises an explicit conic binary64 resource error rather than producing a zero coefficient.

`RationalConicPolynomial.swift` retains its integer-content reduction, exact-ratio equality check and original diagnostic. Decimal digit count now supplies only an initial shift estimate; exact GMP comparisons against the greatest finite binary64 integer determine the smallest sufficient power-of-two denominator. This prevents an unnecessarily large shift from erasing a representable smallest coefficient.

No original request, expectation, tolerance, arc behavior, version field or original coverage row was changed. Primitives and Spatial source files remain untouched. The unchanged focused workflow subsequently ran this implementation and passed as recorded below. The baseline failures above belong to their original source commits. Native/macOS and complete feature acceptance remain pending.

Aggregate reference entry for root integration: `python3 script/test_conic_transform_reference.py` (14 fixed requests per actual helper). The separate `--self-test` command exercises 8 independent Fraction controls and does not count as product execution.

## Actual repaired-source result

- Product commit: `0e11b50cfde03146a749c96ba341c1600ec218be`.
- Focused Linux run [52942928551](https://github.com/airanluo-dot/Axiom/actions/runs/52942928551), job 163913365118: **success**.
- 159/159 selected XCTest methods passed. The same 14 new requests passed 14/14 through both actual CLI and MCP, compared with 1/14 on the unchanged boundary baseline. All eight Fraction controls passed.
- Unchanged controls passed: CLI/MCP 152/152 planar, 29/29 conic and 22/22 linear; 24/24 arc cases and all 14 returned-document checks. No test, original input, coefficient-ratio assertion or tolerance was relaxed.
- The original large dilation now returns the nonzero coefficients `[2^-1040,0,2^-1042,0,0,-1]`. The last representable power-of-two span retains `leastNonzeroMagnitude`; the immediately wider case returns `resource_limit` with the conic binary64 range diagnostic.
- All five independent interface receipts identify the same source commit/fingerprint and executable hashes. Fixture SHA256 remained `cbfd945be73c94ee41c66d3bce0c7917520f808b395359e942ea6e382cab248e` between before/after runs.
- Product Sources tree: `88b33a8465ce4142d472a7277f9e6cfe92748f92`.
- Verified source fingerprint: `200dc3127a465bd335e107485d93ec51f5858ef9164a3ba66402394739701cbe`.
- The runner explicitly hit the matching native dependency cache and passed the native checks and SwiftMath verification. Environment remained Linux x86_64 / Swift 6.2.4, not macOS.
- Permanent evidence: `Docs/Evidence/ConicTransform-Passed/` contains the original job log, test XML, source identity, all 14 original requests and responses, reference controls, summary and source-scope audit. The raw log also retains complete unchanged control receipts.
- Original Actions artifact: 18319284399; GitHub-reported SHA256 `8f1d5f946b1913f1a878ced736c32e100c64993dc21184e5131fd37b4d883f61`.

This evidence follow-up changes documentation only. The successful product source has exactly two changed files relative to the recorded base; version, Primitives and Spatial files are unchanged. It establishes this bounded conic range repair, not full GEO-006/GEO-032 acceptance, complete conic intersection support, native UI, physical use or Beta release readiness. No release tag, package or additional Mac job was created.
