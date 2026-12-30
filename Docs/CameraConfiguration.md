# Persisted 3D camera contract

**Internal integration status:** the document model, shared transforms,
CLI/MCP registry and native scene consumer are implemented. Native capture reads
`SCNView.pointOfView` and the actual controller target/up, preserving roll, FOV
and projection. Focused portable and SceneKit tests accompany this integration;
the recorded result below distinguishes executed checks from pending native and
physical acceptance.

`WorkspaceSettings.camera3D` is optional. Missing/null selects the existing
default perspective camera; opening a file does not write a fabricated camera
observation. The camera model is ordinary readable JSON with finite numeric
fields and remains part of editable document exports.

## Coordinates and precedence

`coordinateSpace` is `normalizedPlot`. Let `center` be the componentwise midpoint
of the document's x/y/z plotting bounds, and let `span` be the largest of their
three widths. A mathematical point maps to normalized coordinates by:

`normalized = (mathematicalPoint - center) / span`

The normalized camera retains mathematical x/y/z axes. Native SceneKit applies
only the reversible axis map `(x,y,z) -> (x,z,-y)`. The inverse is
`(scene.x,-scene.z,scene.y)`. The settings bounds and camera state therefore
jointly determine the camera's meaning. Normalization avoids pretending that
native Float rendering can directly store arbitrarily large mathematical
coordinates at full precision.

`position` and `target` are `{x,y,z}` values in this space. `up` is a nonzero
reference up for orbit control and, when required, look-at construction.

When `orientation` is absent, the shared implementation obtains a look-at pose
from `position`, `target` and `up`. Parallel viewing/up directions are invalid.
When `orientation` is present, this unit `{x,y,z,w}` quaternion **alone** defines
the camera's viewing direction and roll. It rotates camera-local axes
`(+x right, +y up, -z forward)` into normalized mathematical axes. `target`
remains the independent orbit focus and never overrides the quaternion.

Projection fields are:

- `projection`: `perspective` or `orthographic`.
- `projectionAxis`: `vertical` or `horizontal`; the FOV or orthographic scale is
  measured along that axis and the renderer obtains the other axis from aspect.
- `fieldOfViewDegrees`: strictly between 0 and 180.
- `orthographicScale`: positive scale in normalized space.
- `nearClip`, `farClip`: positive ordered normalized camera-depth limits.

The model also rejects values that overflow/underflow native render precision,
positions/targets that collapse together after Float conversion, and clipping
planes that collapse together. It does not silently replace invalid poses.

## Shared operations

`WorkspaceCameras.get(in:)` returns `CameraSnapshot`:
`camera`, `isDefault`, `source`, `revision`, and `normalization {center,span,axisMapping}`.
The source is `documentConfiguration`. This reads persisted configuration or a
documented default; it does not assert that an arbitrary CLI process has sampled
a live window.

`WorkspaceCameras.set(_:in:)` and `reset(in:)` produce validated documents with a
new revision only when changed. `move(in:horizontalDegrees:verticalDegrees:rollDegrees:zoomFactor:translation:)`
provides one shared transform for native menu/keyboard controls and Agent operations.
Angles are camera-control degrees independent of the document's mathematical
angle mode. Translation is in normalized mathematical axes. Perspective zoom
changes distance to the orbit focus; orthographic zoom changes scale. A movement
with all defaults is a no-op.

The `AutomationService.cameraOperation` adapter implements `camera.get`,
`camera.set`, `camera.reset`, `camera.move`. They accept `document` or `path` and
optional `expectedRevision`. Set requires a complete `camera` object; move
accepts the named motion fields above. Get returns a snapshot, mutations return
the actual document. File writes use the ordinary document store and compare-and-swap
revision checks. The registry exposes these same operations to CLI and MCP.

## Native integration

`NativeSceneCamera` captures the actual `SCNView.pointOfView`, its orientation/position and camera
optics, together with the actual controller target/reference up. SceneKit may
create its own camera when default camera controls are enabled; reading only the
original named camera node would not capture those gestures. Preserve roll and
projection changes, including pinch FOV changes, rather than reconstructing a
look-at pose from position alone.

`NativePlotSceneView` observes local pointer/trackpad events without consuming
or replacing SceneKit's default controls. It samples the resulting active camera
on display frames until input and controller inertia stop. `NativeCameraSession`
records those samples through one native transient undo transaction and uses the
actual revision returned by the autosave adapter. An outside document revision
or rejected token stops the old interaction. Applying a stored/Agent/undo camera
stops inertia and does not create a new gesture transaction.

Camera-only revisions do not rerun mathematical mesh sampling. Changing bounds,
variables, blocks or random state still invalidates the geometry. Scene nodes
retain the original `(blockID, componentPath)` for hit testing; a click calls
`WorkspacePlotInteractions.click` against the current document with a revision
precondition. The native “图形动作” menu makes the same visible actions available
to keyboard and VoiceOver users.

Node identity uses a retained Objective-C associated object, isolated to the
main actor. `SCNNode` does not expose `userData`; the identity must not replace
the node's `name`, which also identifies surface and curve roles. Lookup walks
parents for geometry children and prefers a child's own identity when present.

Focused tests in `NativeCameraTests.swift` cover actual autosave revisions,
one transaction over multiple samples, rejection after outside edits, the
mathematical sampling key, active camera replacement, quaternion/projection
roundtrip and nested object identity. The SceneKit tests require macOS and do
not constitute physical trackpad, VoiceOver or frame-pacing acceptance.

[Build 43 native CI](https://github.com/airanluo-dot/Axiom/actions/runs/52829338484/job/163537119635)
reached the actual Xcode app compilation after successfully building the math
dependencies. It rejected the previous `SCNNode.userData` access in
`NativeSceneCamera.swift` at lines 71 and 74. That compile defect is corrected by
the associated-object storage above; the existing identity regression now also
checks role names and replacement on a reused node. Build 43 did not execute
SceneKit tests or launch the app. The subsequent
[Build 45 native CI](https://github.com/airanluo-dot/Axiom/actions/runs/52837681674/job/163564471107)
successfully compiled and ran all seven camera tests, including actual SCNView
capture/apply and child/parent identity. All 54 App Swift Testing cases passed.
Separate recognition and App Intents metadata failures kept the overall native
job failed and prevented packaged launch. This is framework execution evidence,
not physical gesture, VoiceOver or display-frame acceptance. Original log
excerpts are retained in `Evidence/Native-Build45-Log-Excerpts.txt`.

Primary API references:

- [Apple: default camera controls](https://developer.apple.com/documentation/scenekit/scnview/allowscameracontrol)
- [Apple: actual point of view](https://developer.apple.com/documentation/scenekit/scnscenerenderer/pointofview)
- [Apple: projection direction](https://developer.apple.com/documentation/scenekit/scncamera/projectiondirection)
- [Apple: camera controller world-up](https://developer.apple.com/documentation/scenekit/scncameracontroller/worldup)
- [Apple: Objective-C associated objects](https://developer.apple.com/documentation/objectivec/objc_setassociatedobject(_:_:_:_:))
