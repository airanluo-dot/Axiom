# Build 67 point readout: actual failure and host lifecycle comparison

Source under test: `7eb6bee628b1bf4382f511b72743296cc3e4f353`; GitHub's actual PR checkout: `167527a95b0ff98939e7d5c4b440c1e97d31e1d1`. Their source trees are identical, `23085132393f66832729efee08b3b72f9c79e4a5`.

The actual [Mac job 163943342003](https://github.com/airanluo-dot/Axiom/actions/runs/52951897364/job/163943342003) failed. Its complete original log contains two failed NativePointReadoutTests methods and 99 assertion failures: lines 16 (1), 23/24/25 (16 each), 33/34 (1 each), and 58/59/60 (16 each). All 32 original hosted AX observations report `visited=1, readouts=[]`. The original selected coordinate range assertion passed; writing that selection returned false, and the resulting string was nil. These are observations, not yet a proven common cause.

The same packaged application passed its independent native student UI runner, including the actual point AX label/value queries. This does not prove the component probe or clipboard works. The raw full-run evidence is maintained separately by the Build 67 evidence task.

## Diagnostic comparison, not a product repair

The product readout source remains unchanged. All original two methods' XCTest assertion lines, expected labels/values, 120-digit precision input, signed zero, selection range, and repetition counts remain unchanged.

A focused real Mac comparison runs those same two methods with:

1. The original probe lifecycle.
2. Ordinary public AppKit application launch (`setActivationPolicy(.regular)`, `finishLaunching()`, `activate()`) and event dispatch before the existing hosted Form is queried.

Each process records actual window visibility/focus/occlusion, frame sizes, AX children, native field state, selected editor content and writable types, plus a separate explicitly declared unique-pasteboard control. No AX children or expected values are injected. No private accessibility enablement is used. Product code and SDK binaries are unchanged. The initial failure is retained even if the second invocation passes.

This is a diagnostic candidate and has not yet run. It does not establish a fix, a physical Mac result, VoiceOver acceptance, or release readiness. The two original assertion sets will remain a required gate.

Apple documents [finishLaunching](https://developer.apple.com/documentation/appkit/nsapplication/finishlaunching()) as part of the normal application run lifecycle. [NSTextView.writeSelection(to:types:)](https://developer.apple.com/documentation/appkit/nstextview/writeselection(to:types:)) declares its requested pasteboard types before writing; a missing explicit declareTypes call in the original test is therefore not assumed to be the cause.

## Actual focused Mac result

The [focused run 52958617733](https://github.com/airanluo-dot/Axiom/actions/runs/52958617733/job/163965676133) completed **failure** for source `99153d6d9e54e6910e9e8b01702cbcbcdec467a9`. Both phases produced two actual XCTest methods, both failed, zero skipped. The original and completed-launch phases are separate executions of the same two methods, not four distinct methods. The original assertion lines are byte-identical; observational reads were added before them.

Both phases retained actual `editorString="(1, 2)"`, `selectedRange={0,6}`, and `writablePasteboardTypes=["NSStringPboardType"]`. The independent, explicitly declared unique-pasteboard write/read control succeeded in every observation. The test's requested `public.utf8-plain-text` type is absent from that editor's advertised write types; this distinguishes an unsupported low-level type request from absence of a selected string or a broken system pasteboard.

Completing public AppKit launch changed activation policy from 2 to 0, but the actual process remained inactive; its window was not key or visible in occlusion state. The host's AX children remained empty, and the native field's observed role remained AXUnknown. Calling activate is not evidence that activation occurred. These results do not prove that a real running application has the same AX state.

Unchanged original results and complete job log are retained in `Docs/Evidence/NativePointHost-99153d6.json` and `Docs/Evidence/NativePointHost-99153d6.log`; the summary identifies the original artifact (34,127 bytes, SHA256 `3cd788c1b633bd945c9501279e042476f941da7bca4195bc2ce74da157d15ec8`). The previous 99 original Build 67 assertion failures remain preserved. The raw receipt indexes each original XML/log with its actual SHA256. No product repair or acceptance pass is claimed.

## Real app-hosted follow-up candidate

The next candidate keeps both existing methods and every existing assertion. Its only import adaptation selects `AxiomMac` when compiled by the native application test target and `AxiomApp` in SwiftPM. The same source file can therefore be compared in both hosts; neither old method is excluded.

One separate method requests the real editor's own `writablePasteboardTypes`, records returned types and bytes through the native pasteboard, and still requires the same standard plain-text string and NSString-object readback. It does not write the expected coordinate string to that pasteboard. The original unsupported-type request remains in the original method until the new control actually establishes the correct contract.

When a runner supplies `AXIOM_POINT_PROBE_LOG_DIRECTORY`, observations are also written to uniquely named per-process JSON files so successful parallel XCTest output suppression cannot hide them. Failure to preserve a requested record is a test failure. These are actual observations, not fabricated AX nodes or supplied expected responses. The application-hosted candidate has not yet run.

## Follow-up under the selected directory and UI regression build

The coordinate field now declares an enabled, read-only static text role.
The SwiftPM check reads the window and host through the public accessibility
children and navigation APIs. The count, texts, separate signed-zero case and
16 traversals per state remain required. The selection check requests the
field editor's [advertised types](https://developer.apple.com/documentation/appkit/nstextview/writablepasteboardtypes)
alongside the public string representation. Both this test and the independent
advertised-types check must still read the exact plain text back from AppKit.
The unchanged historical failure using only the unsupported requested type
is retained above. The separate running app uses a pointer selection and
Command-C. This test captures only the known synthetic point text.

The student case now waits for the last point window to close. A second launch
can use an existing empty document or a new one. If a single point document
is restored, its saved UUID must match the visible row before closing it and
checking the unchanged bytes. No unknown document may be closed or edited by
this recovery path. Collect the new results from the scoped Mac job.
