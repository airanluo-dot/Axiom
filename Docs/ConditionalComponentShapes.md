# Structural result axes for delayed list controls

## Continuation status

The actual retained Build 55 CLI fails both of these `plot2d` requests with an
unplanned-list-shape error:

```text
if([true,false],[[x,2*x],[3*x,4*x]],0)
if([x<0,x>=0],[[x,2*x],[3*x,4*x]],[[5*x,6*x],[7*x,8*x]])
```

`Evidence/ListControlShape-Build55-Before.json` preserves the exact requests,
exit statuses, stdout/stderr, version and executable SHA-256. The first case
has three mathematical components at `[1,1]`, `[1,2]`, `[2]`; the second has
four at `[1,1]`, `[1,2]`, `[2,1]`, `[2,2]`. Their path counts follow the source
structure and require no sample coordinate.

This change is a local source checkpoint prepared for the coordinated build.
The new Swift tests have **not yet run at this checkpoint**. No native UI,
complete list-plotting acceptance or first-Beta acceptance is claimed.

## Implementation

`ComponentPlanner` reads literal lists, already captured binding structures,
ordinary broadcasts, compatible conditional branches, known scalar builtin
metadata and nonrecursive user-function source. It never invokes a native
callback or a mathematical value branch to discover a dimension. An immutable
Boolean control selects the appropriate source shape. An input-dependent
control can retain extra axes only where its branches agree structurally.
Opaque returned shapes keep their runtime checks.

The resulting leaves still use `listControlProjection` and the existing
`ListControlRuntime`. The change does not flatten a mathematical result, choose
a new evaluation strategy, replace the calculation engine, evaluate a sibling,
or convert an ordinary eager function call into a masked call. Captured global
shapes still validate subsequent overrides. A user function's free globals
remain separate from caller parameters. Native overrides retain precedence.

Empty outputs require care: a selected scalar builtin can have invalid arity,
an `onDomain` wrapper can have a failing source domain, and a user call can have
an invalid eager argument even when its body returns an empty list. Such
unresolved computed empty shapes retain a runtime leaf. Pure literal empty
axes can disappear without losing a required operation. Shared scalar arity
metadata is consulted for a shape hint and validated by the existing delayed
runtime; consulting it does not throw an unselected call's arity error.

## Verification and remaining limits

The original additional-literal-rank test retains its input and now checks the
three actual component paths and values. `ConditionalComponentShapeTests`
checks the fixed and varying-condition cases, requested nested leaves,
unselected callback count, unknown symbols, division domains, captured lists,
user definitions, changed binding ranks, Boolean control, piecewise values,
opaque function results, empty-result guards, point kinds and reversed ragged
structure. Existing lazy-control, component, cancellation and list tests remain.

The coordinated test command is:

```sh
swift test --jobs 2 --filter 'ConditionalComponentShapeTests|LazyListComponentTests|LazyListControlTests|ComponentEvaluationTests|ComponentCancellationTests|ListSemanticsTests|PlotSeriesIntegrationTests'
```

A scalar/list conflict at a path still has no single stable component family.
Callbacks returning unadvertised list dimensions, recursive/opaque returned
structures and computed empty shapes with unresolved required validation remain
explicit limitations. Source inspection cannot establish the output length of
a function whose result structure depends on a coordinate. These cases remain
in the complete product target; this change does not mark their acceptance.
