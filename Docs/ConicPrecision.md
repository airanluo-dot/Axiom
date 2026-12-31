# Conic incidence before numerical projection

This is an internal repair for the single complete `v0.1.0-beta.1` goal. It
does not establish full conic, native interaction, or physical acceptance.

## Original executable evidence

`Evidence/ConicPrecision-Build55-Before.json` records actual Build 55 executables
from source `632438bce975256b9b384708d597e38802d0c3c0`, including requests, raw
CLI/MCP responses, executable/resource hashes and version responses. Both
interfaces pass **3/26** fixed checks, with no harness/transport verification
issues. Failed checks include several different problems: wrong topology,
unsupported arc pairing, loss of exact result types, and unpreserved irrational
rounding. The count is not a product completion measure.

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

The coordinating worktree performs the actual Swift build and current-binary
checks. At this document's creation, that validation is pending. The independent
fixture is `ValidationCases/ConicPrecision.json`; its 26 expectations come from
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
