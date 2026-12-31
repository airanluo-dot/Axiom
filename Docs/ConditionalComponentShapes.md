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

The first coordinated Linux target run exposed 22 failed assertions across
66 tests: the parser represents `true` and `false` as fallback bindings, which
the initial immutable-control check did not recognize. Those failures were
retained. The follow-up source fix records and validates the fallback Boolean
values on which a structural proof depends. Its coordinated rerun passed all
34 `ConditionalComponentShapeTests`, `LazyListComponentTests` and
`LazyListControlTests`; the previously failing assertions were retained.
The source checkpoints are `a360d261bc350e1077dae5836ea5da101c6a9b34` and
`f3ce3858215469badc19b7a9c426f4aafaf6c072`. These are local branch commit IDs;
the integration branch uses cherry-picked commits and records its own evidence.
The new CLI/MCP reference suite below has a real failing Build 55 baseline;
its post-fix run now passes all seven cases through each actual interface, with no verification issues. Final source evidence is indexed in `Evidence/Build56-ReferenceResults.json`. No native UI, complete
list-plotting acceptance or first-Beta acceptance is claimed.

## Implementation

`ComponentPlanner` reads literal lists, already captured binding structures,
ordinary broadcasts, compatible conditional branches, known scalar builtin
metadata and nonrecursive user-function source. It never invokes a native
callback or a mathematical value branch to discover a dimension. An immutable
Boolean control selects the appropriate source shape. An input-dependent
control can retain extra axes only where its branches agree structurally.
Opaque returned shapes keep their runtime checks.

Nested list conditions with compatible result axes are addressed by the
subsequent targeted correction in `NestedConditionalShapes.md`. Its own Build
57 failure receipt and post-fix validation status are kept separate from the
original seven cases below.

Builtin Boolean spellings are shadowable bindings, not unconditional parser
literals. A proof using an unshadowed `true` or `false` records its value in the
component plan. A later evaluation override that changes that value requires
recreating the plan. A preexisting user binding with that spelling remains
dynamic; compatible branch shapes can still be planned without freezing its
value. This guards the mathematical assumption used to choose a result rank.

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

`script/test_conditional_component_shapes.py` sends seven actual `plot2d`
requests from `ValidationCases/ConditionalComponentShapes.json` through both
CLI and MCP. It checks the one-based paths, every returned finite coordinate
against independently computed exact rational line values, and agreement of
the two interfaces. The changing-control example exercises both negative and
nonnegative coordinates; no coordinate is used to infer a component shape.
The expected structures and line formulas are used only by the verifier.

| Fixed case | Expected component paths |
| --- | --- |
| Literal selected rank | `[1,1]`, `[1,2]`, `[2]` |
| Varying condition, same branch rank | `[1,1]`, `[1,2]`, `[2,1]`, `[2,2]` |
| Nested control and results | `[1,1,1]`, `[1,1,2]`, `[1,2]`, `[2,1,1]`, `[2,1,2]` |
| Selected empty branch with scalar sibling | `[2]` |
| Reversed ragged source | `[1,1]`, `[1,2]`, `[2]` |
| Scoped selected rank | `[1,1]`, `[1,2]`, `[2,1]`, `[2,2]` |
| Entirely empty literal result | No members; zero evaluation count |

The retained actual Build 55 binaries failed all seven cases through each
interface. `Evidence/ConditionalComponentShapes-Build55-Before.json` preserves
the raw process results, protocol responses, actual version and SHA-256 hashes.
It explicitly distinguishes the verifier checkout from the independently
inspected retained Build 55 source checkout. The receipt has no protocol or
verifier failures; the failures are the product's original unplanned shapes.
Run the same requests against newly built matching binaries with:

```sh
python3 script/test_conditional_component_shapes.py --binary-dir .build/debug
```

The script does not compile Swift. `--baseline` accepts a separately identified
older binary version but still returns failure for mathematical mismatches.
It retains process stdout/stderr, all replies, source fingerprints and binary
hashes, and rejects changes to the measured source or binaries during the run.

A scalar/list conflict at a path still has no single stable component family.
Callbacks returning unadvertised list dimensions, recursive/opaque returned
structures and computed empty shapes with unresolved required validation remain
explicit limitations. Source inspection cannot establish the output length of
a function whose result structure depends on a coordinate. These cases remain
in the complete product target; this change does not mark their acceptance.
