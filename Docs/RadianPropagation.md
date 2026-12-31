# Radian source propagation follow-up

## Scope and baseline

This checkpoint adds regression tests and a branch-scoped Linux workflow to
`ceb1e0d21d454c42c8258e245cca245c59621ca6`. It retains that commit's
`RadianForm` implementation and does not change product Sources.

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

At preparation time these new regressions have not been compiled or executed.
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
