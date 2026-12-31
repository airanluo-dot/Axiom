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
