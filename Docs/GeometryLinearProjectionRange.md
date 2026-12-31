# Linear geometry projection range

This focused work resumes `1d6740d5e54e9373abd79550e0d99942327dfb6c`. Its existing
PlanarLength constraint implementation, local endpoint scales, power-of-two
normal-equation scaling and fused trial-coordinate range checks are preserved.

## Completed preceding residual correction

[Run 52932522075](https://github.com/airanluo-dot/Axiom/actions/runs/52932522075)
tested `8a1b2fb4d75f9e3524c425817424ed272f37a9a6` on Linux x86_64 / Swift
6.2.4: 102/102 selected XCTest methods passed. Actual CLI and MCP each passed
20/20 measurement-range, 17/17 independent constraint-residual and 152/152
planar references. Its product Sources tree was
`a3dfe57250fbefca891913f3e3953914891fa391`. Original job log, XML, source identity
and complete protocol replies are retained under
`Docs/Evidence/GeometryResidual-Passed/`. The earlier genuine 3/17 and 16/17
failures remain separately preserved. These results belong to that source,
not to this new baseline or to macOS UI acceptance.

## Additional reference audit

The independent norm-difference checker now forms its squared-distance
difference as an exact Python Fraction over each actual binary64 input.
Decimal evaluates only the positive square-root denominator and final ratio.
This prevents the reference itself from cancelling an extremely small
squared-distance difference before comparing it to the product. Four
reference controls cover a height of the smallest binary64 subnormal at unit
length, the reversed sign, a true Pythagorean zero and equal individually
overflowing lengths. Original 17 requests, 2-ULP bounds and expected error
codes are unchanged. This test-only Python is not a runtime dependency.

## New unchanged-product baseline

Nine additional XCTest methods cover native segment interpolation, document
encode/reopen, dragging across very large and tiny scales, opposite finite
endpoints, clamping, degeneracy, constant signed-zero axes, nonfinite inputs,
and point-on-line multiplication/addition range. Fourteen real CLI/MCP
requests include the already shared typed-interpolation path as a control;
the reference separately derives interpolation and drag parameters with
Fraction and line residuals from independently projected coefficients.

[Run 52934153851](https://github.com/airanluo-dot/Axiom/actions/runs/52934153851) tested
`3ba69337c3cac32e75a36e0bdb72b4ede0ddecd0`. Its Sources tree
`1cd5ba2de8aee1457d66fbea388163ff1d2620a8` is identical to its base.
116 XCTest methods ran, with seven new native linear methods failing.
Actual CLI/MCP each passed 7/14 new checks; existing 20/20 range, 17/17
residual and 152/152 planar checks all passed. The four new independent
reference arithmetic controls passed. Full failing evidence is preserved
under `Docs/Evidence/GeometryLinear-Baseline/`.

The native midpoint of two identical minimum-subnormal endpoints became zero;
the midpoint of adjacent subnormal endpoints rounded incorrectly. Four
extreme-scale drag cases returned parameter zero instead of 0.25 or 0.5.
A representable line residual near 1.588951257692058e308 overflowed before
cancellation; an unrepresentable nonzero line residual became zero and
claimed convergence.

The actual workspace also exposed a distinct input-boundary error: its
`number(Double)` formatter emitted `builtin(real,decimal)`, although
`real(exact)` intentionally preserves an exact rational. Consequently the
stored binary64 minimum became the exact decimal 5e-324 in the construction
graph. Its midpoint projected to the minimum subnormal instead of reporting
the unrepresentable result required for the original binary64 input. Both
original replies remain in the 14-case baseline; this is separate from the
native interpolation's premature multiplication rounding.

```sh
python3 script/build_native_math.py --check
python3 script/verify_swiftmath.py
python3 script/version.py
swift test --parallel --filter 'GeometryMeasurementRangeTests|GeometryTests' --xunit-output artifacts/geometry-measurement/tests.xml
swift build --product axiom
swift build --product axiom-mcp
python3 script/test_geometry_measurement_reference.py
python3 script/test_geometry_constraint_residual_reference.py
python3 script/test_geometry_linear_projection_reference.py
python3 script/test_planar_geometry_reference.py --output artifacts/geometry-measurement/PlanarReferenceResults.json
```

The existing 20-case and 17-case scripts are registered in
`script/run_reference_checks.py`. The new 14-case linear script is registered there with this correction so
that both complete Linux and Mac validation execute the original cases. GEO-018/019/020/021/025/036 remain partial and
pending final acceptance; no full Mac rerun or release is claimed here.

## Targeted correction awaiting its own result

The shared MathSegment API now exposes its existing exact interpolation
formula; typed gliders and native geometry use that same implementation.
The closest-parameter calculation retains both displacement subtraction and
the dot-product ratio as GMP rationals until clamping and final projection.
Native endpoint values and constant-axis signed zeros remain preserved.
Throwing document/interface calls explicitly reject a nonzero final result
outside binary64 range. Existing nonthrowing primitive convenience methods
retain their signatures and return nonfinite values for failed projections.

Line residuals form the complete expression over the stored normalized
binary64 coefficients with GMP rationals and use the existing MPFR
nearest-even conversion only on the final sum. The original source
coefficients, orientation and constraint tolerance are unchanged. The
document constraint path now propagates the checked range error.

The workspace number formatter uses the already established explicit
`real(complex(value,0))` binary64 boundary, qualified through builtin calls.
The sign is applied after conversion to retain negative zero. Explicit
user parameter expressions, exact coordinates and the global mathematical
meaning of real are unchanged.

The original nine tests and fourteen requests remain unchanged. Two
additional shared-API tests cover exact types, dimensions, extrapolation
and atomic rejection of an unrepresentable drag parameter. Three additional
binding tests cover stored coordinate types and bit patterns after document
reopening, unrepresentable dependent midpoints, and explicit exact
expressions with shadowed user functions. Existing geometry-binding and
interface Swift tests also run because the formatter serves those paths.
This result must be established by the next focused CI; no pass is claimed
from the prepared correction alone.
