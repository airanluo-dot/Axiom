# Exact interval checks before quadratic root projection

This change shares one interval and projection path across real irrational
quadratic solutions, derivative partition samples and original-domain exclusions.
It continues the exact rational-factor solver and [exclusion checks](PolynomialExclusions.md).
It does not establish general higher-degree root isolation or product acceptance.

## Reproduced on the retained Linux helpers

The [original probe and 27-case receipt](Evidence/QuadraticProjection-Build61-Before.zip)
use the frozen CLI and MCP from the [Build 61 copy](PolynomialExclusions.md).
The checkout was clean at `e2b3112fe6181ff2296c256c200a914ddcd1ee17` when
copied. The archive includes the actual executable and resource hashes, version
response, linked library paths, complete requests and raw replies. Its SHA256
is `c333006ab8ae755efeb55bda52b21dedccd2bbfaf505039fca14ce308d1dfc46`.
The frozen helpers each passed **7/27** new fixed cases. No verification issues
were reported. The original checks and tolerances remain unchanged.

* `x^2+1e400*x-1e400=0` returned `resource_limit` for both [0,2] and [−2,−1].
  The positive root is just below 1 and rounds to 1. The other root is less
  than −10⁴⁰⁰. Only the positive root belongs to [0,2]. Neither lies in [−2,−1].
* `x^2-x+1e-400=0` returned `resource_limit` for [0.5,1]. Its small positive
  root underflows when projected and lies outside this interval. The other root
  lies inside it, strictly below 1.
* `x^2-2=0` returned −1.4142135623730951 and 1.414213562373095.
  The negative and positive approximations differed in magnitude by one ULP.
  The two correctly rounded magnitudes are both 1.4142135623730951.

## Calculation

Each radical sign is compared exactly with both original binary64 endpoints
as dyadic rational values. Only roots inside the closed interval proceed to
the existing outward high-precision evaluator. Nonzero in-range roots that
cannot be represented still produce an explicit range error.

Write the root as h ± √q with h = −b/(2a) and q = (b²−4ac)/(4a²). The sign of
the offset accounts for the sign of a. When the terms have opposite signs
and √q ≤ 2|h|, use

```text
(h² − q) / h
─────────────
1 + √(q / h²)
```

The numerator and the ratio inside the square root are formed exactly.
The denominator lies in [1,3], even for a discarded conjugate beyond binary64
range. Other cases use the direct sum or difference with no near-cancellation.
The existing GMP/MPFR interval evaluator certifies one final binary64 value.
The returned exact text retains the original quadratic formula and qualified
`builtin(sqrt,…)`. Use the high-precision evaluator when the formula itself
has intermediate values beyond the ordinary floating-point range.

Every accepted solution still undergoes the original equation residual and
domain checks. A representable projection alone cannot admit a near-pole
candidate when those checks are inconclusive.

## Verification

[QuadraticProjection.json](ValidationCases/QuadraticProjection.json) has SHA256
`2535471f5021ee6df08dd7ed238cbd43878686f9d6401129b7a49d7c834b385a`.
The development checker uses Python Fraction and integer square roots. It
encloses each irrational offset between consecutive multiples of 10⁻¹¹⁰⁰.
The strict rational bounds must prove inclusion or exclusion and, if included,
agree on one binary64 projection. Exact shifted-radical identities and
multiplicities are checked separately. Only the mathematical requests enter
the product. The checker runs with the standard Python library.

```sh
swift test --filter 'QuadraticProjection|PolynomialExclusion|RationalGraph|Solver|NativePolynomialSolve|LearningPolynomial'
swift build --product axiom
swift build --product axiom-mcp
python3 script/test_quadratic_projection_reference.py
python3 script/test_polynomial_exclusions_reference.py
python3 script/test_native_polynomial_solve_reference.py
```

Use the existing identified Swift test host for native Mac verification.
See [DevelopmentProgress.md](DevelopmentProgress.md) for the integrated-source
test records. The pre-change Linux artifact cannot establish those results.
