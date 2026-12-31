# Conic incidence before numerical projection

This is an internal repair for the single complete `v0.1.0-beta.1` goal. It
does not establish full conic, native interaction, or physical acceptance.

## Original executable evidence

`Evidence/ConicPrecision-Build55-Before.json` records actual Build 55 executables
from source `632438bce975256b9b384708d597e38802d0c3c0`, including requests, raw
CLI/MCP responses, executable/resource hashes and version responses. Both
interfaces pass **3/26** original fixed checks, with no harness/transport verification
issues. Failed checks include several different problems: wrong topology,
unsupported arc pairing, loss of exact result types, and unpreserved irrational
rounding. The later `Evidence/ConicPrecision-Expanded-Build55-Before.json`
retains all 26 inputs and adds three direct `geometry.conicIntersections` calls;
Build 55 passes **4/29** through each interface, again with no verification
issues. Both original receipts are retained. The count is not a product
completion measure.

The original request

```text
intersections(circle((0,0),1),conic(1,0,1,0,0,-(1+1e-30)))
```

reports infinitely many intersections in Build 55. Its exact squared radii are
`1` and `1+10^-30`, so the concentric real circles are disjoint. The first loss
occurs in `GeometryFunctionBridge.normalized`: after normalization, two distinct
exact coefficient ratios become the same binary64 value. The numerical conic
backend then treats the changed equations as proportional. Altering tolerance
cannot restore the discarded coefficient difference.

## Implementation

The existing GMP `Rational` and certified MPFR projection now serve shared
degree-two incidence operations. No new dependency, external process or product
Python runtime was added.

- General quadratic coefficients, circles, and unrotated ellipse/hyperbola/
  parabola parameters are retained as rational values before rendering.
- Empty and singleton conic loci use exact determinant, completed-square and
  incidence predicates. A tolerance cannot turn an empty locus into a point.
- Point, line, closed segment and ray intersections substitute into the original
  quadratic. The discriminant and the path's parameter interval remain exact.
- General quadratics representing circles join the established exact circle
  path, including irrational radii represented by exact squared radii.
- A pair with proportional quadratic parts reduces to a line or a nonzero
  constant. Concentric axis-aligned pairs reduce to a two-variable linear system
  in the squared coordinates. Tiny differences between the x² and y²
  coefficients therefore retain their empty, tangent, two-point or four-point
  outcomes.
- Supported arc/conic pairs filter the resulting points through the original
  closed arc membership predicate. Supporting-circle points outside the arc are
  excluded; source-defined endpoints stay included.
- The general numerical fallback clears rational denominators and common
  integer content, then applies power-of-two scaling. It must preserve every
  coefficient ratio. If that is impossible in binary64, it reports
  `non_convergence` instead of solving a changed conic.
- The numerical backend computes proportionality, finite-locus classification
  and both resultants with the existing GMP rationals. Only an exact common
  component can produce an infinite-intersection diagnostic. A vanished
  floating-point back-substitution is an unresolved numerical result.

Approximate display conversion remains separate and unchanged. General quartic
root refinement remains the existing bounded numerical implementation, with
residual reporting and explicit limits; it is not a symbolic completeness proof.

## Verification and current status

Source commits `53f92c0` and `5e17772` contain the first implementation and one
Swift initializer-overload correction. The initial compile failure at
`RationalConicPolynomial.swift` was retained by the coordinating agent in
`conic-targeted.log`; it did not execute product tests. No assertion or expected
mathematical result was weakened by that correction.

The first executable targeted run had 57 passes and one failure. The direct
conic API returned y = ±0.7071067811865676 instead of the independently rounded
±0.7071067811865476 for two nearly proportional binary64 quadratics. Its raw
request and response are in
`Evidence/ConicPrecision-Candidate-Numerical-Before.json`, distinctly labeled as
candidate-source evidence rather than the Build 55 baseline. Commit `d7a30a7`
routes this direct API through the same exact quadratic reduction already used
by typed evaluation. The original 1e-14 assertion remains unchanged. The
coordinating Linux run then passed **all 58 Conic/Elementary/Arc XCTest methods**
(`conic-targeted-final.log`).

The coordinating worktree compiled the integrated source and ran the expanded
29-case fixture through the actual CLI and MCP: both passed29/29 with no
verification issues. The full Build57 run also retains all58 targeted methods.
`Evidence/Build57-ReferenceResults.json` indexes the same-source execution. The independent fixture is
`ValidationCases/ConicPrecision.json`; its expectations come from
elementary elimination, exact rational inequalities and fixed 100-digit Python
`Decimal` square roots. Expected results never enter the product request.

```sh
swift test --filter 'Conic|ElementaryIntersection|Arc'
python3 script/test_conic_precision_reference.py --binary-dir .build/debug
python3 script/test_arc_intersections_reference.py --binary-dir .build/debug
python3 script/test_exact_geometry_reference.py --binary-dir .build/debug
```

The new result is written to `artifacts/conic-precision/ReferenceResults.json`.
Retain that complete receipt alongside the original Build 55 failures. A
successful fixed fixture is partial evidence only. In particular, arbitrary
rotated arc/conic combinations, general quartic completeness, unresolved exact
coefficient ratios, native UI and physical acceptance remain separate work.

## Subsequent factorable-resultant source checkpoint

`FactoredConicIntersections.md` records the next isolated change based on Build
58: existing exact reductions remain first, followed by the already integrated
native QQ polynomial factorizer and a narrow mature Sturm zero-real-root proof.
It retains the original projection guard. One preserved case ID,
`unresolved-general-coefficient-projection`, now has a stronger exact-path
expectation because its original equations reduce to `x*(x+y)=0`; the original
Build 58 rejection remains in the new probe evidence. Generic irreducible real
quartic coordinates are still explicitly unresolved. The new checkpoint has
local C ABI verification and saved failing Build 58 interfaces; its new Swift
and machine-interface results must come from the coordinating root's build and
are not asserted by the earlier Build 57 pass recorded above.
