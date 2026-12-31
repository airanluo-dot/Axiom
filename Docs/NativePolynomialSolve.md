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

The relevant implementation is in `Sources/AxiomMath/NumericalCalculus.swift`:
`solveRecordingPolynomialSteps` retains original-domain exclusions, removes
verified rational roots and repeated factors, and then applies exact linear or
quadratic handling to only one remaining polynomial. Its
`PolynomialSolveEvent` trace is formatted by `LearningAlgebra.explainSolve`.
The test files are named `RationalFactorSolverTests` and
`LearningPolynomialSolveTests`; there are no standalone source files with those
names in this checkout.

## Implementation boundary

Retain the existing original-domain, rational-root and repeated-factor paths.
Only a remaining polynomial of degree greater than two needs a new call to the
already integrated `NativePolynomial.factor`. Process each returned polynomial
with the existing exact linear/quadratic interval comparisons and original
equation validation. A higher-degree branch must continue to use the existing
numerical candidate path with `isComplete=false`. Distinct exact roots must not
be merged merely because their binary64 display coordinates coincide.

Learning output may report the factor identity verified by exact multiplication
and the ordinary zero-product rule. It must not invent FLINT's internal
factor-finding steps. Every other factor branch and previously found root must
remain visible while each low-degree branch is explained. The final solution
and completeness must come from the same shared solver execution.

The solver increment will be committed independently. No Swift build, new
product binary or post-change CLI/MCP result is asserted by this baseline.
