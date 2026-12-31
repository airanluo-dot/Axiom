# Statistical graph options and interchange

Single target: Axiom 0.1.0 Beta 1. This is a development candidate, not acceptance.

## Persisted data

MathBlock.statisticalPlot stores alignment, vertical scale, dot placement,
outlier display and box offset/height. It never copies observations or bin width
out of the original source expression. An omitted object preserves the original
defaults. The shared schema is mirrored into installed resources; incomplete
objects use documented defaults, invalid enumerations or unresolvable box
dimensions are reported.

The native inspector edits these values, and the canvas and statistical details
read the same configuration. Existing document edits provide the ordinary undo
and autosave path. These native controls require actual macOS validation.

## Shared interfaces and exports

plot2d accepts exactly one expression or blockID. A block ID must select a plot2D
block in the supplied document. It uses that block's statistical configuration
and document viewport unless explicit bounds are supplied. Explicit
statisticalOptions replace the entire stored option object for this request;
missing fields in that explicit object use API defaults. No request mutates the
supplied document.

SVG and native PNG/PDF use the same original statistical geometry and colors.
Color evaluation retains original vertices before clipping. A zero-length
whisker does not become a new observation dot; its original vertices remain
available for stable color assignment. Editable JSON, Markdown, LaTeX and
MathML preserve the complete source and options.

## Evidence and next commands

The actual pre-implementation baseline is source
db9e540cb902ae8e7ae37ba210a61a56c48f70c9, run
https://github.com/airanluo-dot/Axiom/actions/runs/52949535331.
Its product source is identical to e4f812839ca9a34f00fc790f8b9c47670eb5d920.
The fixed 17-case-per-helper suite checks real SVG coordinates and saved/reopened
documents; no user data or expected rendering is injected into the product.

This candidate is saved before its tests have run. The root local execution
service is unavailable. Actual baseline receipts, targeted XCTest and protocol
results must be preserved separately, then the combined native app/exports/UI
must run on the authorized Apple Silicon environment. Physical acceptance and
all 358 original final requirement states remain pending.

Commands after checking the locked native dependencies and SwiftMath:

- swift build --product axiom
- swift build --product axiom-mcp
- python3 script/test_statistical_plot_persistence_reference.py
- python3 script/test_statistical_plot_expressions_reference.py
- python3 script/test_statistical_bin_edges_reference.py
- python3 script/test_format_roundtrip_reference.py

## Combined editor and protocol checks

The exact initial Linux baseline passed 0/17 checks per protocol. The first
candidate returned 16/17. Both adapters rejected conflicting blockID and
expression fields, but the generic operation_error could not identify the
conflict. Both now publish invalid_argument with the exact two argument names.
Selecting a line or polygon by block ID now forwards its source into the
primitive renderer. The ordinary function and statistical routes keep their
stored viewports. The [combined results](Evidence/Cloud-StatisticalFiles66.json)
include 17/17 checks in each helper, 12 generated SVGs and eight editable
exports as well as the untouched failed inputs. The native settings still
require window interaction on Mac.

## Independent focused integration

The original `db9e540` run completed with **0/17 per helper** and no verification-identity issue. The full 248743-byte receipt and 503276-byte job log are permanently saved as `StatisticalPlotPersistence-Before.*` at commit `3e6cd469b41a36874f7e144a948a474fb4888e5d`. That baseline contained real empty/default SVG failures and rejected the unknown saved option field; it was not a test setup failure.

The current focused candidate inherits the complete `7eb6bee628b1bf4382f511b72743296cc3e4f353` cloud tree, including the original configuration/export implementation, the exact bin corrections, document-list registration, primitive block-ID forwarding, structured selection diagnostics and native point readout. It preserves the existing four persistence XCTest methods and adds six document, eight independent automation-contract and four native-adapter methods. Actual compilation and execution of this integration are pending.

The cloud checker strengthened the ambiguous-source error case: it now checks CLI/MCP envelopes and the two exact conflicting field names. It did not change the 17 fixture entries or mathematical/SVG references. The focused job retains that stronger checker and separately replays the original checker bytes from `db9e540`, requiring SHA256 `7c0c77f30f8d0835e1e6213036f0eef7030e81a1b3ae2e3ee134d46d479dbfef`. Both receipts are preserved independently.

New contract controls include omitted/partial defaults, unknown nested fields, exact source and option roundtrips, undo/redo, failed-save/export atomicity, selected block identity, replacement rather than merging of explicit request options, collapsed whisker palette order, lazy unselected data and cancellation. A callback counter also checks that color evaluation uses the already evaluated data definitions instead of creating a second workspace engine.

Statistical summary values use ordinary system Text controls with identifiers under `workspace.analysis.statistical.`: `kind`, `count`, `binCount`, `binWidth`, `scale`, `position`, `q1`, `median`, `q3`, `lowerWhisker`, `upperWhisker`, `outlierCount`. No custom accessibility label or selectable-text modifier is attached to these values; the separate native point readout remains unchanged.

The Linux job parses the macOS-only view source but does not type-check Apple SDK APIs, produce native PNG/PDF evidence or exercise a window. Those gates and real settings interaction remain pending for the main thread's combined Mac validation.
