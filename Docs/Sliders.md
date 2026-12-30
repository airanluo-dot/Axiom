# Dynamic sliders and animation

Sliders use the same `WorkspaceEvaluator` mathematics context as expressions,
actions, plots, CLI operations and MCP tools. Their minimum, maximum and step may
refer to document variables, scalar definitions, user functions, installed math
modules and the document's angle mode. They are evaluated again for each edit or
animation step. The control value and animation arithmetic use binary64; a
slider is not an arbitrary-precision storage container.

## Editable document configuration

The existing required numeric fields remain readable by existing document tools.
Optional, nonblank expressions override the corresponding numeric fallback:

```json
{
  "variable": "a",
  "minimum": -10,
  "maximum": 10,
  "step": 0.1,
  "value": 1,
  "period": 4,
  "minimumExpression": "-f(b)",
  "maximumExpression": "f(b)",
  "stepExpression": "1/n",
  "animationMode": "pingPong",
  "animationDirection": "reverse"
}
```

Each expression may contain at most 65536 UTF-8 bytes. The resolved bounds must
be finite, strictly increasing and have a finite difference. The step and period
must be positive finite numbers, and the value must lie within the resolved
bounds. A list, undefined expression or nonreal result is an error. Blank/missing
expressions use the numeric fallback. Documents retain editable invalid source
while it is being corrected; resolution, value changes and animation report the
actual mathematical error instead of silently substituting a fallback.

Old files without the animation fields use `loop` and `forward`. `period` is the
number of seconds for **one traversal of the entire current range**:

| Mode | Behavior |
|---|---|
| `loop` | Wraps at the endpoint. A full traversal returns to the same phase. At the exact wrap boundary, forward playback uses the minimum and reverse playback uses the maximum. |
| `pingPong` | Reflects at each endpoint and remembers its current direction. A complete out-and-back cycle takes `2 × period`. |
| `once` | Stops at the endpoint selected by the direction. It reaches the true endpoint even when the step does not divide the range. |

The initial direction may be `forward` or `reverse`. A paused ping-pong
animation resumes its current leg rather than reading the initial direction
again. A zero-duration advance preserves the current value, including an exact
endpoint. A completed one-shot animation remains completed; move its value,
change its direction, or start a new continuation to begin another run.

## Shared advancement and transactions

`WorkspaceSliders.resolve(blockID:in:mathModules:)` returns `ResolvedSlider`:
block ID, canonical variable name, actual minimum/maximum/step/value/period, mode
and initial direction.

`WorkspaceSliders.advance(blockID:in:elapsedSeconds:state:mathModules:)` returns a
`SliderAdvanceResult` with the candidate document, resolved slider, continuation,
completion flag and the elapsed duration it actually used. The continuation is
separate from the document and retains:

- The block/variable identity and mode/initial direction.
- The current direction, range and an **unquantized normalized fraction**.
- The last published value and whether the one-shot run completed.

Keeping the fraction avoids discarding progress whenever the movement per frame
is smaller than the step or smaller than the coordinate's binary64 spacing.
Only the published control value is rounded to the nearest step from the
minimum, with endpoint clipping. Large elapsed durations can span many periods
without iterating through individual crossings. No positive elapsed duration is
replaced with the requested scheduler interval.

When dynamic bounds change, an active continuation preserves its unsnapped
position in the new range. A position outside the new bounds is an error; it is
not silently clamped. A continuation for another block, mode, direction, or
published value is rejected. Completed one-shot continuations cannot be
reinterpreted against changed bounds; begin a new run from the current value.

All bounds are checked after the candidate document is complete. For example,
with `a` bounded above by `b`, `a -> 4, b -> 5` succeeds regardless of assignment
order. `a -> 4, b -> 3` fails without partially changing either variable. Native
function errors, evaluation budgets and cancellation retain their normal
behavior; cancellation is not turned into a valid numeric boundary.

## CLI, structured API and MCP

The same operation names are available through `axiom request`, the structured
API, and MCP `tools/call`:

```bash
axiom request '{"operation":"slider.resolve","arguments":{"path":"study.axiom","blockID":"SLIDER-UUID"}}'
axiom request '{"operation":"slider.advance","arguments":{"path":"study.axiom","blockID":"SLIDER-UUID","elapsedSeconds":0.25}}'
```

`slider.resolve` accepts `document` or `path`, a required `blockID`, and optional
`expectedRevision`. It is read-only. `slider.advance` additionally requires a
finite nonnegative `elapsedSeconds` and accepts the previous result's `state`.
When passing a document, carry both the returned document and state into the
next call. When passing a path, successful value changes use the normal atomic
document save and revision conflict checks. The response contains the actual
saved revision. Explicit advancement does not claim that the chosen duration
was measured by a scheduler.

For continuously running animation, open a long-lived workspace using
`session.open`, then call:

```json
{
  "operation": "session.slider.start",
  "arguments": {
    "id": "SESSION-UUID",
    "blockID": "SLIDER-UUID",
    "interval": 0.04,
    "resume": true,
    "maximumTicks": 1000
  }
}
```

`interval` controls scheduling only (0.02–86400 seconds). The host uses its actual
continuous monotonic clock between committed ticks, including machine sleep.
The optional positive `maximumTicks` stops after that many successful steps.
`session.slider.stop` pauses. Pausing retains the continuation, and resuming
creates a fresh clock origin so paused time does not become an animation jump.
`resume:false` starts from the current value and configured initial direction.

Snapshots expose `sliderRunning`, `sliderBlockID`, `sliderState`, `sliderTicks`
and `lastSliderError`. `timerRunning` continues to refer to action timers. Only
one action timer or slider animation can run in a session at a time. Opening a
document or session never starts either automatically.

Native playback and session playback both treat each play-to-pause, completion,
or failure interval as one undo transaction. A failed tick publishes neither
its document nor its continuation. Ordinary editing, undo and redo stop the
run and discard obsolete continuation state; redo restores data without starting
playback. A resume after a pause creates a new undo transaction while retaining
the paused mathematical phase.

The native editor exposes the same formulas, modes and initial directions.
Markdown, LaTeX, PDF and PNG descriptions retain the actual configured formula
text and label it as source, so fallback numbers are not presented as resolved
dynamic bounds. Editable exports also preserve the complete document metadata.
