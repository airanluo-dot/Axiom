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
direct-substitution rule with coefficient `2^5000` (5001 binary digits), the native factor input budget
and operation cancellation. The original five elementary, eight function
context, two automation context, seven Sturm and eight native solver methods
are retained. The original 21 factor, 22 Sturm and 32 lazy list-control helper
cases run independently of failures in the new suite. No old tolerance,
expectation or input is edited.

## Implementation boundary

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
functional groups and native-budget control fail; the existing coefficient-2^5000 substitution and cancellation controls pass.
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



## Targeted implementation

The failed baseline was permanently saved before any product edit in commit
`5848896ea660559ac18dc2127be549bfd393d9ab`. The product changes are limited to three files:

- `Symbolic.swift` calls the finite fallback only after all established
  elementary rules. This preserves the old valid direct-substitution input with coefficient `2^5000` without subjecting it to the separate native factoring limit.
- `ElementaryIntegration.swift` shares its existing polynomial-part helper
  internally. The helper body and existing quadratic/substitution rules are
  unchanged.
- `RationalPartialFractionIntegration.swift` obtains exact rational factors
  from the already linked FLINT backend. Each numerator of degree less than
  its linear or quadratic factor is represented in a finite coefficient basis.
  The existing exact GMP matrix RREF must determine a unique coefficient vector.
  Recombination must equal the proper numerator coefficient by coefficient;
  otherwise the operation fails explicitly.

For a quadratic `q=a*x^2+b*x+c`, let `t=2*a*x+b` and
`delta=4*a*c-b^2`. The exact polynomial identity
`4*a*q-t^2=delta` is checked before repeated-quadratic reduction.
Writing `J_k=integral(1/q^k)`, the finite recurrence is

\[
J_k=\frac{t}{(k-1)\,\delta\,q^{k-1}}+
       \frac{2a(2k-3)}{(k-1)\,\delta}J_{k-1}.
\]

Its base is the already supported quadratic primitive. Both discriminant signs
are retained; a purported irreducible quadratic with zero discriminant fails a
consistency check. A linear numerator is separated into a rational multiple of
`q'` and an exact constant before applying this identity.
Linear-factor powers use their exact power/logarithm primitive.

The unchanged native factor input limits, degree bound 64, exact matrix
5,000,000-operation / 100,000-digit work budget, cancellation and symbolic
expression budgets remain explicit errors. No `try?` converts them into an
unsupported guess or zero. The existing outer original-source `onDomain`
and generated-builtin qualification remain the authority for domains and
user function contexts.

The original nine-method XCTest file, all 20 fixed cases and their checker stay
byte-identical to the actual failure. Two additional methods in a separate file
exercise repeated quadratics with real irrational poles on all three original
components and a shifted nonmonic quadratic with a linear numerator.
The after workflow selects all original 39 methods plus these two controls,
and executes the same 20/21/22/32 helper cases. It also runs the existing
coverage-gate controls. The source-bound actual after result is recorded below.

The full shared reference runner preserves all prior 68 registered scripts and
adds `test_rational_partial_fractions_reference.py`, making 69.
Its default invocation uses the actual helpers in `.build/debug`;
`--binary-dir` selects another already built bundle helper directory.
There are 20 fixed mathematical cases per interface; the receipt separately
counts the actual multi-step integrate/differentiate/evaluate requests.
Full Mac/native and complete CAS-010 acceptance remain pending.

## Actual after result

Source `e37e012f20ab30522e6207707535005c9cfc5e38` on
`codex/rational-partial-fractions-20261231` passed
[run 52967515673](https://github.com/airanluo-dot/Axiom/actions/runs/52967515673),
job 163995150970. Fingerprint:
`fb05fc0e73f4b27327d51c5abf435c6714ccf96cfa960b1f0d4b1c8b7500c312`.

The actual XML has 41 passing XCTest methods, zero failures and zero skips:
all original 39 selected methods plus two additional quadratic sign/translation
controls. Each real helper passes all 20 original mathematical cases, using
303 operation requests per interface. The raw observations contain 104 allowed
primitive values, 104 differentiated values, 39 connected-component increments
and 56 original singular-input rejections per helper. These are checks inside
20 fixed cases, not 303 separate features. The original 21 factor, 22 Sturm
and 32 lazy-control cases also pass in both interfaces. All nine frozen file
hashes match the original failure; the additional test file is recorded separately.

The actual source difference from the verified base is exactly the three
integration files. They reuse existing FLINT factors and exact GMP matrix RREF,
verify reconstructed coefficients, and keep the old integration rules ahead of
the new bounded fallback. Generated builtin qualification and the original
`onDomain`/exclusion wrappers remain in place. The old coefficient control is
exactly `2^5000` (5001 binary digits); no new factor limit is applied to that
already supported direct substitution.

All original before files remain unchanged. Complete after log, original
ReferenceResults JSON, consolidated source-bound receipt, actual XML and
artifact identity are permanent in `Evidence/RationalPartialFractions-After-*`
and `Evidence/RationalPartialFractions-After.log`.
CAS-010 now records only this `partial_pass`; all 358 identities/requirements
and pending final acceptance remain unchanged. No new source has been run
on macOS by this branch and no release policy/version is changed.

The full reference list was compared with root source
`f126b0a0944ac5890d1b0664be2aa16ff6b10b69`: all existing 68 script names remain,
and the partial-fraction checker is the only addition, for 69.
Full Linux/Mac integration must execute that combined source and preserve
`artifacts/rational-partial-fractions` in its evidence upload. Its source
fingerprint will differ; this portable result belongs only to the source above.


The collector and workflow changes from the failed before source are recorded
in the permanent after summary. The original nine-method source, fixed
20-case fixture, checker and all retained test/fixture files remain unchanged;
the two additional quadratic methods are separate. The after-only collector
requires both of their exact names and records their independent source hash.

The full job log includes UTF-8 BOMs at three GitHub log-chunk boundaries.
The complete decoded job log is retained exactly as returned by the GitHub log tool. Extraction removed only those timestamp-wrapper
markers before decoding the actual base64 evidence; the raw ReferenceResults
file and actual XML remain exactly those produced by CI. Their SHA256 values
are in the after summary and consolidated receipt.

No code or documentation from the parallel early-trial release-policy changes
is part of this isolated branch. The complete original Beta 1 acceptance
conditions remain required.


## Native parser boundary and integration replay

The [initial Mac debug replay](https://github.com/airanluo-dot/Axiom/actions/runs/52986739076)
ran 20 integration requests and differentiated 19 returned primitives per
interface. During re-evaluation the CLI returned 89 of 264 responses, then
stopped while parsing the returned derivative for the numerator 2x+3 over
(x²+1)² at x=−2. MCP stopped in the same pair of recursive parser functions.
The system stack probe was the first frame in both captured traces.
The original optimized helpers passed all 20 cases. The independent Linux
replay, matched by the exact request bytes, and both original configurations
are in the [source-specific record](Evidence/Cloud-ParsingStack71.json).

The parser now keeps pending grammar rules on an explicit stack, preserving
the original logical depth, right-associative powers, list syntax, and UTF-8
error ranges. A 512 KiB Swift worker test uses the actual primitive and
derivative text returned by the engine. The checker saves each protocol
batch before decoding, so failure of one adapter retains both transcripts.
Only the normal debug and optimized runs count for their own results.

The [focused verification](https://github.com/airanluo-dot/Axiom/actions/runs/52988233315)
uses the repaired parser. The combined Mac workflow checks the original
debug inputs and the separately packaged executables. Reproduce a run with

```sh
python3 script/test_rational_partial_fractions_reference.py --binary-dir .build/debug
python3 script/diagnose_rational_integration.py --binary-dir .build/debug --receipt artifacts/rational-partial-fractions/ReferenceResults.json --output artifacts/rational-diagnostics
```
