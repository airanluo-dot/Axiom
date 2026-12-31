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

The current focused candidate inherits the complete `7eb6bee628b1bf4382f511b72743296cc3e4f353` cloud tree, including the original configuration/export implementation, the exact bin corrections, document-list registration, primitive block-ID forwarding, structured selection diagnostics and native point readout. It preserves the existing four persistence XCTest methods and adds six document, eight independent automation-contract and four native-adapter methods. Its first actual Linux run is recorded below; native SDK and window validation are separate.

The cloud checker strengthened the ambiguous-source error case: it now checks CLI/MCP envelopes and the two exact conflicting field names. It did not change the 17 fixture entries or mathematical/SVG references. The focused job retains that stronger checker and separately replays the original checker bytes from `db9e540`, requiring SHA256 `7c0c77f30f8d0835e1e6213036f0eef7030e81a1b3ae2e3ee134d46d479dbfef`. Both receipts are preserved independently.

New contract controls include omitted/partial defaults, unknown nested fields, exact source and option roundtrips, undo/redo, failed-save/export atomicity, selected block identity, replacement rather than merging of explicit request options, collapsed whisker palette order, lazy unselected data and cancellation. A callback counter also checks that color evaluation uses the already evaluated data definitions instead of creating a second workspace engine.

Statistical summary values use ordinary system Text controls with identifiers under `workspace.analysis.statistical.`: `kind`, `count`, `binCount`, `binWidth`, `scale`, `position`, `q1`, `median`, `q3`, `lowerWhisker`, `upperWhisker`, `outlierCount`. No custom accessibility label or selectable-text modifier is attached to these values; the separate native point readout remains unchanged.

The Linux job parses the macOS-only view source but does not type-check Apple SDK APIs, produce native PNG/PDF evidence or exercise a window. Those gates and real settings interaction remain pending for the main thread's combined Mac validation.

## Shared color-context regression and targeted correction

The first independent integration, `eed97bbfe86b25339be4de1773aafffa09444938`,
ran at https://github.com/airanluo-dot/Axiom/actions/runs/52952789169 (job
163946285739). Both the unchanged original 17-case checker and the newer,
stronger error-envelope checker passed **17/17 per helper**. The 27 expression,
36 binary64 edge, 48 bin projection, 32 lazy-control, 39 fence and 60 editable
format controls also passed. All 149 selected XCTest methods compiled and ran;
148 passed. The only failed method demonstrated that sample and object color
formulas each recreated the document engine, executing `L=observations()`
twice and coloring the first geometry from the second observation list.

The complete 1889982-byte job log, both raw fixed-17 protocol receipts and the
actual failure context are permanently retained in
`Docs/Evidence/StatisticalPlotPersistence-Context-*`, evidence commit
`ee707d2694494daffd62a8a9d40abd5c970f4abc`. This is a product failure found by
the new regression, not an SDK compilation or verifier setup failure. Its
source fingerprint is `02672995e314adc9d427fc3c70393152fd9c554afdc6bdcf5a710c5f4b0a22c6`.

The targeted correction adds an optional prepared workspace engine to the
existing shared sample/object color resolvers. The 2D export and native
statistical, curve, inequality and primitive routes pass their actual prepared
engine. Callers that have only standalone geometry keep the existing default
preparation. Color expressions still execute with their original evaluation
counts and coordinate dependencies; the change only prevents definitions from
being replayed. Color-before-clipping, absent members, original object paths,
empty segments, polygon palette offsets and collapsed-whisker policy are
unchanged.

Four additional portable native-adapter regressions require the initial
definition result for both sample and object scopes, covering all four 2D
routes. The original failed export method and its expectations are unchanged.
The actual correction results are recorded below. Native windows, settings
interaction, PNG/PDF pixels and the remaining complete Beta 1 acceptance still
require the main thread's combined authorized Mac run.

## Actual corrected Linux result

Product source `260cbb6c9dbf2834ff64cf5a79cf059d7d69ab13` completed successfully:
https://github.com/airanluo-dot/Axiom/actions/runs/52953764671,
job `163949512048`. Locked native dependencies, SwiftMath/version metadata,
actual CLI/MCP builds and every selected check succeeded.

- **169 XCTest methods passed, zero failures and zero skips.** This retains all
  149 methods from the failed context run, adds four 2D native-adapter context
  controls and four existing primitive-color controls, and preserves the
  latest cloud's 12 document-file operation tests.
- Both the unchanged original checker and the newer strict error-envelope
  checker passed the same **17/17 fixed cases in CLI and MCP**, in separate
  complete receipts. Neither the fixed fixture nor any mathematical tolerance
  changed.
- The original 27 statistical-expression, 36 binary64-bin edge, 48 projection,
  32 lazy-control and 39 exact-fence cases passed, as did 60 format controls.
- Source fingerprint:
  `700a59422f3a6bed92761a48fe271f86d8a6a86264384c08ebc0682d4a1ee739`.
  The runner reported no source worktree changes.
- CLI SHA256:
  `ddb470e188873e5a39089e4e2865b649f182f6981da8332be97a28fd6b950e93`.
  MCP SHA256:
  `cd1aeff71f1b88ba70c9502458ba3b04226fe6807ee9820e1a25957f8bcaffa7`.

Permanent corrected artifacts are `StatisticalPlotPersistence-Context-After.json`,
`StatisticalPlotPersistence-Context-OriginalChecker-After.json`, the complete
`StatisticalPlotPersistence-Context-After.log` and its summary in
`Docs/Evidence/`. The GitHub artifact is `18325098697`, digest
`d9285b6a1ee645408553b4ed1ad5f82c2eac635de65bdfffe08778261f65252e`;
the stored log is 1894591 UTF-8 bytes.

The existing `script/run_reference_checks.py` already registers
`test_statistical_plot_persistence_reference.py` (17 per helper), along with
the expression, bin, fence, lazy and format suites. For an explicit directory containing both named executables, use:

```sh
python3 script/test_statistical_plot_persistence_reference.py --binary-dir /absolute/path/to/helpers --output artifacts/statistical-persistence/ReferenceResults.json
```

The settings summary identifiers remain `workspace.analysis.statistical.*`.
Portable adapter results do not substitute for actual native settings
interaction, accessibility or PNG/PDF pixel verification. Three-dimensional
workspace/color preparation is a separate follow-up and is not claimed by
this 2D result.

The directory must contain both `axiom` and `axiom-mcp`. The actual parser accepts
`--binary-dir` and `--output`; it does not accept separate `--cli`/`--mcp` flags.
This command correction changes only documentation, not the already executed
workflow, either retained checker, or any test result.
