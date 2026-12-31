# Rational partial-fraction integration

## Scope and independent baseline

This work continues CAS-010 within the complete 0.1.0 Beta 1 target. It does
not reduce the original requirements, change any release gate, add a dependency
or claim complete symbolic integration.

The isolated branch is `codex/rational-partial-fractions-20261231`.
Its initial source is `1947e0dc5538adb2fbfee28e7e272b1dc23a6edc`,
the source checkpoint containing the separately verified Sturm solve repair and
its permanent before/after evidence. Product integration source remains unchanged
in this initial baseline. No result is claimed before the actual workflow runs.

The existing rational primitive rule handles a denominator of degree at most
two after common-factor reduction. Other existing elementary substitution and
integration-by-parts rules already work and must retain priority. The missing
finite path is decomposition into verified rational linear and quadratic factors,
including repeated factors. An irreducible factor above degree two remains an
explicit unsupported boundary in this repair.

## Fixed mathematical checks

The 20 fixed cases in
`Docs/ValidationCases/RationalPartialFractionIntegration.json`
cover distinct and repeated linear factors, nonmonic coefficients, multiple and
repeated positive quadratics, polynomial quotients, cancelled holes, original
poles, user definitions, reserved auxiliary functions, degree mode, an alternate
variable, retained zero/quadratic/substitution rules and an unsupported quartic.
They specify 104 allowed sample inputs, 39 connected-component intervals and
28 original singular inputs. Intervals never cross a declared original pole.

The checker asks each actual CLI and MCP to integrate the original input,
differentiate the expression actually returned, and evaluate those returned
expressions. Test-only independent primitives are never supplied as answers or
integration inputs. A bounded Python Decimal interpreter verifies the independent
reference derivative, logarithms and inverse tangents at 110 decimal digits.
Inverse tangent uses its convergent series with argument reduction and the
Machin identity, independently of the product's native math backend.

Each returned derivative is compared to the independent rational integrand.
Primitive increments are checked on each original connected real component,
so arbitrary additive constants cancel without identifying components across
singularities. The fixed absolute tolerance for both checks is 2e-11.
Both the primitive and its derivative must reject all 28 original singular
inputs through the actual structured error envelope. Exact cancelled holes stay
excluded. Every request, response, executable/resource hash and source identity
is retained.

Nine public API XCTest methods additionally preserve the existing valid
5000-bit coefficient direct-substitution rule, the native factor input budget
and operation cancellation. The original five elementary, eight function
context, two automation context, seven Sturm and eight native solver methods
are retained. The original 21 factor, 22 Sturm and 32 lazy list-control helper
cases run independently of failures in the new suite. No old tolerance,
expectation or input is edited.

## Proposed implementation boundary

Use the existing FLINT rational factorization, which already verifies its exact
product, followed by the existing GMP-backed `MathMatrix.reducedRowEchelonExactly()`
for finite coefficient matching. The decomposition must be recombined and
compared coefficient by coefficient before it becomes a primitive.
Existing polynomial division, quadratic primitives, original-source
`onDomain`, lexical expansion and generated-builtin qualification remain in use.
The new path must be the last supported fallback, so an optional factorization
budget cannot reject an expression already handled by an existing rule.

Linear powers have elementary rational/logarithmic primitives. A repeated
quadratic can use the finite reduction recurrence based on its derivative and
the already supported single quadratic primitive. An unsupported higher factor,
resource limit, invalid denominator or cancellation must not be converted into a
guessed primitive or a successful empty result. This is a bounded mature-library
integration, not a new general factorization or root-isolation implementation.

The coefficient-matching method and the need for division before a proper
fraction decomposition are documented in
[OpenStax Calculus Volume 2, 3.4](https://openstax.org/books/calculus-volume-2/pages/3-4-partial-fractions).
The repository's existing FLINT/GMP/MPFR locks and build receipts remain the
dependency authority; runtime evaluation does not call Python or external
processes.

## Reproduction

```sh
python3 script/build_native_math.py --check
python3 script/verify_swiftmath.py
python3 script/version.py
python3 script/test_rational_partial_fractions_reference.py --check-reference
swift build --jobs 2 --product axiom
swift build --jobs 2 --product axiom-mcp
swift test --parallel --jobs 2 --filter 'RationalPartialFractionIntegrationTests|ElementaryIntegrationTests|IntegrationFunctionContextTests|IntegrationContextOperationTests|SturmZeroRootSolveTests|NativePolynomialSolveTests' --xunit-output artifacts/rational-partial-fractions/Tests.xml
python3 script/test_rational_partial_fractions_reference.py --binary-dir .build/debug
python3 script/test_polynomial_factor_reference.py
python3 script/test_sturm_zero_root_solve_reference.py
python3 script/test_list_control_reference.py
```

The branch-limited Linux workflow preserves actual XML, full helper receipts,
source fingerprints, unchanged fixture hashes and all failures independently.
No additional Mac workflow is started. Native and complete product acceptance
remain with the full source-specific integration gate.

## Actual unchanged-product baseline

Source `bb17c35dc7367c69aa93f9bcf34b36310f23a95c` on
`codex/rational-partial-fractions-20261231` retains integration product source
from `1947e0dc5538adb2fbfee28e7e272b1dc23a6edc`, with no product differences
or worktree changes. [Run 52965745302](https://github.com/airanluo-dot/Axiom/actions/runs/52965745302),
job 163989270825, actually failed on Linux x86_64 / Swift 6.2.
Fingerprint: `38613830aaccc03a8cd473ed59e4249f14c3706360282826a5cf24fddac54675`.

The actual XML has 39 methods: 32 passed, seven failed, zero skipped.
All 30 retained methods pass. Of the nine fixed new methods, the six new
functional groups and native-budget control fail; the existing 5000-bit
coefficient substitution and cancellation controls pass.
The actual CLI and MCP each pass 4/20 fixed mathematical cases, performing
55 operation requests each. The independent reference receipt has no
transport/setup issue. The first original request `1/(x^3-x)` returns
`unsupported_operation` from the real integration API.
The original 21 factor, 22 Sturm and 32 lazy-control cases pass in both helpers.

Complete raw responses, job log, actual XML, source/binary/resource hashes and
artifact identity are permanent in `Evidence/RationalPartialFractions-Before-*`
and `Evidence/RationalPartialFractions-Before.log`. CAS-010 records this actual
failed verification; all 358 requirement identities and pending final acceptance
states remain unchanged. Native dependency, SwiftMath, version and independent
110-digit test-reference checks actually succeeded before the product tests.

Next: add a late bounded fallback using the existing verified FLINT factors and
GMP exact matrix RREF, verify the reconstructed numerator coefficient by
coefficient, and preserve existing integration rules and original domains.
The 20 cases, nine methods and checker remain fixed. No Mac task is started.

