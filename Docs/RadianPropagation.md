# Radian source propagation follow-up

## Scope and baseline

This checkpoint adds regression tests and a branch-scoped Linux workflow to
`ceb1e0d21d454c42c8258e245cca245c59621ca6`. It retains that commit's
`RadianForm` implementation. The first checkpoint changed no product Sources;
the follow-up repair carries that existing form with the value actually
returned or selected.

The regressions exercise the public ordinary evaluator and the component
planner using the same mathematical expectations:

- Returning a user function's argument must preserve an explicit `pi/2`,
  so applying `tan` still reports its pole.
- A list passed to a user function must preserve each member's source.
  `wave([pi,pi/2])`, with `wave(u)=sin(u)`, must produce `[0,1]`.
- Static and dynamic conditional selection must retain the selected value's
  source. The discarded branch contains `1/0` and must remain unevaluated.

Paired raw binary64 bindings must remain numeric, including when their bits
equal rounded `Double.pi`. Replacing the public `pi` binding must not change
the meaning of an explicit `builtin(pi)` call.

The unmodified baseline was actually compiled and executed by focused run
[52917907778](https://github.com/airanluo-dot/Axiom/actions/runs/52917907778),
job `163830789780`, source `576252829968315a3014ff36c85e4bec6ce769f0`.
All four test methods failed: eight assertion failures and zero unexpected
failures. Dependency checks and the exact source-identity step passed.
The raw job log and a separate summary are preserved under
`Docs/Evidence/RadianPropagation-Before-5762528.*`.
The original artifact is `18310792134`, with SHA256
`b0aadff36f41e67c1ee28c272f17aaeaabe0a6cfd8a1edb6a544e8efd9aeb952`.

The isolated `codex/pi-value-20261231` workflow records the source commit,
product Sources tree, source fingerprint, exact command, raw log and XCTest
XML. Its baseline run is retained before applying a repair. A Linux result
does not establish native macOS or UI acceptance.

## Earlier independently recorded defect

The preceding large-radian defect was actually reproduced by run
[52912879255](https://github.com/airanluo-dot/Axiom/actions/runs/52912879255),
job `163814292071`, source `3e49833` (product Sources identical to
`96335ec31ce591e10ecea9202fe3fff6de7fe828`). Both CLI and MCP returned zero
for the raw real input `3537118876014220` under sine; the exact-integer
control returned `-0.13744648822779856`. The source fingerprint was
`da7f494ddb7d1b3ba857155de75d7281416aaf17ecc6ae5d270c0154f3fd5f6d`.

Original requests and replies are preserved in
`Docs/Evidence/NumericalRisk-Build63-Before.json`, committed at
`2ed813ac3b5f88b463e3e3df18c797ad259c7c39`. An earlier diagnostic attempt
failed while locating its shallow-clone baseline and executed zero product
requests; it is not mathematical reproduction evidence.

## Remaining scope

The affected circular-function and user-function requirements retain their
full scope. This checkpoint does not promote any coverage or acceptance
status. Document definitions, `ans`, action arguments, persistence and
reopening require their own propagation checks after the immediate ordinary
and component evaluator regressions. The full 0.1.0 Beta 1 acceptance remains
pending.

## Targeted repair and validation boundary

The ordinary evaluator now returns an internal value/source pair. Existing
`evaluate` and `applyCall` entry points remain value-only wrappers.
Explicit pi/tau constants, transparent user-function returns, selected
conditionals, scoped bindings and corresponding list leaves carry provenance.
The component evaluator stores it beside the actual node cache. Both paths
retain ordinary arithmetic and domain checks before combining source algebra.

The delayed-list bridge captures and materializes the same pairs, including
clearing an old source when a scope binds a plain value. It does not retain
evaluation closures as provenance. Native callbacks and opaque builtin
results remain ordinary numeric values.

The original four methods and their expectations are unchanged. Four further
methods cover offset cancellation, opaque results, selected list branches,
raw rebinding and single execution of a native condition. The focused
follow-up also runs the existing component/list-control classes and the
unchanged 32 list-control and 138 radian CLI/MCP fixtures. At the time this
repair was prepared, those follow-up checks had not been executed.

## Integrated execution

The [parallel repair's focused run](https://github.com/airanluo-dot/Axiom/actions/runs/52919816061/job/163836993674)
still executed the native condition during preparation. The integrated branch
retains the [original CI archive](Evidence/Cloud-Propagation-Before-6f93de0.zip)
and the local reproduction. The component planner now refuses structural
evaluation of an opaque callback, even if it has no free symbols. Planning
must leave the call counter unchanged. Every requested evaluation consumes
one call and inactive alternatives stay unevaluated.

The merged implementation uses the executed value and its optional source
together throughout evaluation. A slot or branch carrying a new numeric
value clears a previously known symbolic source. List selection, slicing,
ordering, repeated elements, stable uniqueness and simple reductions carry
the selected input's source. Exact pi and a numerical input with the same
display bits can coexist in one list. The existing numeric behavior of
opaque results remains intact. Mixed large affine offsets can retain a
coordinate that ordinary addition would lose at unit-scale spacing.

The [Linux validation](Evidence/Cloud-ExecutedAngles.json) includes all eight
original and additional propagation tests, three more collection and offset
tests, and every executable suite. The [57 fixed requests](ValidationCases/RadianPropagation.json)
are reproducible with `python3 script/test_radian_propagation_reference.py`.
Native UI and cross-document retention are separate acceptance work.
