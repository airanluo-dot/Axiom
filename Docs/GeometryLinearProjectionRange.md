# Linear geometry projection range

Current frozen product source: `b5c2bdc2a3fac19e43369ba02bb654921e04076f`.
The latest focused Linux run passed 154 XCTest methods and actual CLI/MCP
20/20 range, 17/17 residual, 22/22 linear and 152/152 planar references.
The final section records that exact run. macOS UI and complete requirement
acceptance remain separate pending gates; the historical failures below are
retained with their original source identities.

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

## First correction results and checker assumptions

[Run 52935111684](https://github.com/airanluo-dot/Axiom/actions/runs/52935111684)
tested `f1f9c90435c758f0bde9c41a08f148e9c2e79d8a`. 145 selected XCTest
methods ran; the original nine linear methods, two shared-API tests and
three new binding tests passed. One older arc-workspace method failed only
because its JSON Double coordinates were expected to have exact Rational
types. The endpoint and intersection coordinates were unchanged. The
corrected test now verifies binary64 values and types for those stored
doubles, and additionally repeats all original exact assertions using
explicit mathematical coordinate expressions after saving/reopening.

Actual range 20/20, residual 17/17 and planar 152/152 checks passed through
each helper. Linear checks were 13/14. The last midpoint now correctly failed
with an explicit "geometry result is outside binary64 range" diagnostic.
The existing workspace resolver wraps definition diagnostics as
`operation_error`; the new fixture had incorrectly assumed the direct
scalar `resource_limit` envelope. That single classification assertion is
corrected and strengthened with required geometry/range message fragments.
The original mathematical expectation remains an error, and a returned zero
or any other point still fails. The original request is byte-equivalent as
structured JSON. Full original failing results are preserved under
`Docs/Evidence/GeometryLinear-FirstFix/`. This run is not described as an
unchanged 14/14 pass.

Coverage labels are corrected to GEO-004/016 for segment/glider behavior and
GEO-036 for line constraints. GEO-025 denotes polygon edge extraction, whose
existing five planar reference cases are unchanged. These metadata labels
are not acceptance counts.

Four additional stored-double line requests and four binding methods now
exercise enormous and tiny offsets, opposite maximum finite endpoints, and
an ordinary control. These do not replace literals with exact parameter
expressions. They test whether homogeneous coefficients retain a renderable
line when their unnormalized determinant or differences exceed binary64.
This follow-up baseline changes no product Sources from f1f9c904.
The checker currently runs 18 fixed requests: the original 14 requests with
the documented one error-envelope correction, plus four line controls.
The next CI establishes the actual result.

## Stored-double line baseline and final targeted changes

[Run 52936030435](https://github.com/airanluo-dot/Axiom/actions/runs/52936030435)
tested `f8398f5470cb8ed2af008f165282b17231da47f9`, with the same product
Sources tree `f38a7d71221530ef1ab66de944d143bdc0a1577e` as f1f9c904.
149 XCTest methods ran. Only the three new extreme stored-line methods
failed; the ordinary stored-line control and corrected arc exact/binary64
checks passed. CLI passed 15/18 and MCP 14/18, while all 20/17/152 existing
checks passed on each interface.

Three real stored-line requests failed while their normalized line was
representable: the large offset determinant overflowed, the tiny offset
determinant underflowed, and opposite maximum finite endpoint differences
overflowed during the shared homogeneous coefficient projection. The
original-input coefficient arithmetic was still exact; the first loss was
the projection of each unnormalized coefficient. Complete evidence is saved
under `Docs/Evidence/GeometryStoredLine-Baseline/`.

The extra MCP mismatch was diagnostic identity: the correctly rejected
minimum-subnormal midpoint included a newly generated temporary block UUID,
so CLI and MCP error strings differed even though the code and range failure
agreed. The strict cross-interface comparison is retained. A transient
inline geometry block now has a deterministic readable title; persisted
block titles and all original requests remain unchanged. An added real
service regression compares two independently created inline failures.

The line constructor now keeps its exact coefficients and, only when a
nonzero raw coefficient lies outside finite nonzero binary64 magnitude,
divides them by the largest exact normal component before projection.
Existing GMP rational division and MPFR conversion perform the work.
Ordinary representable coefficient scales and exact-source values retain
their existing path. A final nonzero coefficient that remains
unrepresentable still throws; no tolerance or geometry input is altered.
All eighteen fixed requests are unchanged from f8398f54. The following
focused run must verify this correction before any native acceptance claim.

## Combined behavior

The original 14 requests retain their inputs and machine error codes. The
four additional stored-line cases are registered alongside them. Anonymous
geometry now uses stable Inline context and the original failing node label.
The range failure preserves `resource_limit` as well as the required diagnostic
text. A signed zero or an integer-valued stored Double does not become an
authored exact number. The two arc paths check the original numerical
endpoints and explicit exact sources independently, without a tolerance.

Homogeneous scaling occurs before projecting an overflowing or subnormal
coefficient. A determinant of three quarters of the smallest positive Double
is rescaled before rounding, preserving the corresponding three-unit offset.
Projection and closest-parameter calculations use the stored normal's actual
squared norm. The unrounded line residual also decides equality at a tolerance
boundary. See [combined evidence](Evidence/Cloud-LinearSupport65.json).

## Passing 18-case result and independent signed-zero review

[Run 52936712208](https://github.com/airanluo-dot/Axiom/actions/runs/52936712208)
tested `8efd8888d9070ac758c5c95f110a4ac17b3746a4`: 150/150 selected XCTest,
20/20 range, 17/17 residual, 18/18 linear and 152/152 planar checks passed
through both actual helpers. Its Sources tree is
`7882b335805c8180bf60aac4c0b07c0eb986296a`.
Complete passing evidence remains under `Docs/Evidence/GeometryLinear-18Passed/`.

A separate read-only review then identified a missing derived-value check:
native GeometrySegment restores unchanged negative-zero axes, while shared
MathSegment interpolation converts zeros through unsigned Rational zero.
The prior tests covered native interpolation and stored workspace points,
not derived workspace gliders. This is not included in the 18-case pass.

The next unchanged-product baseline adds two Swift methods for shared
endpoint/interior/extrapolated zero bits, equal/opposite zero signs, exact
Rational zero, and derived gliders after save/reopen. Four actual CLI/MCP
requests check the branch of arg(complex(-1, gliderCoordinate)): a retained
negative-zero component selects -pi. This avoids depending on a JSON
renderer spelling negative zero. The original 18 requests stay unchanged;
the linear suite now contains 22 cases. No native acceptance or full
requirement completion is claimed.

## Signed zero on interpolated segments

The native and typed segment paths share the final projection in
`MathSegment.interpolated`. Binary64 endpoints retain their selected zero
sign. A constant negative-zero coordinate stays negative. Mixed-sign zero
endpoints produce positive zero in the interior. Cancellation of nonzero
coordinates does not inherit either endpoint's sign. All-exact input and
parameter remain exact. Nonzero underflow still raises a range error.

[Original failures and combined checks](Evidence/Cloud-GliderZeroSigns65.json)
include the four negative-axis argument controls. Both real interfaces must
give −π. The existing eighteen linear checks and both comparison branches are
retained.

## Actual shared-glider zero baseline and merged correction

[Run 52937682076](https://github.com/airanluo-dot/Axiom/actions/runs/52937682076)
tested `a5a6f74d2f75bc123b8eca5f9262e73ce4aa18e7` with product Sources
unchanged from 8efd8888. Exactly the two new signed-zero methods failed
among 152 XCTest methods. Actual CLI/MCP each passed 18/22 linear requests;
all four new argument-branch requests returned +pi instead of -pi.
The existing 20/17/152 checks passed on each helper. Full original evidence
is retained under `Docs/Evidence/GeometryGliderZero-Baseline/`.

The product correction builds on current cloud
`8a414ba48964fc77aeb4e322e8bfae75d593cf0a`, retaining its typed
resource_limit propagation, subnormal determinant scaling, line glider,
normal-norm and unrounded residual-tolerance improvements. Its stronger
original error-code assertion and added determinant test are preserved.

Shared MathSegment interpolation still calculates and projects all values
through the same exact kernel. Only an already projected real zero can then
recover the selected original real endpoint's zero bits, or an identically
signed real-zero axis shared by both endpoints. Rational zero remains
unsigned; output exactness, mixed inputs, nonzero range errors and
extrapolation semantics are unchanged. Native GeometrySegment now delegates
completely to that shared path and has no separate endpoint/axis fixup.
The original failing signed-zero tests and four requests remain unchanged.
The integrated source requires its own focused and macOS validation.

## Final focused verification

[Run 52938364155](https://github.com/airanluo-dot/Axiom/actions/runs/52938364155),
[job 163898077155](https://github.com/airanluo-dot/Axiom/actions/runs/52938364155/job/163898077155),
tested `b5c2bdc2a3fac19e43369ba02bb654921e04076f` on Linux x86_64 / Swift 6.2.4.
All 154 selected XCTest methods passed. Actual CLI and MCP each passed
20/20 measurement-range, 17/17 norm-difference residual, 22/22 linear and
152/152 planar checks. All four independent exact-numerator controls passed.
No verification issues or test failures were reported.

All four actual derived-glider argument checks returned the expected -pi.
Shared interpolation, native delegation, derived workspace save/reopen,
equal/opposite zero signs, exact-source zero and approximate parameter
metadata passed their dedicated tests. The restored typed resource_limit
diagnostic and all upstream line/tolerance regressions were retained.

The required native-math check, SwiftMath verification and real helper builds
passed. The native dependency cache was explicitly restored in the job log.
No Apple Silicon, macOS UI, signing or release test was executed by this job.

- Product Sources tree: `dad5c26054ce13c707f31cfe2e28f8f1d143deb4`.
- Source fingerprint: `15ac4a0493f38e94e3877874f633756d685071275b0fa39a306fe48f064afc11`.
- Raw job, XML, source identity, four complete interface receipts and source
  blob identities: `Docs/Evidence/GeometryLinear-Passed/`.
- Artifact 18319156675 digest:
  `sha256:773f44167c358cdec539dd2ab341e81cbf0e938ff0fbeb365fe538df1d70108b`.
  Permanent repository evidence does not depend on that artifact's expiry.

The scoped audit recomputes each mapping from this run's actual case records:

| Original requirement | Passing planar cases | Additional focused cases | Acceptance |
| --- | ---: | ---: | --- |
| GEO-018 length | 22 | 0 | pending |
| GEO-019 distance | 6 | 0 | pending |
| GEO-020 area | 12 | 0 | pending |
| GEO-021 perimeter | 14 | 0 | pending |
| GEO-025 polygon segments | 5 | 0 | pending |
| GEO-036 constraints | 17 | 17 residual + 3 line residual | pending |

See `ScopeAudit.json` for every case ID. Segment/glider and stored-line
construction cases retain their own GEO-004/016 and GEO-002 mappings; they
are not counted as additional GEO-025 polygon-edge evidence. None of these
counts establishes complete coverage or replaces native acceptance.

The aggregate registry runs the following fixed suites on both full Linux
and Mac validation:

```sh
python3 script/test_geometry_measurement_reference.py              # 20 cases
python3 script/test_geometry_constraint_residual_reference.py      # 17 cases + 4 reference controls
python3 script/test_geometry_linear_projection_reference.py       # 22 cases
python3 script/test_planar_geometry_reference.py                   # 152 cases
```

Only evidence and scoped documentation are appended after this successful
product commit. That documentation update is not described as a newly tested
product revision. The main thread owns the frozen Build 66 integrated native
run and the complete 358-requirement acceptance gate.
