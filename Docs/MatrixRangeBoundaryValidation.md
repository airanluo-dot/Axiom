# Matrix range projection boundary checks

These checks extend the existing original-input replay in `cd9e00a8bcbfb90c0081e6a713f5e81defefe560`; they do not introduce a second elimination implementation.

## Exact references

For the binary64 input
`A = [[2^-1022, 2^1023], [2^-1022, 0]]` and `b = [0, r]`, the exact solution is
`x = r * 2^1022`, `y = -r * 2^-1023`.

| Right side r | Exact x | Exact y | Required public outcome |
| --- | --- | --- | --- |
| 2^-51 | 2^971 | -2^-1074 | Preserve the smallest nonzero coordinate and an exact zero residual |
| 2^-52 | 2^970 | -2^-1075 | Explicit unsupported_operation range error |
| 4 | 2^1024 | -2^-1021 | Explicit unsupported_operation range error |

The rectangular control repeats the second coefficient row but uses right sides
`2^1023` and `1`. These equations are inconsistent. Classify them before projecting
any unrepresentable partial coordinate.

Two XCTest methods exercise those boundaries, plus the corresponding consistent
rectangular system. Four actual CLI/MCP cases are appended to
`Docs/ValidationCases/MatrixRange.json`. The prior 120 cases are retained.
The existing checker compares representable solutions with exact Python Fraction
products over the original binary64 input bits; no tolerance is increased.

## Execution status at this source checkpoint

Prepared against `3e569da64e28916365fac703b844c4c2f2bc3aef` (Build 64). Root's execution environment is offline.
No new Swift test, binary execution, or native result is claimed by this commit.
The separate Build 64 CI run is
https://github.com/airanluo-dot/Axiom/actions/runs/52914142268
and does not include these four new cases.

After integration, run:
```sh
python3 script/build_native_math.py --check
python3 script/verify_swiftmath.py
swift test --parallel --filter MatrixRangeReplayTests
swift build --product axiom
swift build --product axiom-mcp
python3 script/test_matrix_range_reference.py
```

The original wrong Build 63 responses are retained at
`codex/numerical-reproduction-20261231:Docs/Evidence/NumericalRisk-Build63-Before.json`.
Their actual run is https://github.com/airanluo-dot/Axiom/actions/runs/52912879255.
All 358 original requirements remain pending final acceptance.

## Integrated Linux verification

[Original parallel commit](https://github.com/airanluo-dot/Axiom/commit/fcd7c0898d46b99d2286c3922c1d7644c1a03c62)
was merged with the graph and radian work. The reference generator now
recreates the four additions, with byte-identical output. Both rebuilt
helpers returned −2⁻¹⁰⁷⁴ and zero residual on the smallest representable
case, explicit range errors for −2⁻¹⁰⁷⁵ and 2¹⁰²⁴, and no solution on the
inconsistent rectangular system. See [results](Evidence/Cloud-MatrixBoundary.json)
and [raw responses](Evidence/Cloud-MatrixBoundary.zip). Darwin remains open.
