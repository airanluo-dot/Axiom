# Native point drag, coordinate trace and history validation

This extends the existing serial student XCUITest after its original two-curve
save/reopen and independent-window checks. The original assertions, expected
intersections and 19 pixel probes per curve canvas are unchanged.

The new third document is created by Command-N and the native Insert menu.
The test types `(1,2)`, reads its actual hover coordinates, and uses
`XCUICoordinate.click(forDuration:thenDragTo:)` to drag toward `(3,4)`.
It then focuses the real canvas and checks Right-arrow coordinate tracing,
Option-Right movement, two native Undo operations, two Redo operations, system
Save and Open panels, exact saved source, unchanged viewport, and preserved
original document bytes. The actual source after gestures is read from the
editor; no edited expression or workspace is injected.

Mouse destinations are quantized to screen coordinates. The bound is exactly
one screen point converted through the unchanged [-10,10] viewport, plus the
six-digit display rounding bound. Keyboard movement is checked separately at
one percent of the viewport. These bounds do not relax mathematical engine
tests. Reopening and undo/redo require identical observed coordinates/source.

The existing attachment exporter retains the original UI receipt and all new
screenshots and accessibility trees. The existing readback verifier opens the
actual `DraggedPoint.axiom` through both packaged helpers and calls the read-only
`plot.interaction` operation. It checks identical document bytes, component
identity, editable axes, coordinate agreement with the real UI and equality
between CLI and MCP. It never calls `plot.drag`, creates a product document, or
rewrites one.

Run the existing native workflow:

```sh
python3 script/test_student_attachments.py
python3 script/test_native_student_ui.py --check-configuration
python3 script/test_native_student_ui.py --app dist/Axiom.app --output artifacts/native-student-ui
```

The change was prepared from `bea175ace144468caf79644541923420165edfca`. It has not yet executed on macOS.
No portable syntax/transport check counts as native execution. Real mouse
synthesis does not establish physical trackpad acceptance or complete graph,
audio, VoiceOver or accessibility acceptance. All original coverage IDs and
acceptance states remain unchanged.

Apple API references:
- https://developer.apple.com/documentation/xcuiautomation/xcuicoordinate
- https://developer.apple.com/documentation/xcuiautomation/xcuicoordinate/click(forduration:thendragto:)
- https://developer.apple.com/documentation/xcuiautomation/xcuielement/typekey(_:modifierflags:)
