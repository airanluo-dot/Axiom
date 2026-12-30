# Native linear algebra: implementation boundaries and scaling repair

This is an internal implementation checkpoint for Axiom 0.1.0 Beta 1. It does
not mark the complete matrix feature family or native product acceptance done.

## Existing implementation audit

| Operation | macOS implementation | Portable implementation and retained semantics |
|---|---|---|
| General real-matrix eigenpairs | Existing Apple Accelerate `DGEEV`, including complex conjugate eigenvectors | Analytic 1×1/2×2, then symmetric Jacobi where applicable; no general portable nonsymmetric solver is claimed |
| Symmetric eigenpairs | New `DSYEV` path for nondiagonal matrices without an explicit iteration budget | Scaled Jacobi; an explicit iteration budget selects it on every platform. Exactly diagonal matrices use their diagonal entries and a permutation of the unit basis |
| Full-column-rank least squares | New `DGEQRF`, `DORMQR`, `DTRTRS` path | Existing Householder implementation, now with bounded working scales. Axiom retains the numerical rank threshold and the error for rank deficiency |
| Thin SVD and pseudoinverse | Existing `DGESVD` integration | Explicitly unsupported outside the native Accelerate build |
| Matrix multiplication | Existing Swift loops; matrix–matrix multiplication uses compensated accumulation | Retained; this checkpoint does not claim a BLAS multiplication migration |
| Determinant, inverse, RREF and linear system classification | Existing scaled-pivot Swift elimination; exact typed matrices use the separate rational implementation | Retained, including inconsistent/infinite/unique classifications and original domain semantics |
| Regression uncertainty | Shared QR triangular factor, centered/scaled design, and the established inferential formulas | Retained; no normal-equation solve is introduced |

`AcceleratedLinearAlgebra.swift` contains actual calls to the named Accelerate
entry points, not function declarations standing in for implementations. Native
compilation and runtime tests are nevertheless required before those new paths
can be described as verified. Linux execution exercises the portable branch;
the macOS-only regression test checks the reported backend, numerical result
and serialization of the unavailable LAPACK iteration count.

The framework is supplied by macOS and selected by the Xcode/macOS SDK. No new
vendored BLAS/LAPACK distribution or runtime process is added. The wrappers keep
the same `__CLPK_integer` interface used by the existing native routines, with
checked 32-bit dimensions and workspace sizes. A switch to Apple's newer LP64
or ILP64 interface would require coordinated header macros and integer types;
this checkpoint does not mix the ABIs.

## Actual failures that motivated the change

The preserved Build 42 CLI evidence is
[`Evidence/LinearAlgebraScalingBefore.json`](Evidence/LinearAlgebraScalingBefore.json).
It contains the exact requests, binary hash, stdout, stderr and independent
reference values.

- `leastSquares([[1e308]], [1e308])` failed with a nonfinite intermediate despite
  its condition number of one and exact solution one. A two-row constant column
  and a large response failed for the same reason. The old reflector could form
  an overflowing `a[0]-alpha` or `2*v*dot` before producing a finite answer.
- `eigenSymmetric([[1e308,1e307],[1e307,-1e308]])` returned `±1e308` and residual
  `1e307`. The characteristic polynomial gives
  `±sqrt((1e308)^2+(1e307)^2)`, approximately `±1.004987562112089e308`.
  The unscaled diagonal subtraction overflowed before the Jacobi rotation.
- `eigenSymmetric([[0,1e-322],[1e-322,0]])` returned two zero eigenvalues. Its
  representable eigenvalues are the positive and negative off-diagonal entry.
  The old tolerance floor based on the least normal number erased the entire
  off-diagonal problem before any rotation.

Preserving valid existing behavior is also part of the regression contract.
The old CLI correctly returned `[1e100,1e-300]` for identity-matrix least squares
and retained both entries of `diag(1e308,1e-308)` in its symmetric spectrum.
Unconditional division of every quantity by one global maximum would destroy
those valid results. They therefore have explicit independent regression cases.

## Scaling, rank and output contracts

The QR matrix is normalized by its maximum absolute entry. The response is
rescaled only when its overall magnitude lies outside a safe working band;
normal responses keep their original values. Response scaling uses powers of
two. The final coefficient multiplies/divides scales through binary exponents
and significands, avoiding an overflowing intermediate ratio or product when
the final value is representable.

For a diagonal or diagonal-plus-zero-rows design, no mixed-coordinate response
projection is necessary: each coefficient is computed from its own row. This
preserves independently representable components over large ranges. The same
relative rank criterion still applies. A symmetric exactly diagonal matrix
similarly needs only sorted diagonal values and a permutation basis, with a
true iteration count of zero and zero residual.

For general coupled inputs, normalization checks that nonzero components remain
nonzero and retain sufficient relative resolution. Subnormal values are not
automatically rejected: their `ulp / abs(value)` is checked against the working
resolution budget. If a required component would disappear or lose too much
resolution, the current numerical path reports an explicit unsupported working
precision limit. It does not call the matrix singular or return an invented
zero coefficient. This remains a binary64 solver, not arbitrary-precision
linear algebra.

LAPACK QR factorization alone does not determine numerical rank. Axiom checks
every diagonal entry of the normalized R against the requested tolerance before
the triangular solve. `DTRTRS` success by itself is insufficient because that
routine detects exact singularity only. The output R stays normalized and is
paired with `upperScale`, representing `A = Q * R * upperScale`. The regression
uncertainty code restores the inverse factor's scale before computing standard
errors. Tests use an orthogonal design with analytically known covariance,
coefficients, residuals and residual degrees of freedom, including changed
predictor and response units.

The symmetric path checks symmetry in scaled coordinates, avoiding overflow in
the check itself. Native DSYEV uses the upper triangle; the portable algorithm
uses that same validated triangle. Portable rotations use a `hypot` expression
without forming an overflowing diagonal-difference/off-diagonal ratio. After
the final permitted rotation, convergence is checked before declaring that the
explicit iteration budget was exceeded.

Eigenpair residuals are measured against the original input entries in scaled
coordinates. `maximumResidual` retains the original-unit interpretation.
`maximumRelativeResidual` is the maximum of

`||A*v-lambda*v||∞ / ((||A||∞+|lambda|)*||v||∞)`

over the returned eigenpairs. This dimensionless diagnostic remains informative
when an original-unit residual rounds below the smallest binary64 number. It is
not a certified error interval. Nonfinite results or a residual exceeding the
numerical budget are errors, as is a nonzero LAPACK convergence status.

`EigenDecomposition.iterations` is optional. DSYEV does not report that count,
so native results omit it from JSON and return nil in Swift. An explicit
`maxIterations` selects bounded Jacobi, which reports the actual count. The
tool registry and [Agent API](AgentAPI.md) document the new `method`, residual
and optional-iteration metadata and the shared CLI/MCP argument.

## Verification and remaining work

The independent fixture is
[`ValidationCases/LinearAlgebraScaling.json`](ValidationCases/LinearAlgebraScaling.json).
References use analytic identities or Python Decimal at 100 digits from the
exact represented binary64 inputs, rather than a transcription of Axiom's
algorithms. They include nonzero and ULP checks for very small eigenvalues so
that an absolute tolerance cannot make an erroneous zero pass.

`LinearAlgebraStabilityTests` covers the reproduced failures, existing mixed
scale diagonal capabilities, numerical rank rejection, orthogonality, explicit
iteration budgets and regression uncertainty in original units. The integrating
thread's Build 44 targeted Linux run passed all 90 selected tests, including
the surrounding matrix, regression-inference and automation suites. The full
run then passed 638 XCTest cases and 49 Swift Testing cases, with zero failures.
All 16 independent matrix cases passed through both the actual CLI and MCP,
including Decimal100 residual checks and the explicit iteration argument. The
existing interface suite and all 40 high-precision fixtures also passed on both
protocols. The integrating thread records the source fingerprints and commit
association. The subsequent Build 44 native job `163548220710` executed all 16 cases
through each actual ARM64 CLI/MCP with no failed reference. The unchanged
receipt is `Evidence/LinearAlgebra-Build44-NativeResults.json`; it matches the
same source fingerprint. Three non-diagonal symmetric outputs explicitly name
DSYEV. Four non-diagonal least-squares outputs pass the independent checks;
these array responses have no backend field or symbol-call trace, so QR routing
also relies on the compiled macOS source path. Native CLAPACK deprecation
warnings are still present. No native speedup, physical performance or complete
matrix-feature acceptance is asserted.

This checkpoint does not replace the other numerical modules, establish exact
rank for floating-point input, provide arbitrary-precision matrix decomposition,
or change the portable nonsymmetric/SVD availability. The existing general
eigenpair and SVD residual accumulation paths remain separate from this repaired
symmetric path and must not inherit its new scaled-residual verification claim.

## Primary references checked

- [Apple Accelerate overview](https://developer.apple.com/accelerate/)
- [Apple LAPACK/BLAS function catalog](https://developer.apple.com/documentation/accelerate/lapack-functions)
- [Apple DSYEV interface](https://developer.apple.com/documentation/accelerate/dsyev_(_:_:_:_:_:_:_:_:_:))
- [LAPACK DSYEV contract and source](https://netlib.org/lapack/explore-html/d8/d1c/group__heev_ga8995c47a7578fef733189df3490258ff.html)
- [LAPACK DGEQRF contract and source](https://netlib.org/lapack/explore-html/d0/da1/group__geqrf_gade26961283814bb4e62183d9133d8bf5.html)
- [LAPACK DORMQR contract and source](https://netlib.org/lapack/explore-html/d7/d50/group__unmqr_ga768bd221f959be1b3d15bd177bb5c1b3.html)
- [LAPACK DTRTRS contract and rank limitation](https://netlib.org/lapack/explore-html/d4/dc1/group__trtrs_gab0b6a7438a7eb98fe2ab28e6c4d84b21.html)
- [LAPACK DGELS scaling and exact-rank limitation](https://netlib.org/lapack/explore-html/d8/d83/group__gels_gaa65298f8ef218a625e40d0da3c95803c.html)

LAPACK source documentation is used to verify contracts. The macOS app links
Apple's installed framework; it does not claim to ship the documentation's
separately versioned reference implementation.
