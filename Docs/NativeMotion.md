# Native motion and transparency preferences

## Source correction, pending native execution

Base source: `cc0ff3d9bea66551ced6d7538384d0a7cb4b48f2`.
Branch: `codex/native-motion-20261231`. Target remains Axiom 0.1.0 Beta 1.

The notebook previously always wrapped sidebar selection scrolling in a
0.2-second explicit animation. It now reads SwiftUI's system
`accessibilityReduceMotion` environment value and scrolls directly when the
preference is enabled. Ordinary selection still uses the existing animation.

This change does not start, stop, or alter mathematical slider playback,
timer actions, camera coordinates, saved expressions, or the computation engine.
Those are separate user-controlled mathematical operations.

A source audit read all 63 Swift files under `Sources/AxiomApp` from the
recorded base. The explicit SwiftUI animation is this notebook scroll.
The two SceneKit transaction paths already set `disableActions = true`.
This is source inspection only; it does not establish physical accessibility
acceptance or prove every framework-owned transition follows system settings.

## Required native verification

Include this source in the next combined Apple Silicon macOS 27 build and
existing native tests. Do not start another complete Mac build solely to refresh
this note.

On macOS 27, open a notebook long enough to scroll and select an offscreen
expression from the sidebar. With the system Reduce Motion preference enabled,
the requested expression must become visible without the animated scroll.
With the preference disabled, the original 0.2-second selection animation should
remain. Change the preference while the document is open and repeat. Selection,
editing focus, saved source, Undo, and actual mathematical slider animation must
retain their existing semantics.

The offline local workspace cannot execute this test. No native or physical
pass is claimed by this source commit. NATIVE-013 remains pending final
acceptance, and its automated verification remains not_run until actual
execution supplies an appropriate record.

## Reduced Transparency for notebook cards

WorkspaceBlockCard previously always used a 0.65-opacity text background.
It now reads the live SwiftUI `accessibilityReduceTransparency` environment
and uses the native text background at full opacity when the preference is on.
The ordinary appearance remains unchanged when the preference is off.

This is a surrounding editor surface, not a mathematical style. Saved plot
opacity, area fills, highlights, and point/line color expressions are untouched.
The existing system materials remain system-owned.

Native verification must switch Reduce Transparency while the document is open
and inspect notebook cards in both light and dark appearances. Card text and
controls must remain legible, the card background must be opaque with the
preference enabled, and saved document styles must not change. This source
change does not yet establish NATIVE-014 runtime or physical acceptance.

## Combined appearance coverage

The branch merge retains the opacity rule from 9e8e742 and the matching implementation
in e7c24b8 with a stronger border when Increase Contrast is active. SceneKit now
stops inertial motion on preference changes while retaining direct user input
and the gesture's undo transaction. Three-dimensional diagnostics occupy their
own scrollable space below the plot. The combined Apple check must run
`Tests/AxiomAppTests/NativeAppearanceTests.swift` with the identified test host.
The two real surface and camera tests are separate from physical acceptance.
