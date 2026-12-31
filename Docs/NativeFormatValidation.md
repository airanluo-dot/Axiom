# Native PNG/PDF interchange validation

This is a bounded native-format verification checkpoint for the existing Axiom project. The original 358 requirements and final acceptance remain pending. It does not establish native UI autosave, accessibility, all visual rendering, or release readiness.

## The portable baseline and the preserved fix

The original fixed fixture and checker were introduced at [a81101d41722b642d7f1f874b2c8c8cd87dab5db](https://github.com/airanluo-dot/Axiom/commit/a81101d41722b642d7f1f874b2c8c8cd87dab5db). The actual Ubuntu run [52925129824](https://github.com/airanluo-dot/Axiom/actions/runs/52925129824), job 163854322276, built both real helpers and failed **22 of 60** flows. The failures exposed CSV/TSV combining-scalar boundaries, quoted content BOMs, and the interoperable representation of a single empty cell. The original source fingerprint was `f677674c75a54f79e153ef3a59e6ddcac7ac4ef9779f2fe6924c5912b455a48f`; the original artifact 18313172996 was 355553 bytes, SHA256 `55dbdf3df90e570b2877cef14089b1737a40ec31350d3fdb63684449b04a61fc`. These were Linux interface results, not PNG/PDF rendering results.

The parallel repair in a54d38fc02998907726be07201b61141913302d4 is retained. At cc0ff3d9bea66551ced6d7538384d0a7cb4b48f2, both original files still have exactly the same Git blobs as a811:

| File | Original and current Git blob |
| --- | --- |
| Docs/ValidationCases/FormatRoundtrip.json | 23c1324f5be33c7f8546992f097f5af4708e84d5 |
| script/test_format_roundtrip_reference.py | edb593de97a5e124d3a158c88c0f6734ef39eef8 |

No original input, expected value, operation phase, or check was removed. The new Unicode-scalar codec and its five dedicated XCTest methods already belong to that parallel repair and are not rewritten here.

[Cloud-FileRoundtrips.json](Evidence/Cloud-FileRoundtrips.json) and [its raw archive](Evidence/Cloud-FileRoundtrips.zip) record the subsequent **60/60** portable flows, **82 XCTest and one Swift Testing case**, 10 formula-context cases, and the separate 15400-cell generated comparison. That is the saved Linux pre-push result for source fingerprint `b54d2658ab6994dd2ca59b0fb0d9b2cb6de7faf4e1c6ae75345157e35a338bcc` with parent e53f40a42eebb4645a1a18911da0af4018b7fa2b, not a newly executed CI result for this checker. The raw archive is 773227 bytes, SHA256 `4cefe77bb3350c33e470b011ba95d18db5b19c137f67c7aa351f4b6f00768708`.

## New actual native gate

Run after building the real macOS application and both installed helpers:

```sh
python3 script/test_native_format_roundtrip.py --app dist/Axiom.app
```

Alternatively, `--binary-dir` selects a real already-built helper directory. There is no build or simulated product fallback. Normal mode requires an arm64 process on actual macOS 27, with the selected Xcode 27 and macOS 27 SDK. It records the actual system, architecture, Python, Xcode, SDK and Swift version transcripts. Intel, a translated verifier process, another macOS major version, a different selected Xcode/SDK, or an unavailable version probe fails explicitly. Non-Mac invocation exits nonzero with a failed receipt before any native call.

The script uses the existing CLI/MCP protocol harness and fixed original PNG/PDF inputs. It compiles `script/NativeFormatInspector.swift` using the selected Xcode SDK into its own artifact directory. The inspector imports ImageIO, Core Graphics and PDFKit, reads the actual exported file, saves the decoded PNG or every PDF page as a PNG attachment, and reports measured pixel colors, coordinates, bounds and actual selectable text. It never writes product output or edits the input document.

There are exactly **12 required flows**, six in each direction (CLI writer/MCP reader and MCP writer/CLI reader), with **18 required native inspections**:

| Flow, repeated in both directions | Required observation |
| --- | --- |
| Original PNG to PNG | Original 8 by 6 input decoded; actual 1200 by 900 output retains all four color quadrants, their order and equal relative areas |
| Original PNG to PDF | Same actual color and position checks, with exactly one PDF page |
| Original two-page PDF to PDF | Both original page markers and nonblank output pages survive; PNG export of this same source must explicitly reject the one-page overflow without creating a destination |
| Mathematical graph to PNG | Actual colored pixels meet the fixed minimum extent and retain the fixed parabola shape and orientation across independent columns |
| Mathematical graph to PDF | Same pixel checks and exactly one PDF page |
| 120-line note | Oversize PNG explicitly fails while leaving an existing destination unchanged; PDF succeeds with both first and last line markers and multiple nonblank pages |

Every successful rendered PNG/PDF is imported through the other protocol, checked as an opaque image attachment with empty formula source and exact original output bytes, then explicitly saved through `document.save` and reopened through `document.open`. Original asset imports are also saved and reopened before rendering. Revision renewal is the only permitted document change. Response metadata must declare the correct scope, included block IDs, byte count, and noneditable, incomplete mathematical representation.

The graph pixel check assesses the actual decoded shape, orientation and fixed minimum extent. Its vertical direction is calibrated from the blue-minus-red centroid displacement in the same protocol direction's already inspected original PNG. The parabola must open in the opposite pixel direction: its vertex is visually below both ends. A vertically inverted parabola is rejected. The same 12 flows and 18 inspections are retained. Absolute plot-to-PNG/PDF pixel coordinates are not certified by this check. Exact sampled coordinates remain covered separately by the unchanged portable SVG reference, and that SVG result does not establish PNG/PDF coordinate accuracy. Neither check claims complete visual or mathematical acceptance.

The inspector rejects inputs larger than 64 MB, more than 32 PDF pages, raster dimensions above 4096 per axis, or more than 16777216 pixels per page. Native inspection has a 120-second process budget. Unknown formats, unreadable pages, blank images, missing color groups, incomplete operation phases, missing inspections, unexpected subprocess errors, mismatched helper versions, and changed source/helper/resource hashes fail the overall result. Independent flows continue after an individual failure; failures are not converted into skips.

All actual source and output files, saved documents, decoded page attachments, raw CLI/MCP requests and responses, inspector compiler output and helper/source hashes are retained under:

```text
artifacts/native-format-roundtrip/NativeResults.json
artifacts/native-format-roundtrip/runs/<unique-run>/
```

The original source fixtures are generated before calling the product. They are reference inputs, not fabricated exported files or substituted answers.

## Portable verifier controls

```sh
python3 -m py_compile script/test_native_format_roundtrip.py
python3 script/test_native_format_roundtrip.py --self-test
```

The self-test has 15 synthetic verifier controls: four valid observations (including the opposite native bitmap origin with a consistently calibrated graph) and eleven deliberate failures covering missing or reversed quadrants, wrong canvas size, blank/flat/linear or vertically inverted traces, nonfinite coordinates, missing PDF pages or text, and blank pages. It reports `nativeRenderingExecuted: false`. The branch-only focused Linux workflow also proves that normal mode fails on Linux before invoking a native API. These controls validate the gate and are never counted as product rendering or native acceptance.

The same focused job reads the existing Cloud-FileRoundtrips archive, validates its fixed SHA256/size and every manifest entry, and recomputes its recorded before/after counts. This replays saved evidence; it does not rerun the Swift tests or upgrade the historical source result into a current-source result.

The actual focused Ubuntu run [52931992318](https://github.com/airanluo-dot/Axiom/actions/runs/52931992318), job 163876853932, succeeded for source **221f2703d953f3af3c7be5cf8fc3d37f0642f422**. Python syntax compilation and all **13 verifier controls** passed. Normal mode on actual Linux exited **1**, recorded zero product cases, and explicitly required macOS. The separate archive readback checked all **186 manifest entries**, the 38/60 failing and 60/60 passing case inventories, the saved 82 + 1 xUnit cases and byte-identical original input/checker. These are newly executed checker and historical-evidence-readback results; no product Swift tests were rerun by this job. The [parsed actual stdout](Evidence/NativeFormatVerifier-221f2703.json) and [complete original job log](Evidence/NativeFormatVerifier-221f2703.log) are preserved. Artifact 18316640018 is 2678 bytes, SHA256 `0e8e85cc875951a9487e42285a907727b43e6b57c199fd25d202ae3ac2fc950f`.

A subsequent static review found that the initial shape check used an absolute quadratic coefficient and could accept a vertically inverted parabola. The corrected checker now uses the already measured source-PNG orientation, preserves all original controls and adds both a valid opposite-origin control and an explicit inverted-graph rejection. The new 15-control run [52932629971](https://github.com/airanluo-dot/Axiom/actions/runs/52932629971), job 163878928262, actually passed for source **6a94afa7268f4aa2597f46c71ce085685d3d3bf4**. The non-Mac gate again exited 1 and all 186 historical files agreed. Its [actual parsed stdout](Evidence/NativeFormatVerifier-6a94afa7.json) and [original log](Evidence/NativeFormatVerifier-6a94afa7.log) are retained alongside the earlier 13-control result. Artifact 18316122148 is 2678 bytes, SHA256 `669324ca62168f5e630184a2785c7612eececb90a5826ff35e26ba77c4db5528`. The later target-environment guard adds actual arm64/macOS/Xcode/SDK checks. Its source **95be0a2fc0620e6c933ea8b158150368a86a1375** passed [run 52932982645](https://github.com/airanluo-dot/Axiom/actions/runs/52932982645), job 163880102323, with the same 15 controls, expected Linux exit 1 and strict 186-file historical readback. Its [actual stdout](Evidence/NativeFormatVerifier-95be0a2f.json) and [original job log](Evidence/NativeFormatVerifier-95be0a2f.log) are preserved. Artifact 18316661040 is 2678 bytes, SHA256 `5a2dd3b019175389440308f3f41afb29cb7816bebd04f9f854c8f40483ab4c7d`. The Mac-specific version probes were not executed on Linux.

The new inspector has still not been compiled or executed on macOS. Swift SDK compatibility, native color conversion/orientation, real PDF selectable-text preservation, all 12 product flows, and physical acceptance remain pending.

## Integration by the coordinating thread

The unchanged `test_format_roundtrip_reference.py` is already listed in `script/run_reference_checks.py`; it runs the 60 portable text, table, attachment and SVG cases on both platforms. Keep that existing registration once. Do not add this new Mac-only script unconditionally to the portable suite.

Add the following command to the portable checker self-test step:

```sh
python3 script/test_native_format_roundtrip.py --self-test
```

After the existing distribution step succeeds, add an independent native step using the actual ID of that distribution step:

```yaml
- name: Verify native PNG and PDF files and saved readback
  if: ${{ !cancelled() && steps.distribution.outcome == 'success' }}
  run: python3 script/test_native_format_roundtrip.py --app dist/Axiom.app --output artifacts/native-format-roundtrip/NativeResults.json
```

Append `artifacts/native-format-roundtrip/` to the native always-upload evidence paths. The coordinating thread owns shared workflow edits and can use its separately verified network-denial wrapper; this checker and both helpers require no network calls.

FILES-026, FILES-028, FILES-029 and associated format rows receive narrowly described evidence only after an actual successful Mac run. FILES-024 native SVG display and general vector import semantics, FILES-009 actual UI autosave, native visual/accessibility acceptance and the complete original product scope remain open. No tag, installer publication, signing or notarization claim is authorized by this checkpoint.

## Combined workflow

The PR and release workflows now require all twelve native interchange
flows on the packaged helpers. The inspector checks the bundled schema and
version resources in `Contents/Resources` before and after the run. Output
files, rendered pages and source data are retained in a dedicated native
format artifact, separate from the executable inspector. The compact native
evidence also includes `NativeResults.json`. A Linux run with
`--app dist/Axiom.app` must fail before invoking ImageIO or PDFKit.
