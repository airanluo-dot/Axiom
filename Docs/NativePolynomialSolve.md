# Complete rational factors in the existing real-equation solver

This work is a separate continuation after the verified FLINT factor operation.
It does not change the frozen Build 58 factor checkpoint, its dependencies,
version, coverage or release state. The implementation remains ordinary
univariate rational-polynomial algebra using the existing native backend.

## First reproduced failures

The actual root-worktree Build 58 executables were queried through both CLI and
MCP before any solver change. `Evidence/NativePolynomialSolve-Build58-Before.json`
retains the exact requests, process output, version, executable/resource hashes,
source fingerprint, checkout HEAD and uncommitted-file inventory. Those inputs
were unchanged during the observations.

| Input on `[-2,2]` | Actual CLI and MCP | Exact reference |
| --- | --- | --- |
| `1000001*x^3+2*x^2+1000001*x+2=0` | `undetermined`, no roots, no exact roots, incomplete | `(1000001*x+2)*(x^2+1)=0` has the single real root `-2/1000001` |
| `x^4-5*x^2+6=0` | Four numerical coordinates, no exact roots, incomplete | `(x^2-2)*(x^2-3)=0` has exactly `-sqrt(3), -sqrt(2), sqrt(2), sqrt(3)` |

The first is an actual omitted real solution in the reported subset. The second
has plausible checked numerical values but does not use the available complete
rational factorization to establish the algebraic solution set. Neither old
response incorrectly claims completeness; this continuation must preserve that
honesty whenever a remaining high-degree branch is not solved.

The baseline implementation is in `Sources/AxiomMath/NumericalCalculus.swift`:
`solveRecordingPolynomialSteps` retains original-domain exclusions, removes
verified rational roots and repeated factors, and then applies exact linear or
quadratic handling to only one remaining polynomial. Its
`PolynomialSolveEvent` trace is formatted by `LearningAlgebra.explainSolve`.
The test files are named `RationalFactorSolverTests` and
`LearningPolynomialSolveTests`; there are no standalone source files with those
names in this checkout.

## Implemented increment

The existing original-domain, rational-root and repeated-factor paths are
retained in their existing order. A remaining polynomial of degree greater than
two now calls the already integrated `NativePolynomial.factor`. The native
bridge verifies the complete product, including its content and multiplicities,
before any factors enter the solver. No new dependency or factor-finding
algorithm is added by this increment.

Each returned distinct factor reuses the previous low-degree or numerical root
path. Rational roots retain exact interval membership and exact substitution in
the original equation. Irrational quadratic roots retain the exact algebraic
endpoint comparisons, the existing MPFR coordinate projection, and the original
equation's residual validation. Multiplicity adds no distinct root; different
exact roots are not merged just because they share a binary64 display value.
The result is complete only when every remaining factor has degree at most two
and no candidate failed verification. An unresolved higher-degree factor keeps
the whole result incomplete, even if that branch produced no numerical sample.

`LearningAlgebra.explainSolve` records the actual verified factor identity and
the zero-product rule. It explicitly does not expose or invent FLINT's internal
factor-finding steps. Pending and completed factor branches stay present while
each linear or quadratic branch is explained; the final result is the same
shared solver execution, including its original-domain and interval filtering.

The increment concerns the original `CAS-001` (equations), `CAS-006`
(exact-solutions), and `CAS-007` (numeric-solutions) requirements. It does not
establish acceptance of their full scope or change any coverage entry.

## Verification prepared and actual observations

`Tests/AxiomMathTests/NativePolynomialSolveTests.swift` adds eight XCTest methods
covering the two original gaps, nonmonic shifted quadratic factors with rational
content, negative discriminants, repeated factors, old rational branches,
Unicode variables, exact interval endpoints, same-display distinct roots,
original denominator and zero-power exclusions, near-pole failures, unresolved
cubic branches, teaching identities and resource errors. The existing bounded
search test now explicitly confirms that `rationalRoot` still returns no result
for its large-coefficient input, and then requires the newly available exact
native factor result. Its original input and numerical accuracy assertion are
retained. Existing unresolved-cubic and square-free tests are unchanged.

`Docs/ValidationCases/NativePolynomialSolve.json` and
`script/test_native_polynomial_solve_reference.py` provide 17 fixed cases through
the actual CLI and MCP. Expected rational and quadratic-surd identities are
checked exactly with Python `Fraction`; display values are checked against a
140-digit `Decimal` reference with an 8-ULP bound. Only the unresolved cubic's
numerical candidate has a separate `1e-8` coordinate tolerance; it must remain
incomplete and absent from `exactRoots`. The cubic reference is computed
independently at high precision and its residual is checked. Python is used only
by the test harness, not the product runtime.

The old Build 58 executables were run against this fixed suite before the solver
increment was compiled: **CLI 1/17 and MCP 1/17** meet the new requirements, with
`verificationIssues=[]`. The one passing case is the empty numerical subset
which must remain `undetermined` and incomplete. These are negative-baseline
results, not post-change results. The raw receipt is preserved as
`Evidence/NativePolynomialSolve-Build58-FixedReferenceBefore.json.gz`; it contains
the full process transcripts, both replies for every case, failed assertions,
version, source fingerprints and executable/resource hashes. The verifier was
at baseline commit `19acfae8c0b5201caf7f623a142ff6db08f4f525` with the recorded
uncommitted solver/checker changes; the actual binaries came from the separately
recorded root checkout. The original two-case evidence remains unchanged.

Actual binary hashes for that negative baseline:

| Executable | SHA256 |
| --- | --- |
| `axiom` | `9db51992d67da3ed0a62f9d057fa1dbb3c4591f823d31aa2690c03647d73d7ac` |
| `axiom-mcp` | `cb5420e464d4f89b742b821fd4e220cebe6154300f11997ca0a176083527a92b` |

Python syntax compilation, three exact-identity checker checks, the independent
cubic reference residual, and `git diff --check` passed in the shared Linux
environment. An independent read-only source review found no clear blocking
logic or Swift type issue; this is not a compilation result.

## Pending integration checks

No Swift build, post-change product binary, post-change CLI/MCP result, or Darwin
execution was performed in this isolated solver branch. The main thread owns
the frozen Build 58 verification and can integrate this increment separately.
After rebuilding the actual product with its already locked native libraries,
run at least:

```sh
swift test --filter 'NativePolynomialSolveTests|RationalFactorSolverTests|SquareFreeSolverTests|LearningPolynomialSolveTests'
python3 script/test_native_polynomial_solve_reference.py
```

On the authorized macOS environment, use the repository's native test host for
the same Swift test selection, then run the reference script on the actual Mac
CLI/MCP executables. Keep all failing cases and do not reuse the Linux baseline
as Mac evidence. A high-degree irreducible factor still has only the existing
numerical candidate path; this increment does not add certified general real
root isolation or complete higher-degree algebraic solutions.

## Coordinated Build 59 validation

The root integration passed **35 targeted XCTest methods** and the actual
Build 59 CLI/MCP each passed **17/17** fixed cases, with no verifier issues.
The complete same-source run then passed **945 XCTest + 58 Swift Testing** and
**21 independent executable reference suites**. The fixed expected cases and
original negative-baseline replies were not weakened or replaced.

The source fingerprint was `0d602130d2553051e9965bd1de61a62c7683efa836a9271d7ed5c47a183c7d96` before and after the complete run.
`Evidence/Build59-ReferenceResults.json` indexes its full commands, raw output,
binary/resource hashes and `Build59-Validation.zip`. Native dependency integrity,
the existing independent C arithmetic/factor checks, repository metadata and
all 16 coverage-gate checks also passed. This reused the already verified locked
library installation; it does not claim a new upstream library build.

Build 59 is isolated from the still-running Build 58 main CI. Its Darwin and
physical results remain pending. The previous isolated-branch observations above
remain historical evidence; they are not substituted for these new runs.
