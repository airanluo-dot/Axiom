# Shared graph interactions

`MathBlock.interaction` is optional metadata for enabled `plot2D` and `plot3D`
blocks. Missing metadata preserves old documents. Its `dragMode` defaults to
`automatic`; choices are `automatic`, `none`, `x`, `y`, and `xy`. Optional
`xTarget`/`yTarget` specify typed assignment destinations and `clickAction`
specifies an ordinary document action.

The native 2D view, CLI, API and MCP use `WorkspacePlotInteractions`. The view
has no inverse-function solver or separate assignment implementation.

## Movable points

Direct coordinate variables, typed point variables, one-based indexed point
lists, and literal point coordinates are editable. For `(a,a^2)`, dragging
changes `a`; the second coordinate remains `a^2`. A shared scalar in a broadcast
family remains shared: moving the y coordinate in `([1,2],3)` changes the
literal `3` for both members. Moving the second x coordinate changes only the
second list entry. Nested lists retain their original component path.

An explicit target receives the corresponding requested pointer coordinate.
For `(f(a),b)` with `xTarget="a"`, dragging x to 4 writes `a=4`; it does not guess
an inverse of `f`. The actual recalculated point may consequently have x other
than 4. User/native function overrides are respected: a custom `at` is not
mistaken for an editable list index.

Changes use the simultaneous typed action machinery, exact-value persistence,
dynamic slider validation and the original document context. A failed binding,
domain check, resource budget or final shape check publishes no partial edit.
Literal rewrites preserve the original block identity and untouched exact
coordinates. Every successful edit or click returns a new revision.

## Click actions and stable identity

`clickAction` runs with `index` equal to the original one-based component
ordinal. Undefined or visually hidden earlier members do not renumber later
members. `componentPath` carries the original nested one-based indices.
An explicit `polyline(...)` is one connected object, with path `[]` and index 1.
The shared click operation also supports 3D objects. The native SceneKit
consumer now tags each curve/surface node with its original block and component
path, resolves a click through actual scene hit testing, and calls the shared
operation. The “图形动作” menu offers the same visible actions through keyboard
and VoiceOver. Native tests and physical usage remain separate acceptance
requirements.

## Native editing

Drag a point to edit it, or drag elsewhere to pan. Option-arrow keys and the
VoiceOver movement actions move the selected point by 1/100 of its axis range.
Return and the VoiceOver click action execute a selected object's action.
The inspector exposes drag modes, coordinate targets and the click action.

A gesture is one native undo transaction. Computation runs asynchronously;
cancellation, transient-edit tokens and revision preconditions reject obsolete
results. New interactions cannot use a render snapshot from another document
revision. Beginning pinch zoom ends a pending point drag so a temporary display
transform cannot be misinterpreted as mathematical coordinates.

## Agent requests

`plot.interaction` returns actual members, paths, points, editable axes,
assignment targets and diagnostics. `plot.drag` adds `x`, `y` and optional
`componentPath`; `plot.click` takes optional `componentPath`. All take `blockID`
and a `document` or `path`. Mutations accept `expectedRevision`; file mutations
use atomic compare-and-swap saving. In-memory operations return editable
documents and do not silently write a file.

The source includes focused tests for dependent coordinates, exact nested
points, indexed bindings and overrides, broadcasting, click identity, disabled
dragging, atomic failures and file revision conflicts. Tests are acceptance
evidence only after they have actually run on the recorded revision. Physical
trackpad and VoiceOver checks remain separate requirements.
