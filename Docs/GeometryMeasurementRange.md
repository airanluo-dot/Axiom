# Finite-range geometry adapter checks

This isolated checkpoint preserves the product source tree from
`74f65a51bf6b5b139c6eef54b017708114c7caad`. It adds fixed original inputs for the legacy
`GeometryMeasurements` and `GeometryRay` adapters. No result is claimed
before the focused CI run executes.

The regressions cover finite enormous and subnormal coordinates, shared typed
angle agreement, angle-constraint residuals after document encoding, valid
signed zero, degenerate/nonfinite errors, ray unit directions whose norm is
unrepresentable, and a nonzero normalized coordinate that cannot fit binary64.
The actual CLI and MCP calls exercise `glider(rayDirection(...), 1)`; expected
answers are held exclusively in the test fixture.

Run in this order:

```sh
python3 script/build_native_math.py --check
python3 script/verify_swiftmath.py
python3 script/version.py
swift test --parallel --filter 'GeometryMeasurementRangeTests|GeometryTests' --xunit-output artifacts/geometry-measurement/tests.xml
swift build --product axiom
swift build --product axiom-mcp
python3 script/test_geometry_measurement_reference.py
python3 script/test_planar_geometry_reference.py --output artifacts/geometry-measurement/PlanarReferenceResults.json
```

The focused workflow preserves raw XCTest failures, actual helper responses,
source identity, executable/resource hashes and native dependency verification.
Its source identity rejects empty SHAs and requires the checkout SHA to equal
the workflow SHA. Independent helper checks still run after a Swift test failure.
Linux checks do not establish Darwin, native UI or complete Beta acceptance.
Version, global coverage and release gates remain owned by the integration task.

## First actual unchanged-product baseline

- Source: `e538dfb437ea7cda9dfd13f847096be9da8906f7`; product source tree `f9f40a6806bcd541561dfd5f72214dee208b870b`, identical to the base.
- [Run 52923702413](https://github.com/airanluo-dot/Axiom/actions/runs/52923702413), Linux x86_64 / Swift 6.2.4: 84 executed XCTest methods, 8 failed; all 8 failures are in the 9 new methods. Actual CLI and MCP each passed 6/15. Existing planar geometry references each passed 68/68.
- Large diagonal rays actually returned `(0,0)`; subnormal rays reported an out-of-range operation error; a nonzero unrepresentable unit component silently became zero. Huge angles became pi/4 instead of atan(1/4), and encoded/reopened angle constraints produced incorrect nonzero residuals.
- This first test harness also omitted the mandatory `angleUnit` on its typed-angle comparison. The pi/4 assertion failed before that call; the following missing-unit error is a test-harness error, not a product defect. The next unchanged-product checkpoint supplies `.radians`, retaining every mathematical input, expected result and tolerance. Two further display-agreement tests add finite-endpoint displacement overflow coverage.
- Locked native dependencies were compiled and checked after an actual cache miss; the successfully checked build was saved for this branch. The first raw job log, original XCTest XML, source identity and actual CLI/MCP replies remain under `Docs/Evidence/GeometryMeasurement-FirstBaseline/`.

No product adapter fix or post-fix result is claimed at this checkpoint. Darwin, native UI, all remaining requirements and final Beta acceptance are pending.

## Integration following 7d90687

The [combined run](Evidence/Cloud-GeometryDisplay.json) checks the original
display comparisons from eadc93c alongside the direct geometry fixes. A
typed angle without its required unit still has an explicit negative test.
The independent narrow-angle check uses integer rays with determinant 1 and
dot product 2⁸¹. The display recomputes its angle from the source when
decoding, sharing the mathematical evaluator's orientation and rounding.

The 15 original helper requests are retained. The five ordinary rational
distances and normalized Pythagorean coordinates now require exact values
in lowest terms. Each has an additional binary64-distance binding that
preserves the original expected floating type, value and tolerance.
[Pre-fix input, failures and controls](Evidence/Cloud-GeometryMeasurements.zip)
belong to their own source. These checks do not exercise AppKit rendering.
