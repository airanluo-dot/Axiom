# Native two-window and document Undo/Redo verification

Base source: `bcd082f1361b8c2b38900d9121bef90331404c96`.
Branch: `codex/native-multiwindow-20261231`.
Target remains Axiom 0.1.0 Beta 1.

The original student workflow already passed on the separate
`cea46e9ae39b9e5369bbc7612ece83d8583f817b` source in
[run 52928668157](https://github.com/airanluo-dot/Axiom/actions/runs/52928668157).
Its archived images and file evidence remain unchanged. That success is not
attributed to the new source.

## Additional actual UI interaction

The same out-of-process XCUITest retains every original formula, intersection,
pixel probe, source-editor read, save/open control, and file-byte assertion.
After completing those checks, it additionally:

1. Uses Command-N to open a second, empty document while the first remains open.
2. Types `2+3` through the second window's native source editor and reads its
   actual displayed result `5`.
3. Inserts another expression using the visible Insert menu.
4. Uses native Command-Z and Command-Shift-Z. The second sidebar must contain
   1, 2, 1, and 2 blocks through the observed sequence.
5. Uses NSSavePanel to save `IndependentWorkspace.axiom`. It reads that actual
   file and checks the typed expression and the restored empty block, distinct
   document IDs, and disjoint block IDs.
6. Closes only the second window, rechecks both original sources, both exact
   intersections and the original 19 canvas probes, and requires the original
   file bytes to remain unchanged after an explicit native Save.

The tester does not write a document JSON, call the product engine, set a
calculated result, or replace the native save operation. Reading the actual file
for assertions does not manufacture it. Both file-panel sequences retain
distinct screenshot names. The existing computed-result Text receives an
accessibility identifier so the test can read the visible result in its
particular window.

## Evidence and acceptance

The receipt gains `studentFlowStatus` and `independentWindow`. Overall
`status` becomes passed only after the additional interactions succeed.
A failure retains the actual application screenshot and accessibility tree.
The Python driver still requires exactly one successfully executed XCUITest,
zero failures/skips, and valid original document/CLI/MCP readback. It does not
weaken the preexisting geometry or identity checks.

## Actual native result on the integrated source

Source `7fc342f9dfa52d29f13a1a15938791c10098ab0d` (Build 65) passed in
[run 52933142628](https://github.com/airanluo-dot/Axiom/actions/runs/52933142628).
The authorized runner was arm64 macOS 27.0.1 / Xcode 27.1, model VirtualMac2,1.
All three native source-editor/appearance tests passed. One actual XCUITest
completed all 14 original and two-window steps, with zero failures, skips or
expected failures. Both helpers read both real UI-created files unchanged.

All three original curve canvases measured 532 by 354 pixels and passed all
19 fixed per-canvas probes. Save/reopen canvas PNGs were byte-identical. The
post-independent-window image includes an actual hover marker, and its hash
differs; its geometry probes and dimensions still passed. Do not describe all
three PNGs as identical.

The primary artifact is 18316817470, 4,708,455 bytes, SHA256
`e35501093607a5e5122d2be4da9c349fecba219075a3a6b8e06ee22d802173e8`.
A separate read-only job
[52935786157](https://github.com/airanluo-dot/Axiom/actions/runs/52935786157)
downloaded and hashed the original archive, read its genuine receipts and viewed
the retained native screenshots. The review JSON, complete decoded source-job
log and two original PNGs are preserved under
`Docs/Evidence/NativeMultiwindow-7fc342f*`.

This is source-specific native evidence. The later literal-point interaction
flow, tone renderer, latest numeric changes and complete current candidate still
require their own combined native run. Physical Mac/trackpad, VoiceOver,
whole-application appearance and all 358 final acceptances remain pending.

## Original archive comparison for 7fc342f

The [complete compact Mac evidence](Evidence/Cloud-Student-7fc342f.zip) has
the original XCTest JSON attachment and manifest, all 27 captured files,
both untouched documents, read-only CLI/MCP results and source/appearance
tests. Independent comparison with the second [xcresult archive](https://github.com/airanluo-dot/Axiom/actions/runs/52933142628/artifacts/18317671047)
verified those same manifest and attachment bytes. The first two canvases
are byte-identical. The third has the same dimensions and all 19 geometry
probes. Its image differs in 66 pixels at x=135…143 and y=7…15, the visible
pointer marker. This evidence does not include the later point drag tests.
