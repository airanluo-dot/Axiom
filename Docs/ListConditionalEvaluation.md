# List logical and conditional evaluation

This implements the list-control gaps recorded by the Build 51 scientific
scope audit and retained in `ScientificComparisonAndScope.md`. It is part of
the same Axiom 0.1.0 Beta 1 delivery. Source implementation and newly written
regressions are not a claim of native or full product acceptance.

## Shared semantics

`and`, `or`, `not`, `if`, and piecewise expressions accept nested Boolean lists.
Conditions still require actual Boolean values; a nonzero number is not an
implicit Boolean. At each list level, a demanded list operand or branch must
have the same length as the controlling list. Atomic values broadcast over that
axis. Empty controls return an empty list without evaluating either value
branch. A branch's shape, undefined symbols, callbacks, arithmetic, and later
piecewise conditions are not evaluated at positions where it is not selected.

Existing scalar short circuits keep their original result shape:

| Expression | Result |
| --- | --- |
| `false and [true,false]` | scalar `false` |
| `true or [false,true]` | scalar `true` |
| `true and [true,false]` | `[true,false]` |
| `false or []` | `[]` |
| `if(true,[1,2],missing)` | `[1,2]` |
| `[false,false] and missing` | `[false,false]` |
| `if([],1/0,missing)` | `[]` |

List short circuits are applied separately to each position. For example, with
`x = [-1,0,2]`, `(x!=0) and (1/x>0)` gives `[false,false,true]`. The reciprocal
at zero is not evaluated. With `x = [0,2]`, `if(x!=0,1/x,0)` gives the exact
list `[0,1/2]`. A missing final branch remains a domain error at any demanded
position for which no condition holds. The first true piecewise branch wins.

Ordinary user function calls retain eager argument evaluation. Defining
`discard(x)=1` does not make `discard(1/0)` valid. A user function receives its
complete list parameters, and the function body chooses the appropriate
operations. There is no automatic conversion of every user function into a
scalar function:

| Definition and call | Result and reason |
| --- | --- |
| `g(x)=sum(x)`; `g([1,2,3])` | `6`; the reducer consumes the complete input. |
| `f(x)={x<0:sum(x),x}`; `f([-1,2])` | `[1,2]`; the negative position uses the sum of the original complete list. |
| `h(x,data)=if(x!=0,1/x,mean(data))`; `h([0,2],[10,20,30])` | `[20,1/2]`; the independent three-element dataset is not zipped to the two-element control. |
| `f(t)={t<0:-t,t}`; `f([-2,0,3])` | `[2,0,3]`; the conditional body acts on list positions. |

An ordinary call in a selected branch is still a whole call. Thus masking an
outer branch does not silently rewrite a whole-list reducer or a nonbroadcast
user/native function into separate scalar calls. Native functions keep their
declared `FunctionBroadcast` metadata, including `.arguments` for preserving
data-list arguments. Native implementations still take precedence over user
definitions; `builtin(...)` bypasses both overrides.

## Implementation boundaries

`LazyListControl.swift` stores delayed structural trees whose atomic operations
use `ComponentEvaluationFrame`. Both ordinary evaluation and component plans
use the same `ExpressionEvaluator` instance for a control operation. Its step
and recursion counters, global function scope, actual function dispatcher, and
random ordinal are not replaced with fresh sampling sessions.

One demanded scalar branch is computed once and can supply several selected
positions. An unselected callback is not invoked to discover a type or length.
The frame caches actual values and a control runtime; deferred trees capture
their builder, and the builder holds an unowned reference to the owning frame,
so that cache does not retain itself. A new frame is used for the next component
session evaluation, preserving changed bindings and the existing shared session
budget. Cancellation and resource errors propagate without conversion into
false conditions, missing values, or partial success.

`with`, comprehensions, and `onDomain` keep their existing scope and eager input
or source-domain checks. A called function's free globals are separate from its
caller's parameters. Ordinary document and independent globals use the frame's
actual value bindings; recording a possible branch dependency does not eagerly
read that variable. For example, selecting the first component of
`if([true,false],sin(0),x)` does not require a binding for the unselected `x`.
Explicit `with` overrides retain their original scope and eager input contract.
Normal scalar builtin arity is checked when a delayed call
is actually entered, including selected nested empty lists. Unselected calls
and empty controls do not perform that check. The other typed constructor
contracts continue to be enforced by their existing dispatchers when an atomic
call is reached; this module does not centralize all constructor arity metadata.

## Component planning and limits still present

The planner captures a fixed control shape and uses source syntax and captured
binding shapes to retain additional proven result axes. An immutable control
selects its branch shape; a varying control needs compatible branch shapes.
Only the requested projection is materialized. It does not
sample an independent coordinate, execute a native callback, or evaluate a
new control merely to discover a shape. Existing selective component semantics
for user parameters remain: used list members can be selected structurally,
whereas ordinary expression evaluation still eagerly evaluates the original
call arguments.

The following restrictions remain explicit rather than being described as
complete list plotting support:

- A scalar short-circuit condition depending on an independent coordinate and
  a list RHS can change result rank. Such a component plan is unsupported;
  ordinary evaluation still produces the correct scalar or list result.
- Known extra dimensions are now retained by source structure. For example,
  `if([true,false],[[1,2],[3,4]],0)` has paths `[1,1]`, `[1,2]`, and `[2]`.
  A varying list condition can select between branches with the same known
  additional axes. The shared runtime still performs every mathematical call.
  Unknown callback results and branches that change scalar/list rank keep their
  explicit unplanned-shape error. Empty computed results which might require
  argument/condition validation retain a runtime leaf rather than dropping that
  validation. Pure literal empty dimensions can be omitted safely.
  See `ConditionalComponentShapes.md` for the current verification status.
- Opaque functions are evaluated using their real eager call contract once
  demanded. This implementation does not promise elementwise laziness within
  every function that happens to return a list.
- Graph components preserve the existing restriction on unmaterialized
  `random`/`shuffle` calls. A selected call reports `unsupported_operation`,
  including a call reached inside a user function or a distribution member;
  an unselected call does not run. Ordinary evaluation retains the shared
  deterministic random frame and ordinal. A registered native override keeps
  its own declared behavior.

## Regressions and validation status

`LazyListControlTests` contains 16 tests for the original failures, strict and
masked domains, nested/empty/mismatched controls, missing and first-match
branches, reducers, ordinary eager arguments, native overrides and argument
metadata, lexical scope, recursion budgets, shared random state, and actual
task cancellation. `LazyListComponentTests` contains nine tests for selected
graph components, changed bindings, shared callback caching, scope, retained
eager scalar arguments, unselected global dependencies in direct and nested
calls, explicit shape limits, random-order restrictions, and session budgets.
Existing component and scientific tests are retained.

The coordinated Build55 execution passed all25 new tests inside59 focused
regressions, followed by864 XCTest and58 Swift Testing with zero failures/errors.
All existing independent mathematical/protocol suites also passed. The new
`Docs/ValidationCases/ListControl.json` fixes32 independent mathematical cases;
actual CLI and MCP each passed all32, versus7/32 in the unchanged Build54 baseline.
`Evidence/Build55-ReferenceResults.json` indexes original inputs/outputs, test XML,
source/binary/resource identity and the historical failures. The focused command is:

```sh
swift test --jobs 2 --filter 'LazyListControlTests|LazyListComponentTests|ComponentEvaluationTests|ComponentCancellationTests|ListSemanticsTests|ExactComparisonAndSortTests'
```

The two new verifier files and their CI hooks were added after the full test
run; the evidence includes a recomputed fingerprint proving Sources, Tests,
version and dependencies are byte-identical. Native UI/graph behavior and every
coverage row remain subject to the existing acceptance gates.
