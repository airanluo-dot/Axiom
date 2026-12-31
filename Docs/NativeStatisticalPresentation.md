# Native statistical expression presentation

Target: Axiom 0.1.0 Beta 1. Branch: `codex/native-statistical-presentation-20261231`.

## Actual implementation

The graph canvas, formula-review preview and inspector consume the shared
`MathStatisticalPlot`, `StatisticalPlotGeometry` and `WorkspaceStatisticalPlotter`
from the statistical-expression implementation. Histogram polygons, exact-position
stacked dots, quartile/whisker segments and isolated outlier dots use the existing
native plot-color and clipping adapters. The display does not recompute bins or
classify outliers from already-rounded coordinates.

A fixed statistical plot is analyzed as observations and chart metadata. A point
still shows coordinates and permitted movement, and an ordinary graph still uses
the existing mathematical feature analysis. Width-list families retain their
original member paths, failed-member diagnostics and object colors.

Colors are resolved on original geometry before viewport clipping. Clipped-out
polygons keep their slots; no later polygon inherits an earlier polygon's color.
Shared context preparation is reused by routing and interaction analysis, avoiding
a second evaluation of document definitions when choosing a plot kind.

## Verification status

Actual source `e4f812839ca9a34f00fc790f8b9c47670eb5d920` passed [focused Linux CI](https://github.com/airanluo-dot/Axiom/actions/runs/52948206794): 66 XCTest, including six new adapter regressions, and actual CLI/MCP 27 expression, 32 list-control and 39 fence cases. [Original evidence](Evidence/NativeStatistical-e4f8128-Summary.json) identifies the exact source and artifacts. The statements below distinguish that portable result from still-pending native visual execution.

The original source-only candidate had no local compiler result. The combined
Linux source now has [86 selected XCTest results and actual interface checks](Evidence/Cloud-StatisticalExpressions66.json).
Mac SDK compilation, interactive chart review and physical acceptance remain pending.

The focused Linux workflow checks the actual dependencies, helpers and selected
native app adapters. Six new regression methods exercise actual shared results,
point/function inspection, scalar/family previews, exact outlier topology and
colors through clipping. Existing statistical and student-workflow cases remain.
Independent 27-case CLI/MCP references, 32 list-control and 39 exact-fence cases
run even if an independent test assertion fails. Actual XML and receipts identify
the source SHA and fingerprint. A target-specific source parse is syntax-only.

After these checks, the combined Apple Silicon macOS 27/Xcode 27 run must compile
the SwiftUI views and inspect visible bars/dots/boxes and inspector labels.
Neither Linux helper success nor source parsing is native visual acceptance.
The original 358 requirement IDs and all pending acceptance remain unchanged.

## Reproduce

```bash
python3 script/build_native_math.py --check
python3 script/verify_swiftmath.py
python3 script/version.py
swift build --product axiom
swift build --product axiom-mcp
swift test --parallel --filter 'NativeStatisticalPlotTests|NativePlotSeriesTests|NativeStudentPlotWorkflowTests|StatisticalPlotExpressionTests|StatisticalPlotWorkspaceTests'
python3 script/test_statistical_plot_expressions_reference.py
python3 script/test_list_control_reference.py
python3 script/test_statistical_plot_fences_reference.py
```
