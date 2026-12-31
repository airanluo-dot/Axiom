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

No native result is yet available for this commit. The next combined Mac job
must build this test against the actual packaged app and execute it. NATIVE-009,
WORK-011, undo/redo coverage, and physical acceptance are not upgraded based on
source presence. The original 358 requirements remain mandatory.
