# Exact rational graph features

The shared `analyze` operation, document inspector and graph intent retain
the original expression's restrictions. For example, `1/(x²−2)` has two
poles. The corresponding holes in `(x²−2)/(x²−2)` remain excluded from
the constant reduced expression. Evaluating at the nearest binary64 point
had produced spurious finite features for both examples.

## Reading the result

- `unboundSymbols` lists missing names for structurally inspectable inputs.
  An unresolved name keeps the classification unresolved until a numeric
  binding is available. Opaque symbolic scopes may omit this field.
- `rational.realPoleCount` and `rational.realExclusionCount` count distinct
  real locations over the whole real line when established. `verticalAsymptotes`
  lists exact locations in the requested viewport, with pole order and the
  signs of the two infinite limits. Some factors give a count without
  giving individually proved locations. An omitted count remains unknown.
- For a proved extremum or horizontal inflection, `contactOrder` is the
  first nonzero derivative order. `exactX` and `exactY` are source strings.
  The display coordinates may coincide for distinct exact inputs. Compare
  exact locations before grouping points.
- The optional keys keep older reports readable. `stationaryCandidates`
  records the original derivative solver's result, which can be incomplete.
  Only `keyPoints` carries the contact classification.

## Method and evidence

After exact GCD reduction to N/D, the derivative numerator is N′D−ND′.
If its zero has multiplicity m at a point of the original domain, the
contact order is m+1. Divide out that factor exactly and determine the
right-hand sign, accounting for the derivative of the factor itself.
The denominator square is positive there. For even contact order the sign
selects minimum or maximum. An odd contact order above one indicates a
stationary inflection. Original denominator and nonpositive power exclusions
are checked independently. For a pole, use the reduced denominator's
multiplicity and the signs of the numerator and remaining denominator.

The implementation uses the pinned FLINT factorization for rational
polynomials through degree 64 and GMP arithmetic in each rational or real
quadratic field. This exact-location path handles linear and quadratic
factors. Some irreducible cubic and quartic factors permit an exact global
root count. Higher-degree numerical candidates retain their own evidence
and limitations. No global enumeration is inferred from an empty viewport.

Run `python3 script/test_graph_contact_reference.py` after rebuilding the
two helpers. The [fixed checks](ValidationCases/GraphContacts.json) include
end behavior, true exclusions, coincident display coordinates and contact
orders through 64. The [earlier real probes](Evidence/PlotFeatures-Build63-rational.json.gz)
and [non-rational probes](Evidence/PlotFeatures-Build63-other.json.gz) are
retained for comparison. The [validation archive](Evidence/Cloud-GraphContacts.zip)
also includes the 144-case SymPy 1.14.0 generator and raw responses. From
the repository root run the extracted `logs/contact_grid.py` with Python
and SymPy to repeat that development-only check. Its default output location
is the original scratch directory.

## Affine elementary arguments

The optional `elementary` result covers an unshadowed, supported elementary
operation with argument ax+b, a and b rational and a nonzero. The source must
have no variable denominator or other original exclusion inside the affine
argument. Inputs such as `cos(x*x/x)` and `sin(x+0*x^0)` therefore cannot
borrow the total-domain rules of an affine input. A user definition called
`tan` keeps its own semantics, while `builtin(tan,x)` selects the standard
function. Other compositions fall back to the existing guarded analysis.

The angle unit determines the grid of quarter turns. For radians, outward
bounds for π must agree on the first and last integer grid indices as well
as each reported binary64 coordinate. The code increases working precision
at a close boundary. In particular, the exact π/2 lies above its nearest
binary64 approximation. The viewport ending at that approximation excludes
the tangent pole. An interval from the approximation to its next larger
binary64 neighbor includes it. The point budget limits enumeration.

The report lists the available left and right infinite limits and the
direction of each horizontal asymptote. A missing side of a logarithmic or
inverse-function boundary has no adjacent real branch. Negative slopes
reverse argument order. Local extrema at finite domain endpoints remain
distinct from zeros of the derivative. Prime examples include the minimum
of `sqrt(3*x-1)` at x=1/3 and the single right-hand divergence of
`log(2*x+1,1/2)` at x=−1/2. This is local feature analysis of the real
branch. An independent numerical search can remain undetermined.

Run `python3 script/test_elementary_graph_reference.py` with both built
helpers. The [fixed 77 cases](ValidationCases/ElementaryGraphs.json) include
two angle units, reversed inputs, pole sidedness and exact viewport limits.
The source generator uses independent mpmath 1.3.0 probes at 130 and 240
decimal places. A separate Swift test checks large phase offsets. Its
initial failure is retained with the [real protocol outputs](Evidence/Cloud-ElementaryGraphs.zip).
Constant powers follow the existing scalar exponent and magnitude bounds.
The degree limit for powers of a variable is unchanged. The report's
analytic coordinates do not by themselves certify plot rasterization.
