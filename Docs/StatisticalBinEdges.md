# Original binary64 statistical bin boundaries

This record covers the width-based histogram and dot-plot APIs, the table-chart adapter and statistical expression plots. It does not certify native pixels or the complete PLOT2-017/018/019 requirements.

## Fixed baseline

The product baseline is `58cfc9d5356e473aa4851780380cfb295ceea97e`, whose statistical expression implementation was actually checked at source `c3e869fbb89e352a970df1769db75d69f0cd6642` in [run 52947390962](https://github.com/airanluo-dot/Axiom/actions/runs/52947390962). That run passed 46 selected XCTest methods, 27 cases through each real helper, the original 32 lazy-control cases and 39 box-fence cases. Those suites did not include the binary64 edge cases below.

The new baseline adds four public-API XCTest methods and 36 fixed CLI/MCP cases without changing product sources. Its execution result has not yet been obtained. The cases cover six original binary64 datasets, both histogram and dotplot, and all three shared entry points: `statistics`, `statistics.chart` and `plot2d`. Original 27-expression and 39-fence fixtures remain unchanged.

## Exact boundary and independent reference

The binary64 value written as `0.2` is exactly `3602879701896397 / 2^54`. Its centered bin at index 2 has upper boundary `(5/2) * width = 1/2 + 2^-55`. The original binary64 observation `0.5` is strictly below this boundary, even though the projected display edge rounds to `0.5`. Observations `[0.4, 0.5]` therefore belong to the same bin.

The analogous left-aligned case uses binary64 width `0.1`: `5 * width = 1/2 + 2^-55`, so both observations belong to index 4. Negative mirrors and `0.5.nextUp` retain their mathematically distinct assignments.

The reference reconstructs the fixture's hexadecimal binary64 encodings as Python `Fraction` values, computes the integer floor and boundaries with exact arithmetic, then projects display coordinates once. It checks original source types as well as counts, indices, stacking and projected geometry. The expression route explicitly constructs ordinary real inputs; decimal exact inputs would test a different boundary.

No epsilon, tolerance widening, expected-answer injection or sampling is used. The frozen assignments are separately asserted before either helper is invoked.

## Reproduction

```sh
python3 script/build_native_math.py --check
python3 script/verify_swiftmath.py
swift test --parallel --filter StatisticalBinEdgeTests
swift build --product axiom
swift build --product axiom-mcp
python3 script/test_statistical_bin_edges_reference.py --binary-dir .build/debug
```

The branch-scoped Linux workflow also retains all 46 previous selected XCTest methods, 27 expression references, 32 lazy-control cases and 39 fence cases. Its artifact and log preserve complete new raw helper requests/responses, source identity, fixture hash, binary/resource hashes and all test failures. Native rendering remains the main integration task's separate Mac gate.
