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
