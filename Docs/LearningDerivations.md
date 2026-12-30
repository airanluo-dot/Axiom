# Shared equation solving and learning derivations

## Implementation and result contract

The Build 46 implementation extends the existing learning mode to recognized
rational-polynomial equations, including higher-degree polynomials with bounded
rational factors or repeated factors. It retains the single Axiom 0.1.0 Beta 1
delivery goal; this module checkpoint is not release acceptance.

[`NumericalCalculus.swift`](../Sources/AxiomMath/NumericalCalculus.swift) owns one
solver execution path. Public `solve` delegates to it without collecting events.
[`LearningAlgebra.swift`](../Sources/AxiomMath/LearningAlgebra.swift) calls the same
path once with an internal observer and builds `EquationDerivation` from its
actual operations and final `EquationSolution`. Learning mode does not rerun a
separate rational-root search or choose a separate root list.

The observer is internal. `EquationDerivation`, `DerivationStep`, and
`EquationSolution` retain their public Codable structure. Each rendered rule has
English and Chinese explanations. Equation-solving steps refer to the whole
equation and keep `path=[]`; they do not invent an original syntax-tree location
for a newly formed quotient. These rules are implemented mathematical operations,
not a general proof assistant or language-model-generated calculation.

## What the recorded operations establish

| Recorded operation | Mathematical statement | Conditions retained |
| --- | --- | --- |
| Empty original arithmetic domain | An eager undefined subexpression prevents a solution throughout the requested interval. | Inversion, cancellation, or a later zero factor cannot create a defined expression. |
| Exact rational-polynomial form | The recognized residual is written as an exact polynomial numerator divided by an exact polynomial denominator. | It is used on the original domain; a nonzero denominator can be cleared there. |
| Original-domain common factor removal | A common factor with a polynomial required to be nonzero cannot vanish on the original domain. Dividing the equation by that factor is valid there. | Its excluded zeros are never added as solutions. This precedes root extraction and repeated-factor reduction. |
| Rational factor extraction | The existing search verifies `P(r)=0` exactly, and actual division gives `P=(x-r)Q` with zero remainder. | The zero-product rule keeps both `x=r` and `Q=0`; previously retained branches remain. Candidates still need original-equation and interval checks. |
| Repeated-factor reduction | For a nonzero rational-coefficient polynomial, `Q=P/gcd(P,P′)` has the same **distinct real zeros** as `P`. | This is equivalence of `P=0` and `Q=0`, **not** the polynomial identity `P=Q`. Original exclusions and earlier root branches remain. |
| Remaining linear or quadratic equation | Existing exact linear transformations or completion of the square produce algebraic candidates. | A negative discriminant removes only that quadratic branch. It does not erase earlier rational roots. |
| Unresolved higher-degree remainder | The remaining equation is shown exactly, with the bounded search's limitation stated. | Numerical candidates do not establish completeness or irreducibility. |

The rational-factor search runs first, preserving actual division steps for
examples such as `(3*x+1)^3=0`. Only when it returns no factor and the remaining
degree exceeds two does the solver reuse the existing `Polynomial.gcd` and exact
division operations. The division remainder must be zero and the quotient degree
must decrease before the reduction is used. A degree greater than two after this
reduction still follows the existing numerical path with `isComplete=false`.

Repeated rational linear factors are recorded as actual successive divisions.
Their root branches are deduplicated by exact `Rational` value; multiplicity does
not mean additional distinct solutions. Repeated irrational factors use the
separate `square-free-distinct-roots` rule, so the explanation does not suggest
that an unverified rational factor was discovered.

## Final results and interval semantics

The final step reports the same solver's original-expression and interval checks.
It preserves the distinction between no solution, identity on the original
domain, finite accepted candidates, and an undetermined result.

`solution.roots` contains approximate binary64 display coordinates for all
returned roots. `solution.exactRoots` contains the available exact expressions for
some or all of those same roots; it is not a second independent list of solutions
and is not guaranteed to align with `roots` by index. The final learning step
therefore displays the exact-value list and **all** returned coordinates
separately. It does not omit numerical coordinates when at least one exact value
is available.

Distinct exact values can share a display coordinate. Interval membership for
exact rational and quadratic algebraic roots is determined before display
rounding, using the existing exact interval checks. The learning layer never
rechecks membership or merges solutions using the displayed Double. Its
completeness wording comes directly from `solution.isComplete` and applies only
to the requested interval.

The shared validator still evaluates the original equation. Near-pole candidates
that cannot be verified remain unresolved; the learning explanation cannot turn
them into a complete solution merely because an algebraic candidate was derived.
When the remaining polynomial is a nonzero constant, that branch contributes no
root while earlier branches remain. A zero residual describes an identity only
where the original equation is defined.

## Covered examples and continuing limits

| Input or situation | Shared outcome and explanation |
| --- | --- |
| `(3*x+1)^3=0` | Three actual rational-factor divisions, one distinct exact root `-1/3`, complete in an interval containing it. |
| `(3*x+1)*(x^2+1)=0` | The negative-discriminant quadratic contributes no real root; the earlier root `-1/3` stays. |
| `(x^2-2)^2=0` | Actual GCD reduction to a quadratic, exact radical candidates, and original-equation validation. |
| `(x^2-2)^2/(x^2-2)=0` | All potential zeros are original-domain holes, so no solution is introduced by repeated-factor reduction. |
| `(x^3-x-1)^2=0` | Repeated factors are removed, but the remaining cubic still has numerical candidates and no completeness claim. |
| `(3*x+1)*(x^3-x-1)=0` | The exact rational root and every accepted numerical coordinate remain visible; the unresolved cubic keeps the result incomplete. |
| `((x-1)^2-2e-40)^2=0`, interval `[0.5,1.5]` | Two distinct exact roots both display as `1`; multiplicity removal and display coincidence do not merge them. |
| `1/(1/0)=0` | The trace reports the original empty arithmetic domain, not an identity. |
| `sin(x)=0` | No supported rational-polynomial derivation is fabricated. `explain.solve` reports `unsupported`; the native tool's explicit fallback is documented separately. |

The existing rational-root search bound is unchanged: after clearing coefficient
denominators, its integer constant and leading coefficients must satisfy the
existing limit of `1_000_000`, except for its zero-root and linear special cases.
Repeated-factor reduction can legitimately expose a low-degree equation even
when the original polynomial exceeds this search bound. For example,
`(1001*x+1)^3=0` now reaches an exact linear solve through GCD reduction. A
square-free polynomial such as `(1000001*x+333333)*(x^2+1)=0` does not acquire a
general exact-factorization or completeness claim.

The existing symbolic, coefficient, and polynomial-power limits remain in force.
GCD and division preserve their cancellation checks, and the new reduction
requires strict degree progress. Evaluation-budget errors and cancellation
propagate from the shared solve; they are not converted into `unsupported`, an
empty solution, or a successful partial derivation. No new factor-search
algorithm, runtime process, library, or network service is introduced here.

## Actual verification and reproduction

The coordinated Build 46 Linux Swift 6.2 run passed **57 targeted XCTest cases**,
then the complete **682 XCTest + 49 Swift Testing** suite with no failures. This
includes the learning observer, exact division identities, retained branches,
original-domain holes, strict interval boundaries, shared display coordinates,
unresolved remainders, and the unchanged rational-search-bound control. The
cancellation regression cancels at the actual repeated-factor callback and
requires cancellation to propagate before a result is returned.

Focused test sources:

- [`LearningAlgebraTests.swift`](../Tests/AxiomMathTests/LearningAlgebraTests.swift)
- [`LearningPolynomialSolveTests.swift`](../Tests/AxiomMathTests/LearningPolynomialSolveTests.swift)
- [`RationalFactorSolverTests.swift`](../Tests/AxiomMathTests/RationalFactorSolverTests.swift)
- [`SquareFreeSolverTests.swift`](../Tests/AxiomMathTests/SquareFreeSolverTests.swift)

After verifying the fixed native dependencies, reproduce the mathematical subset
with:

```sh
swift test --jobs 2 --filter 'LearningAlgebraTests|LearningPolynomialSolveTests|LearningPolynomialCancellationTests|RationalFactorSolverTests|RationalFactorSolverCancellationTests|SquareFreeSolverTests|SquareFreeSolverCancellationTests|SolverDomainPrecisionTests|SolverCancellationPropagationTests'
```

The actual executable protocol/reference checks and CI identifiers are recorded
centrally in [`Verification-2026-12-31.md`](Verification-2026-12-31.md) and
[`DevelopmentProgress.md`](DevelopmentProgress.md). Native fallback behavior is
documented in [`NativeLearningSolve.md`](NativeLearningSolve.md). These portable
mathematical checks do not claim macOS UI execution, physical acceptance, or full
Beta release acceptance.
