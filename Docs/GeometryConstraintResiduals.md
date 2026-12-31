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

The native constraint adapter currently computes a binary64 distance and then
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
document using independent 256-digit Decimal roots. They verify the original
tolerance and actual convergence, never substitute expected coordinates into
the request or accept the product's own residual vector as a reference.

No result is claimed before this unchanged-product baseline runs.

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
`script/run_reference_checks.py`. The new 17-case residual script will be
registered with its verified correction. No extra complete Mac run is requested
here; the integrated native validation remains a separate required gate.
