# Finite real matrix integration

## Use

The formula `integral(t*A,t,0,1)` accepts a typed real matrix A from the
current document. The matrix can be rectangular, defined by a function or
constructed from expressions that depend on the integration variable.
The result is an ordinary typed matrix with binary64 entries, so subsequent
arithmetic, indexing, plotting a scalar contraction and document expressions
can consume the computed values.

```sh
axiom request '{"operation":"evaluate","arguments":{"expression":"integral(t*matrix([[1,2],[3,4]]),t,0,1)"}}'
axiom request '{"operation":"integrate","arguments":{"expression":"matrix([[t,t^2],[exp(t),1/(1+t)]])","variable":"t","lower":0,"upper":1,"tolerance":1e-9,"maximumEvaluations":20000}}'
```

The first result has rows [0.5,1] and [1.5,2]. The second integrates each
entry separately on a common grid. Its analytic references are 1/2, 1/3,
exp(1)−1 and ln(2). These machine requests use the same shared code as the
formula evaluator.

## Result contracts

- `MathEngine.integrateFinite` returns a scalar `NumericalResult` or a
  `MatrixIntegralResult`. The existing Swift `integrateNumerically` API
  continues to require a scalar. The `integrate` operation retains the
  established scalar JSON fields. The unbounded symbolic route and
  `integrate.improper` keep their separate scalar contracts.
- The matrix JSON has `kind=matrix`, `arithmetic=binary64`, the original
  expression and variable, bounds, absolute tolerance, rows and columns.
  On convergence, `value` uses the same typed matrix encoding as `evaluate`.
  `estimatedError` contains one absolute estimate per cell in its original
  units. `maximumEstimatedError` is the largest entry. `isProven` stays false.
- `evaluations` counts whole-matrix samples at this integration level.
  `entryEvaluations` counts the corresponding matrix entries. The requested
  `maximumEvaluations` defaults to 500,000 and may be set from 1 to 500,000.
  A second budget of 5,000,000 entries limits aggregate matrix work.
  Nested integrals have their own integration-level counts. Component
  evaluation retains the existing shared expression step limit.
- The matrix statuses are `converged`, `evaluationBudgetExhausted` and
  `nonConvergence`. The latter two omit the value and both error fields.
  An arithmetic expression consuming a stopped result raises
  `non_convergence`. Singularities encountered during sampling, non-real
  values and shape changes propagate their errors without publishing a
  partial matrix. Cancellation remains cancellation.

## Scope and numerical behavior

The shared scalar adaptive Simpson driver now applies the same operations to
an aligned vector of matrix entries. A split required by one cell refines
every cell. The first endpoint is evaluated only as part of the actual
quadrature, and that sample is reused. Every subsequent sample must match
the full row and column shape. A scalar and a one-by-one matrix remain
distinct. Each call determines its own shape. Component planning does not
sample an integration slot to infer dimensions.

At equal finite bounds there are no integrand samples. A structurally known
matrix receives a zero matrix of the same shape. The existing scalar result
is zero. An opaque callback or unresolved differing matrix dimensions
produce an explicit `unsupported_operation` when the shape cannot be
established without evaluation. A literal matrix with an undefined scalar
cell can therefore preserve its rectangular shape on an empty interval.

The finite and improper numerical entry points now preserve an explicit
global value captured by a user function even when the integration variable
has the same name. With t=10 and f(s)=t+s, integrating f(t) from 0 to 1 gives
10.5. Without a supplied global, the standalone calculus operations retain
their free-coordinate convention. The expression binder in `integral(...)`
remains local. The [original six lexical checks](Evidence/MatrixQuadrature-Build62-Lexical.json.gz)
record both cases. The improper integration algorithms, breakpoints,
one-sided convergence rules and result schema are unchanged.

The adaptive panels use Simpson's rule and the fourth-order refinement
estimate. [NIST DLMF §3.5(ii)](https://dlmf.nist.gov/3.5#ii) describes the
underlying quadrature. The independent initial grids still have 16, 17, 31
and 47 panels. At least two grids must agree. For each entry the reported
estimate includes both grids' accumulated errors, their discrepancy, output
spacing and an observed-scale floating-point allowance. The latter uses
the largest observed magnitude multiplied by the interval width,
17/15 for the correction's absolute weights, and γₙ = nu/(1−nu), where u is
half the binary64 spacing at 1. The operation count n includes the maximum
recursive reduction depth, panel accumulation and ten leaf operations.
A shared maximum norm prevents an inaccurate cell from being hidden by
larger or more accurate entries. See the [vector integration reference](https://docs.scipy.org/doc/scipy/reference/generated/scipy.integrate.quad_vec.html)
for the general error-norm distinction. The application uses its existing
Swift implementation offline.

Extreme interval widths and the first nonzero magnitude of each cell supply
binary exponents for exact power-of-two changes of units. Acceptance checks
use errors in original units. If adjacent mapped panel points cannot be
distinguished in binary64, the calculation stops. Both original endpoints
are used directly to avoid losing a pole when a+(b−a) differs from b.

These estimates describe the sampled calculation. Narrow features, shape
changes between samples and unobserved singularities can invalidate numerical
agreement. The estimates do not bound every possible integrand or the error
inside arbitrary user functions. Infinite bounds, improper matrix integrals,
complex-valued matrix quadrature and general symbolic matrix antiderivatives
remain outside this finite real contract.

## Evidence

The [21-request probe](Evidence/MatrixQuadrature-Build62-Probe.json.gz) ran
on the clean Build 62 checkout `f1264497d93a2d7c8da75d09c40c575db068a9d3`.
The frozen helpers' associated fingerprint was
`44e690c8e06d3845e3af6e1b5693521fd8f89d7de06fa197931f7c2572c81799`.
Both helpers attempted to convert the first matrix to a real scalar.
The zero-length matrix expression instead produced a scalar zero.
The [67-case negative baseline](Evidence/MatrixQuadrature-Build62-Before.json.gz)
passed 16/67 cases per protocol. A second run on the same frozen helpers
checked corrected requirement associations and additionally required the
original source in matrix reports. All 134 individual old outcomes matched.
The first receipt and checker are archived as well.

[Isolated Linux Swift 6.2 evidence](Evidence/MatrixQuadrature-Isolated.zip)
records 57 selected XCTest methods, 66 direct numerical and error references,
and a separate direct API rejection of invalid budget. The transport rejects
the invalid argument before calling Swift integration. A further 36
deterministic rational polynomial matrices had 216/216 cells within their
individual estimates. The largest measured absolute error was about
1.3643e-13. Earlier failures from subnormal widths, cancellation at a finite
endpoint, stopping-reason classification and excessive serial roundoff
accounting remain in the archive.

The standalone checks used the actual AxiomMath and C/C++ sources with the
locked installed native libraries. The three Automation tests, full machine
protocols, macOS host and physical UI require separate integration evidence.
After the normal dependency checks use the following commands.

```sh
swift test --filter 'MatrixQuadratureTests|MatrixQuadratureOperationTests|ImproperQuadrature|ComponentEvaluationTests|MathEngineTests'
swift build --product axiom
swift build --product axiom-mcp
python3 script/test_matrix_quadrature_reference.py
```

The [fixed inputs](ValidationCases/MatrixQuadrature.json) use closed forms,
rational arithmetic and independent 80-digit decimal reference values.
Results are written under `artifacts/matrix-quadrature/`. On macOS use the
identified native test host and exercise the actual installed helpers.
