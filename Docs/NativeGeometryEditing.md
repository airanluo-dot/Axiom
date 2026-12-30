# Native geometry parameter editing

The geometry canvas now has dedicated native controls for parameter expressions,
conics and gliders. `GeometryEditor` uses SwiftUI fields, pickers, checkboxes and
sheets, together with the existing AppKit-backed document history. It does not
embed a web renderer or add another expression parser.

## Object inspector

Select an object in the canvas or its object list. Its inspector shows an
optional expression name and the parameter fields supported by that existing
construction. The keys are the same as in
[GeometryBindings.md](GeometryBindings.md).

For example, a radius circle can bind its radius to `radius+1/3`, and a free
point can bind its x coordinate to `1/3`. Applying a field keeps the expression
in `parameterExpressions`; changing document definitions updates the geometry
through the ordinary dependency resolver. Exact mathematical values remain
exact where the shared engine supports them.

An empty expression or **恢复存储值** removes that binding and uses the stored
literal again. The inspector displays that literal separately, so restoring it
does not imply keeping the current evaluated value. Expression-controlled points
are moved using their parameters or document variables. Their coordinate editors
are hidden, and the shared drag operation rejects attempts to overwrite inactive
stored coordinates.

The name field publishes or removes the node's `symbol`; it does not change its
ID or display label. Duplicate document definitions, unknown names, cycles,
invalid domains and invalid construction parameters report the actual error from
the shared operation. A failed edit retains the draft and leaves the document
unchanged.

## Conic and glider creation

The **添加** menu offers **圆锥曲线…** and **滑动点…**.

Conic forms expose:

| Type | Fields and meaning |
| --- | --- |
| Ellipse | Center x/y, positive local x/y half-axes a/b, rotation |
| Hyperbola | Center x/y, positive local x/y half-axes a/b, rotation |
| Parabola | Vertex x/y, nonzero focal parameter p in local y² = 4px, rotation |
| General conic | A, B, C, D, E, F in Ax² + Bxy + Cy² + Dx + Ey + F = 0 |

Glider forms select an existing line, segment, circle or conic. Selection in the
editor supplies the initial host when it is eligible. Host references use node
IDs, so relabeling an object does not break them. The complete node is validated
before it is appended.

| Host | Parameter |
| --- | --- |
| Line | Signed distance from the line's stored origin along its unit direction |
| Segment | Fraction in [0,1], from the first endpoint to the second |
| Circle | Circle angle in the document's current angle mode |
| Ellipse | t in local (a cos t, b sin t), always radians |
| Hyperbola | t in local (branch × a cosh t, b sinh t), branch +1 or −1 |
| Parabola | Local y coordinate, with x determined by y² = 4px |
| General conic | World x coordinate, with branch +1/−1 selecting the y root |

The new creation fields offer **联动** individually. When off, the shared
workspace engine evaluates the input once and the node stores a binary64
literal. When on, the input remains an expression and follows document variables,
functions and geometry bindings. Thus a fixed input `radius` preserves the value
at creation, while linked `radius+1/3` remains an exact expression when its inputs
are exact.

Rotation fields and circle-glider angles follow the current document's degree
or radian mode. Fixed values are converted to the radians used by existing
geometry files. Ellipse-glider t is explicitly labeled in radians even in a
degree-mode workspace; its native construction uses `gliderRadians`, not the
full-turn parameterization of the ordinary `glider` function.

The current form exposes line/segment/circle/conic constructors because those
constructors also have defined drag projections. Expression constructions can
still use the shared mathematical glider function for rays, vectors, arcs and
polygon boundaries. This form does not claim to add native drag constructors
for those other host kinds.

## Transactions, conflicts and undo

`NativeGeometryEditing` is field metadata and a request adapter. It invokes the
same `geometry.setParameter`, `geometry.setSymbol` and `geometry.append`
operations used by CLI and MCP; it does not mutate the caller's document.

`NativeGeometryObjectInspector` and `NativeGeometryCreationSheet` keep input in
local drafts. Typing and picker changes do not write the geometry block.
Applying one field or creating one object produces one complete validated
replacement. `GeometryEditor.applyGeometryChange` checks the expected scene,
constraints and current drag state before assigning the block's source once.
The existing `WorkspaceView.blockBinding` then calls
`NativeWorkspaceDocument.change`, registering that submission in the existing
undo/redo system. An unchanged inspector result does not create a document edit.

Drafts capture the source and, for mathematical parameters, the angle mode at
the start of editing. A changed source or angle mode blocks application without
discarding the text. **基于当前版本 / 基于当前文档** explicitly updates the
baseline after the user has inspected the current values. Geometry editing is
also blocked while a canvas drag or retained drag conflict is active.

## Verification and remaining native acceptance

`Tests/AxiomAppTests/NativeGeometryEditingTests.swift` contains eight meaningful
shared-operation tests. They cover exact linked parameters versus fixed values;
degree-mode circle angles and raw-radian ellipse parameters; analytic points on
all four conic types; line distance and segment fractions; drag rejection for
linked points; invalid domains, axes, branches, names and cycles; literal
restoration; and preserved stale drafts.

The test bodies call the actual `AutomationService` and
`WorkspaceGeometryEvaluator`. They do not replace the engine with mock values.
After the locked native dependencies have been prepared, the coordinated test
command is:

```sh
swift test --filter NativeGeometryEditingTests
```

The coordinated Build 46 run passed all eight geometry methods within the
57-case targeted run, then the complete 682 XCTest + 49 Swift Testing suite.
The shared operations executed on Linux; the new macOS views still require
native CI and interaction acceptance. `Evidence/Build46-ReferenceResults.json`
records the full-suite receipt and source fingerprint.
No screenshot, physical use or VoiceOver acceptance is claimed by this document.

Native acceptance still needs the actual conic/glider sheets, keyboard focus and
Return behavior, single-commit undo/redo, angle-mode changes during a draft,
external document edits, and VoiceOver labels exercised in the macOS app.
Portable shared-engine tests cannot establish those UI behaviors.
