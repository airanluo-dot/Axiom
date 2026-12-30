# Automatic function information

The native inspector, `axiom analyze`, structured requests, and MCP use the
same `FunctionFeatureAnalyzer` and document engine. Selecting a scalar
expression or explicit two-dimensional graph starts a cancellable analysis
using the document's x interval, variables, functions, and angle unit. A graph
axis overrides a same-named document scalar only for this analysis.

```json
{
  "operation": "analyze",
  "arguments": {
    "expression": "(x^2-2*x-35)/(x-7)",
    "lower": -10,
    "upper": 10,
    "compareExpressions": ["x+5", "12", "0"],
    "maximumPoints": 256
  }
}
```

This example has a zero at -5 and a removable hole at x=7 with limit 12.
The graph agrees with x+5 on its original domain. It has no intersection with
y=12 because the only algebraic candidate is the excluded input 7. Neither
factor cancellation nor an identity result restores that point.

## Report contract

- `domain.conditions` retain each condition's branch guard and the actual
  captured lexical scope. `with` updates the appropriate global scope for
  called functions; ordinary function parameters remain local. Arguments
  are captured before an inner binder can shadow their free symbols.
- `domain.boundaryCandidates` pair structural equations with `when` guards.
  `boundaryExpressions` is only a compatibility projection. Neither field
  alone proves a boundary or a singularity. The analyzer checks local branch
  activity, original expression values, and marks remaining finite boundaries
  as candidates. It does not report an inactive piecewise denominator as a
  singularity of the selected branch.
- `domain.freeSymbols` is a conservative, scope-aware dependency result. Nil
  means an opaque operation prevents completeness; the report then uses
  `classification: unresolved` rather than claiming a constant.
- `rational` is present only for the supported exact rational-polynomial
  grammar, with bounded integer powers and exact scalar coefficients. It
  retains exclusions from the original eager arithmetic tree, separates poles
  and holes by polynomial GCD, and obtains horizontal, oblique, or higher
  polynomial asymptotes by exact division. A grammar mismatch is nil, not an
  empty-domain proof.
- `domainConditionsComplete` refers to this exact rational analysis. The
  elementary-function conditions are useful constraints, but complex
  intermediates can extend an expression's final real-valued domain; no
  general complete real-domain proof is claimed for them.
- `zeros`, `stationaryCandidates`, and each `comparisons[].solution` keep the
  shared solver's separate `finite`, `none`, `identity`, and `undetermined`
  statuses. `isComplete` is scoped to the requested interval. Failure to
  locate a numerical root is not proof that no root exists.
- A `keyPoints[]` or comparison point has `x`, `y`, `kind`, `isProven`,
  `method`, optional `exactX`/`exactY`, and `locationIsApproximate`. Exact
  rational coordinates are checked against the original expression before
  conversion to display coordinates. Near a pole, substituting the rounded
  coordinate can give a very different value; this does not invalidate the
  verified exact root. Several exact roots can share a binary64 projection.
- Exact rational stationary points can use the first nonzero higher
  derivative, through order eight, to distinguish a local minimum, local
  maximum, and stationary inflection. Other extrema are finite-sampling
  candidates and never acquire proof status from a few nearby points.
- The inspector displays up to the first 32 other enabled two-dimensional
  graph blocks for pairwise intersections and states when more are omitted.
  Unsupported implicit or region comparisons retain individual diagnostics.

The maximum point budget is 1–4096, default 256. Up to 32 comparison expressions
and 64 structural boundary equations are searched per call. An omitted
boundary-search remainder is explicit in the notes. Cancellation and exhausted
evaluation budgets propagate; they never become a fabricated complete
no-solution result. Symbolic polynomial analysis limits degree to 64 and
expression nesting to 128, with separate bounded traversal budgets.

## Current scope

This operation analyzes a scalar function, a `y=...` graph, or an equivalent
`...=y` graph. Implicit relations and inequality regions have their own plotting
and solving operations; they are not silently turned into single-valued
functions here. List-valued graphs retain their component identities in the
plot-series APIs. Extending automatic key-point analysis to every such family
remains part of the unified Beta 1 goal and is not represented as completed
acceptance by this document.

The regression cases are in `FunctionFeatureAnalysisTests`,
`ExpressionDomainAnalysisTests`, `RationalGraphAnalysisTests`, and the shared
original-domain solver tests. The verification log records which commits have
actually run; source availability alone is not a native acceptance result.
