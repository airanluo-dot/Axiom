# Nested list controls in component planning

## Original Build 57 failure

The existing main baseline is `fd2805d`. Before the coordinated Build 58 rebuild,
the actual Build 57 CLI/MCP executables, adjacent version/document resources and
native libraries were copied into an isolated evidence directory. Both actual
version operations report build 57. The snapshot records executable/resource
SHA256 values and the checkout commit at capture separately: the checkout had
already advanced to `0bdc503`, which is **not** represented as the compilation
commit of these retained executables.

The original 32 list-control cases and seven conditional plotting cases passed
again through each retained interface. They remain unchanged.

These additional expressions still failed as plots:

```text
if([true],if([x<0],[[x,2*x]],[[3*x,4*x]]),missing)
if([true],{[x<0]:[[x,2*x]],[[3*x,4*x]]},missing)
```

Ordinary evaluation of either expression gives `[[-1,-2]]` at `x=-1` and
`[[3,4]]` at `x=1`. The mathematical result has the two stable component paths
`[1,1]` and `[1,2]`; only their values depend on the coordinate. The plot request
instead failed with the original unplanned-list-shape diagnostic.

`Evidence/NestedControlShape-Build57-Before.json` preserves six actual failing
plot requests through both interfaces, all process/protocol responses, the
version, executable/resource hashes and the snapshot provenance. The verifier
reported zero protocol or verification errors. This is an actual pre-fix
product failure, not a changed expectation or a simulated result.

## Targeted correction

`ComponentPlanner.expressionShape` previously returned an unknown shape as soon
as a branch contained another list condition. The new structural helper follows
the same axis-by-axis zip as `ListControlBuilder.choose`: a list branch is
selected at the current condition axis, while an atom broadcasts over that
axis. At a condition leaf, only compatible value shapes can provide further
component paths. Piecewise tails retain their source order and first-match
semantics.

This calculation inspects syntax and already captured shapes. It does not
evaluate a coordinate, Boolean condition, callback, mathematical branch or
user-function argument to infer a rank. Actual values still run through the
existing `ListControlRuntime`, which enforces selected domains, dimensions and
eager ordinary-call arguments. Native overrides and user-function scope retain
their existing dispatch precedence. Empty computed results keep their required
runtime validation; a literal empty control needs no value branch.

The helper uses the existing planning step budget, recursion bound and
cancellation checks. Final components retain the existing component/session
budgets. The original 32- and seven-case fixtures and their tolerances were not
modified.

## Verification and remaining limits

`NestedConditionalComponentShapeTests` adds seven regressions for changing
nested conditions, ordered piecewise fallback, delayed callback/sibling
evaluation, Boolean binding and parameter shadowing, native-over-user function
precedence, required empty-result guards, missing branches and typed points.

The six fixed cases in `ValidationCases/NestedControlShapes.json` cover nested
`if`, nested piecewise syntax, two varying control levels, user-function bodies,
a parameter named `true`, and an empty nested control. The verifier reuses the
existing exact rational line-coordinate checker without weakening it. Only the
request is sent to Axiom; expected paths and slopes remain in the verifier.

```sh
swift test --jobs 2 --filter 'NestedConditionalComponentShapeTests|ConditionalComponentShapeTests|LazyListComponentTests|LazyListControlTests|ComponentEvaluationTests|ComponentCancellationTests|PlotSeriesIntegrationTests'
python3 script/test_nested_control_shapes.py --binary-dir .build/debug
python3 script/test_conditional_component_shapes.py --binary-dir .build/debug
python3 script/test_list_control_reference.py --binary-dir .build/debug
```

The coordinated root run passed66 targeted list/component/plot XCTest methods.
All six new actual CLI/MCP plot cases pass, with no verifier issues; the original
32 lazy-control and seven conditional-shape references also pass unchanged.
The final Build58 same-source full test and20-suite run preserves these outcomes
in `Evidence/Build58-ReferenceResults.json`. Darwin/native plotting and physical
UI acceptance remain separate pending evidence.

This change does not infer list lengths from sample coordinates. Opaque native
returns, recursive returned ranks, scalar/list conflicts and genuinely varying
lengths remain explicit limitations of the component planner. They remain in
the complete product target and are not counted as accepted by this repair.
