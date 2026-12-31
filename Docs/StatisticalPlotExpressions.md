# Statistical plot expressions

## Scope and sources

The fixed source baseline is `fb3871ec388137ec46fe5ef7e9f111a40042d5de`. Existing statistics/table-chart/SVG/Core Graphics implementations and the exact box-fence regression are retained. This task connects ordinary shared-engine `histogram(list[,width])`, `dotplot(list[,width])` and `boxplot(list)` expressions to structured values and actual shared plot geometry; it does not replace statistical data with a scalar list or duplicate a numerical implementation in the UI.

Public behavior was checked against the official [Supported Functions](https://help.desmos.com/hc/en-us/articles/212235786-Supported-Functions) and [Data Visualizations](https://help.desmos.com/hc/en-us/articles/360022405991-Data-Visualizations) documentation. Histogram and dot-plot width defaults to 1, centered on integer multiples of that width. Histogram defaults to count; dot plots default to original horizontal coordinates. Box plots use Moore–McCabe quartiles, excluding the middle observation of an odd-length sample, with default vertical offset 1 and height 1. The existing Axiom half-open edge rule and stable within-bin ordering are explicit local conventions because the public guide does not define those ties.

The baseline adds 27 frozen CLI/MCP requests and their independent rational/geometry expectations. Sources are unchanged. The required behavior includes user-function overrides, explicit builtin access, list families, width broadcasting, document list bindings, lazy unselected branches, validation errors and existing statistics/ordinary-curve controls. Exact bin-edge and box-fence samples retain their original rational input before classification. The checker uses Python Fraction only as a development reference; the product has no Python runtime.

## Verification status

The actual Linux baseline `f8742bea03ee228623ca337174ba34b6b6ca57cc` completed in [run 52944312073](https://github.com/airanluo-dot/Axiom/actions/runs/52944312073): all 26 existing statistical XCTest methods passed, both original reference suites passed, and the new CLI/MCP suite was 5/27 for each helper. Twenty-one requests returned the actual missing-function error. The `document-list-binding` request omitted a required test-block metadata field and failed decoding before mathematics; it is a separate fixture-preparation defect, not a mathematical failure. Its original bytes remain in the raw Before evidence, and only that metadata will be corrected. Full requests, responses, resource/binary hashes and raw job output are saved under `Docs/Evidence/StatisticalPlotExpressions-Before*`. The branch workflow also executes the original 32-case list-control reference and 39-case fence reference independently. The original fence evidence remains permanently committed at `d4dc1695044009f8bd1c0edf09e66e622abc47b6`.

The native Plot2DView and AppKit trace bridge are owned by the main integration thread. No new Mac workflow is started here. A successful shared geometry/CLI/MCP result will not establish native image, keyboard, accessibility or full PLOT2-017/018/019 acceptance; the original complete Beta 1 target remains pending.

Reproduce with actual built helpers:

```sh
python3 script/test_statistical_plot_expressions_reference.py --binary-dir .build/debug --output artifacts/statistical-plot-expressions/ReferenceResults.json
```

## Shared implementation and limits

The implementation adds a validated MathStatisticalPlot value and the three ordinary builtins. The first argument is one data list; only histogram/dotplot widths broadcast. User functions retain their ordinary override precedence, while builtin(...) selects the registered constructor explicitly. No part of the descriptor generates an image, samples a graph or starts a device.

Original exact/real observations survive the value, action-source and document encoders. Exact rationals and represented binary64 values use GMP rational classification before final MPFR-backed binary64 projection. The existing statistical algorithms share counting, stable within-bin sorting, exact Moore–McCabe fences, whisker selection and finite geometry checks. StatisticalDataMarks also supplies both the existing table SVG/Core Graphics scene and ordinary graph world coordinates. No UI contains an independent statistics algorithm.

The public preparation contract is:

- WorkspaceStatisticalPlotter.prepare(source:document:mathModules:maximumComponents:) returns WorkspacePlotPreparation, retaining the actual engine and optional component plan.
- prepared.statisticalPlan and matches(plan) inspect structural types only; they do not probe coordinates, run callbacks, draw random values or evaluate an unselected branch.
- series2D(plan:options:maximumEvaluations:maximumVertices:) produces PlotSeries<StatisticalPlotGeometry>. Each successful member retains its original source, TableChartResult and Region2D.
- regionSeries(series) maps retained regions without changing path, error or diagnostic metadata. Existing native color/stroke/point renderers consume that result.
- The existing primitive, curve, region and interaction-description paths accept an optional preparedEngine to reuse the original document definition evaluation.

plot2d auto-selects known statistical descriptors; kind=statistical provides an explicit runtime-checked route for opaque functions. statisticalOptions reuses center/left alignment, count/relative/density height, exact/binned dot positions, outlier inclusion and box offset/height. Constructor defaults follow the verified public feature conventions; supplemental rendering defaults reuse the existing Axiom table-chart contract. Coordinate-dependent data must first be bound as actual observations; the router does not invent a sample point to determine data.

The bounded contracts are 100000 observations, 100000 bins, the existing 100000-digit exact arithmetic budget, at most one million aggregate observations in a width family, 1024 plot components, and a configurable retained-vertex/evaluation budget. Nonzero values below finite binary64 output range, unresolvable bin edges/centers, unresolvable box heights, cancellation and exhausted resources remain explicit errors. Display-coordinate rounding never decides exact bin/fence membership. Empty bins remain in the mathematical result without positive-area bars.

The original baseline document test omitted the required MathBlock.title field. The only fixture correction adds "Data list" as that title; its expression, all 27 expected mathematical results and every other request are unchanged. The original malformed request remains in Before.json and the baseline fixture at f8742bea.

## Initial product checkpoint (superseded by the actual runs below)

At the initial product checkpoint, the new source and 20 focused XCTest methods were committed for actual Linux compilation and reference execution. They remained unverified until the actual runs below. The registry includes test_statistical_plot_expressions_reference.py (27 cases per helper), and the branch keeps the original 32 lazy-control and 39 fence cases unchanged. Native Plot2DView/NativePlotWorkflow hooks, real pixels and user interaction remain the integration thread's next native validation work; no full PLOT2 acceptance is claimed.

## First product run (test-build failure retained)

[Run 52946733974](https://github.com/airanluo-dot/Axiom/actions/runs/52946733974), source `922147831e18e6c345ad062b5b750b3a8e126a69`, built the actual CLI/MCP successfully. All 27 new requests passed through each interface, as did the original 32 lazy-control and 39 fence cases. The whole run failed: four newly added XCTest calls omitted the existing required `componentPlan(..., independentVariables:)` argument, so no XCTest method executed and no tests.xml existed. The full log, successful raw helper responses and compile diagnostics are retained as FirstProduct evidence. The next commit only supplies the missing empty independent-variable sets in those tests; every expression/expected value and all product Sources remain unchanged. The original product validation remains incomplete until the corrected XCTest build/run succeeds.

## Actual shared verification

Source `c3e869fbb89e352a970df1769db75d69f0cd6642` passed [run 52947390962](https://github.com/airanluo-dot/Axiom/actions/runs/52947390962), [job 163928253160](https://github.com/airanluo-dot/Axiom/actions/runs/52947390962/job/163928253160). All **46 XCTest methods** executed without failures or skips (26 original + 20 new). The fixed new CLI/MCP reference passed **27/27 for each helper**; the unchanged 32-case lazy-control and 39-case fence references also passed. Actual helper/source identity, dependencies, schema mirroring and version checks succeeded, with a clean worktree and no reference verification issues. The source fingerprint is `898e64a59539c1f71424a3b05bf2babb7c70efcc4c27fc5151fb51dff0818fc1`; the unchanged corrected fixture is `3d73979fa1d67ee8cfdcdcd8f5d36a9debfb369109911a9ebfddbe4f4cb726c2`.

Complete After.json/After.log/After-Summary.json are saved in Docs/Evidence. This is Linux Swift 6.2, x86_64, Build 66; it is not Mac compilation or pixel acceptance. Main-thread native routing/pixel tests are still pending.

A subsequent review identified a separate legacy Double-bin error outside these 27 cases. The actual baseline da9066e reproduced eight direct-statistics/table failures per helper while all typed expression controls passed. The targeted 4ead1533 correction reuses the exact grid for binary64 inputs; actual run 52949897660 passed all 50 selected XCTest methods, all 36 new edge cases through each helper, and the unchanged 27/32/39 groups. See [StatisticalBinEdges.md](StatisticalBinEdges.md) for the independent proof, immutable fixture hashes, original failures and complete after evidence. These focused numerical results do not establish native pixel or complete histogram/dot-plot acceptance.
