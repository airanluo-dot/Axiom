# Original binary64 statistical bin boundaries

This record covers the width-based histogram and dot-plot APIs, the table-chart adapter and statistical expression plots. It does not certify native pixels or the complete PLOT2-017/018/019 requirements.

## Fixed baseline

The product baseline is `58cfc9d5356e473aa4851780380cfb295ceea97e`, whose statistical expression implementation was actually checked at source `c3e869fbb89e352a970df1769db75d69f0cd6642` in [run 52947390962](https://github.com/airanluo-dot/Axiom/actions/runs/52947390962). That run passed 46 selected XCTest methods, 27 cases through each real helper, the original 32 lazy-control cases and 39 box-fence cases. Those suites did not include the binary64 edge cases below.

The new baseline `da9066e8577f9e4fe676b966d6752b7e7b99bb95` adds four public-API XCTest methods and 36 fixed CLI/MCP cases without changing product sources. [Run 52949222376](https://github.com/airanluo-dot/Axiom/actions/runs/52949222376) actually executed all 50 selected XCTest methods: three new boundary methods failed, the fourth new control and all 46 existing methods passed. The real CLI and MCP each passed 28/36 edge cases; the eight failures were the two rounded-upper-edge datasets through direct statistics and table charts. All twelve expression-route controls passed. The original 27-expression, 32-lazy-control and 39-fence groups also passed. `verificationIssues` was empty. The cases cover six original binary64 datasets, both histogram and dotplot, and all three shared entry points: `statistics`, `statistics.chart` and `plot2d`. Original 27-expression and 39-fence fixtures remain unchanged.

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

## Targeted correction

The old binary64 grid first rounded the quotient and then compared the original observation against already rounded display boundaries. The original logs show `[0.4, 0.5]` split into two bins and the second binned dot moved to `0.6000000000000001` for centered width `0.2`.

Both width-based APIs now use the same existing `ExactStatisticalBinGrid`. Binary64 data and width enter it through `Rational(exactBinary64:)`; GMP integer division determines floor and membership before MPFR projects the final display coordinates. Typed exact inputs keep their original rational values. The shared histogram builder also projects density once from the original width. Boundary metadata now explicitly distinguishes unrounded membership from rounded display coordinates.

The 100000-bin limit, exact-integer index limit, cancellation checks, source order for equal observations, original dot values and signed zero remain. Unrepresentable geometry or nonzero underflow produces an explicit error. The separately documented `binCount` compatibility algorithm is unchanged. No tolerance, epsilon or fixed-case special branch was introduced.

The original 36 edge inputs, their exact expected assignments, four XCTest methods and all existing fixtures are unchanged in the correction. The correction has now passed the actual Linux run recorded below; the failed baseline remains in `Docs/Evidence/StatisticalBinEdges-Before.json`, its complete job log and the adjacent summary. This change is not native or complete feature acceptance.

## Actual corrected-source verification

Source `4ead1533b3fb40c43e9a83ea5c03b7fe265fbade` passed [run 52949897660](https://github.com/airanluo-dot/Axiom/actions/runs/52949897660), [job 163936679827](https://github.com/airanluo-dot/Axiom/actions/runs/52949897660/job/163936679827). All **50 selected XCTest methods** executed with no failures or skips. The frozen bin-edge suite passed **36/36 through the actual CLI and 36/36 through the actual MCP**. The existing 27-expression, 32-lazy-control and 39-fence suites also passed.

The new fixture and checker hashes are identical to the failed baseline: `4c639abe53ffff0b5ebbad6e89a3efda86b8b3b8f8192b5ecda4d1b508597039` and `388437fafbf26e068e2a4e22a5b91fb093792fe0b4795053e3ab1969b36ceee9`. Actual source fingerprint: `abc55550d35e72d1f48804b21d18a7454787710e361f0704c0efc536710cf25a`. The worktree was clean; all reference verification-issue arrays were empty. Dependencies, version/schema preparation and actual helper compilation passed.

The complete raw `After.json`, job log and `After-Summary.json` retain the exact source, requests/replies, binary/resource hashes and xUnit summary. [Artifact 18323548131](https://github.com/airanluo-dot/Axiom/actions/runs/52949897660/artifacts/18323548131) has SHA256 `29b18f95f5f016a23a38d3fba54bf832f20643a0635bebe1a1259de459be0c01`. Both complete base64 receipts decode from the log without deleting or changing lines.

This evidence is Linux x86_64 / Swift 6.2 / Build 66. It establishes these numerical and shared-interface regressions. Native statistical rendering, document configuration/export integration and complete product acceptance remain the main integration thread's separate work.

The unified reference runner now includes `test_statistical_bin_edges_reference.py`; it accepts `--binary-dir` and `--output`, with 36 fixed cases per helper. The original expression and fence suites remain separately registered.

## Integrated grid and density checks

The shared branch establishes the exact GMP reference path. The combined
implementation first checks a candidate bin by two fused multiply-add
residuals against the unrounded edges. It does so only when the neighboring
integer or half-integer factors are exact and the width makes each product
an integer multiple of the smallest subnormal. Otherwise, or if the
candidate fails, the exact floor decides membership. A projected midpoint
is computed from its original factor rather than two rounded edges.
Equal bin counts reuse the same single-rounding frequency and density.

[Combined findings and original failures](Evidence/Cloud-BinEdges66.json)
include 48 extra comparisons against Fraction across 24 datasets and the
original 36 checks in both helpers. Three runs of 100,000 observations on
each implementation returned identical numerical fields for all 1,001 bins.
