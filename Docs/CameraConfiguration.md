# Persisted 3D camera contract

**Internal integration status:** the document model, validation, shared transforms
and structured operation adapter are implemented. Native gesture capture, applying
stored state to the live 3D view, 3D object clicks and operation-registry wiring
are still required before this capability is accepted. Existing native camera
gestures are not yet claimed to write this model.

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
provides one shared transform for future native controls and Agent operations.
Angles are camera-control degrees independent of the document's mathematical
angle mode. Translation is in normalized mathematical axes. Perspective zoom
changes distance to the orbit focus; orthographic zoom changes scale. A movement
with all defaults is a no-op.

The `AutomationService.cameraOperation` adapter implements `camera.get`,
`camera.set`, `camera.reset`, `camera.move`. They accept `document` or `path` and
optional `expectedRevision`. Set requires a complete `camera` object; move
accepts the named motion fields above. Get returns a snapshot, mutations return
the actual document. File writes use the ordinary document store and compare-and-swap
revision checks. Registry/CLI/MCP exposure remains an integration task at this
internal checkpoint.

## Native integration requirements

Capture the actual `SCNView.pointOfView`, its orientation/position and camera
optics, together with the actual controller target/reference up. SceneKit may
create its own camera when default camera controls are enabled; reading only the
original named camera node would not capture those gestures. Preserve roll and
projection changes, including pinch FOV changes, rather than reconstructing a
look-at pose from position alone.

Gesture persistence must keep one undo transaction through motion and inertia,
stop on external edits, and avoid replaying a stale camera callback over a newer
document revision. Programmatic camera changes must not be mistaken for fresh
human gestures. Object hits must retain the original `(blockID, componentPath)`
identity and call the shared `WorkspacePlotInteractions.click` backend.

Primary API references:

- [Apple: default camera controls](https://developer.apple.com/documentation/scenekit/scnview/allowscameracontrol)
- [Apple: actual point of view](https://developer.apple.com/documentation/scenekit/scnscenerenderer/pointofview)
- [Apple: projection direction](https://developer.apple.com/documentation/scenekit/scncamera/projectiondirection)
- [Apple: camera controller world-up](https://developer.apple.com/documentation/scenekit/scncameracontroller/worldup)
