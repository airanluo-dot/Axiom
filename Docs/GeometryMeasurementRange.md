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
