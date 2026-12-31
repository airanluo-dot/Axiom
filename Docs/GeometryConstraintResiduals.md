# Geometric norm-difference residuals

This work resumes `8f1bf0e810a7b8a49cba20dcc3123cb4a40ad3c5` and reuses the geometry
fixes already integrated from `7d9068770951edccc84eb6cc55778f918fa1a354`.
It does not replace those ray, angle, line, polygon or constraint-solver changes.

## Existing evidence and remaining scope

The original corrected adapter baseline
`eadc93ccb160e51603be1d76307385217fb1ff02` executed 86 XCTest methods with
10 failures, and actual CLI/MCP each passed 6/15. Its product source tree
remained identical to `74f65a5`. The full original job, source identity,
XCTest XML and protocol replies are preserved in
`Docs/Evidence/GeometryMeasurement-CorrectedBaseline/`.
[Run 52925154653](https://github.com/airanluo-dot/Axiom/actions/runs/52925154653)
is separate from the later upstream fix evidence.

The upstream [geometry record](Evidence/Cloud-GeometryMeasurements.json) reports
198 selected XCTest and 5 Swift Testing cases plus 152 planar and 20 range
checks through each machine interface for its own identified source. The
[display record](Evidence/Cloud-GeometryDisplay.json) separately reports 94
selected XCTest cases, 20 range and 152 planar checks after merging the original
display comparisons. These are historical source-specific results.

The original 15 range requests remain in the 20-case fixture. Five rational
results now have stronger exact-output assertions, with five additional
binary64-distance bindings retaining their original floating values and
2-ULP bounds. The first failing fixture and raw responses remain preserved.

| Original requirement | Existing bounded reference coverage |
| --- | --- |
| GEO-018 length | 22 planar cases, including zero and rational lengths |
| GEO-019 distance | 6 planar cases, including exact tiny differences |
| GEO-020 area | 12 planar cases |
| GEO-021 perimeter | 14 planar cases |
| GEO-025 segments | 5 planar cases |
| GEO-036 constraints | 17 planar cases, plus the new residual regressions |

All six requirements remain partial with final acceptance pending. These counts
describe fixture coverage; they do not establish all shapes, all UI paths or
complete requirement acceptance.

## New original inputs

The original baseline native constraint adapter computed a binary64 distance and then
subtracts its target/radius/other distance. For
`(0,0)` and `(s,s*2^-30)`, the mathematical difference from length `s` is
`s*(sqrt(1+2^-60)-1)`, which rounds to `s*2^-61` for the fixed cases.
Rounding the norm first can lose this nonzero residual and falsely report
convergence. Equal finite endpoint pairs can also have individually overflowing
lengths but a representable zero difference.

Seven new XCTest methods retain those inputs at enormous, ordinary, small and
subnormal-residual scales, both residual signs, encode/reopen, truly satisfied
Pythagorean controls and an explicitly unrepresentable nonzero residual.
Seventeen actual CLI/MCP requests recompute residuals from the returned
document using an independent reference. The original baseline used 256-digit
Decimal roots; the later reference audit retains an exact Fraction numerator
before evaluating the positive denominator, as recorded below. They verify the original
tolerance and actual convergence, never substitute expected coordinates into
the request or accept the product's own residual vector as a reference.

## Actual unchanged-product baseline

[Run 52930749837](https://github.com/airanluo-dot/Axiom/actions/runs/52930749837)
tested `064f38166a02e6f1f3be116ea4a2b835a140ecf5`; its product source tree
`0c29215de6641d5a1780e1177e0aee12776a453b` is identical to the 8f1bf0e
base. On Linux x86_64 / Swift 6.2.4, 101 selected XCTest methods executed:
the original 94 and the new Pythagorean control passed, while the six new
residual regression methods failed. Actual CLI and MCP each passed 20/20
range and 152/152 existing planar checks, but only 3/17 new residual checks.

Twelve nonzero, representable residual cases returned exactly zero together
with `converged: true` and `iterations: 0`. The equal overflowing-length
case raised an operation error although its difference is exactly zero.
The below-binary64 nonzero case also incorrectly reported zero/convergence.
The three genuinely satisfied Pythagorean controls passed. Full original
logs, source identity, XML and protocol replies remain under
`Docs/Evidence/GeometryResidual-Baseline/`.

## First targeted correction (historical source)

`GeometryDocument.constraintResiduals` now forms displacement components and
squared lengths from the exact binary64 input values with the existing GMP
Rational implementation. Equal squared lengths return exact zero. Otherwise,
the identity `(a-b)/(sqrt(a)+sqrt(b))` retains the difference before the
existing outward MPFR evaluator projects the final residual once. The same
path serves distance, point-on-circle and equal-length constraints.

This preserves the mathematical sign and representable subnormal residuals,
permits cancellation of individually unrepresentable lengths, and leaves a
nonzero unrepresentable residual as an explicit range error. Neither the
constraint solver, its iteration budget nor its convergence tolerance changes.

The new tests and 17 request/expected-value fixtures are unchanged. The
existing 152-case planar checker now uses the independent Decimal residual
reference for the same three constraints, because its previous `math.dist`
followed by subtraction repeated the product's premature rounding. Its
2-ULP residual check and all original convergence expectations remain unchanged.

Post-fix results must be recorded separately from this original baseline.

```sh
python3 script/build_native_math.py --check
python3 script/verify_swiftmath.py
python3 script/version.py
swift test --parallel --filter 'GeometryMeasurementRangeTests|GeometryTests' --xunit-output artifacts/geometry-measurement/tests.xml
swift build --product axiom
swift build --product axiom-mcp
python3 script/test_geometry_measurement_reference.py
python3 script/test_geometry_constraint_residual_reference.py
python3 script/test_planar_geometry_reference.py --output artifacts/geometry-measurement/PlanarReferenceResults.json
```

The 20-case range script is already registered in
`script/run_reference_checks.py`. The new 17-case residual script is registered beside it with the correction. No extra complete Mac run is requested
here; the integrated native validation remains a separate required gate.


## First correction: one remaining genuine failure

[Run 52931343747](https://github.com/airanluo-dot/Axiom/actions/runs/52931343747)
tested `57edf7bed87f7a045921615b48416995621b83ec`. All 101 selected
XCTest methods, 20/20 range checks and 152/152 planar checks passed; residual
checks improved to 16/17 through each helper. The remaining
`equal-length-subnormal-residual` returned an explicit underflow error.
This run is retained in `Docs/Evidence/GeometryResidual-FirstFix/`;
it is not a passing overall result.

The initial residual is representable and already passed its direct test.
The solver still sampled `h=1e-6*max(1,abs(coordinate))`: its zero-origin
probe moved a `2^-1000` geometry to `1e-6`, where the difference of the two
lengths really is below binary64 range. An added direct regression preserves
both the valid initial residual and the explicitly unrepresentable old probe.

The follow-up chooses a probe from the current finite coordinate scale, with
an actual coordinate-ULP lower bound. The normal equation uses residuals
normalized by their common maximum, and restores that scale inside an exact
final endpoint sum. This avoids an unrepresentable intermediate gradient or
delta while retaining the existing normal-equation solve, regularization,
iteration limit and absolute convergence tolerance. An invalid trial endpoint
is rejected just as an invalid candidate residual already was; the original
input residual is never swallowed or reclassified as zero.

All original seven methods and seventeen requests are unchanged. The new
probe regression is additional. The next run must establish its own result.

## Combined implementation and independent verification

The combined source uses the native GMP/MPFR entry point
`axiom_segment_length_difference` for the same rationalized difference. It
requires matching directed bounds and an explicit error for a nonzero
unrepresentable residual. When the final rounded value coincides with the
tolerance, an exact squared inequality decides the true comparison. A circle
constructed through a point uses its defining segment. An explicit numeric
radius stays numeric.

The solver limits each finite-difference probe to the shortest incident
nonzero coordinate span below unit scale. An unrelated distant point cannot
enlarge the probe. It scales the right-hand side by a common power of two
without underflowing a smaller residual. Trial positions use fused addition.
A zero trial coordinate is checked for exact cancellation before acceptance.

The initial [native integration](Evidence/Cloud-LengthResiduals.json)
and the [combined results](Evidence/Cloud-ConstraintProbeMerge.json) are
distinct from the earlier CI above. The existing 17 cases, the added
subnormal probe and the mixed-scale controls pass on Linux. Run
`python3 script/test_rational_projection_native.py` for the 99 direct
residual comparisons (separate from the original 61 projection cases).
The independent oracle forms rational squares and subtracts 1800-digit
Decimal roots directly. No Mac, global nonlinear convergence or physical
geometry claim follows from these fixtures.

## Recorded passing follow-up and later integration

[Run 52932522075](https://github.com/airanluo-dot/Axiom/actions/runs/52932522075)
tested `8a1b2fb4d75f9e3524c425817424ed272f37a9a6`: 102/102 XCTest,
20/20 range, 17/17 residual and 152/152 planar checks passed through each
actual helper. Full logs and replies are saved in
`Docs/Evidence/GeometryResidual-Passed/`.

The cloud subsequently integrated the original-input PlanarLength boundary,
local incident-edge scales, power-of-two residual scaling, and fused final
trial-coordinate checks. These later additions are preserved in
`3ba69337c3cac32e75a36e0bdb72b4ede0ddecd0`. Its
[focused run 52934153851](https://github.com/airanluo-dot/Axiom/actions/runs/52934153851)
still passed all 17 residual checks and four exact-numerator reference
controls, while independently failing seven newly introduced linear-range
checks. The new reference forms its square-difference numerator exactly with
Python Fraction; positive Decimal roots only supply the denominator.
Original tolerances and original 17 requests remain unchanged.
See [linear projection evidence](GeometryLinearProjectionRange.md) for the
remaining failure and correction. All original coverage IDs remain partial
and pending full native acceptance.

## Latest source-specific verification

The final geometry-focused [run 52938364155](https://github.com/airanluo-dot/Axiom/actions/runs/52938364155)
tested `b5c2bdc2a3fac19e43369ba02bb654921e04076f`: 154 selected XCTest, 20/20 range,
17/17 residual, 22/22 linear and 152/152 planar checks passed through both
actual helpers. The four independent Fraction-numerator controls passed.
All earlier failures and the later derived-glider signed-zero counterexamples
remain preserved. Full raw results and the six original-ID audit are in
`Docs/Evidence/GeometryLinear-Passed/`; the
[linear projection record](GeometryLinearProjectionRange.md) identifies
the preserved cloud changes and final shared-zero correction. These are
Linux results. macOS UI and full original requirement acceptance remain
pending separately.
