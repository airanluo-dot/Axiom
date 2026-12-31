# Verified native backend boundaries during Build56 continuation

This is a source/call-chain audit, not full feature acceptance. It retains the
original358 requirement IDs and does not change their states. The first observed
CLI was built from the coordinated continuation; its actual executable SHA256 was
`0fc82036c1fdf94d4b79438debe400479b0b84146cbb84b24cfa36c7f2fad05b`.
It reported Build56 during the first counterexamples. Later the same executable
read regenerated Build57 version resources. A version resource alone therefore
does not establish which source compiled an existing executable.

The actual `capabilities.nativeMath` returned GMP6.3.0,MPFR4.2.2 (thread-local
state enabled) and SymEngine0.16.1. The lock file retains their sources, SHA256,
selected licenses and linkage. Existing shared/installed reference and linkage
evidence remains authoritative; this audit did not rebuild any dependency.
`Evidence/MathBackendScopeAudit-Build55.json` preserves an additional actual
retained55 capability response and the original factor/density observations.

| Scope / original IDs | Actual existing path | Remaining boundary |
| --- | --- | --- |
| Exact integers/fractions, SCI-001/002 | `BigInteger.swift` owns immutable C handles; `CNativeMath/BigInteger.cpp` calls GMP `mpz_*`. `Rational` normalizes numerator/denominator with those real GMP operations. | No second limb implementation is needed. Rational policy/formatting remains Swift around that backend. |
| High precision, SCI-007 | `HighPrecision.swift` → `DecimalInterval.swift` → C interval/root calls in `Decimal.cpp` → directed MPFR functions. `NativeRationalConversion.swift` certifies final binary64 bounds. | Supported real elementary scope is bounded; this is not an arbitrary complex precision engine or a universal CAS. |
| Polynomial expansion, CAS-004 | `Polynomial.power` → `NativePolynomial.power` → `axiom_polynomial_power` → SymEngine `URatPoly::from_vec` and `pow_upoly`. | This is the actual SymEngine computational integration. General factorization, solving, differentiation and integration are not secretly delegated to SymEngine. |
| Symbolic algebra/calculus, CAS-001/003/005/008–012/014–017 | Axiom `Polynomial`, `Symbolic`, `ElementaryIntegration`, domain/scope analysis and exact original-source validation remain active. Their rational operations use GMP. | `factor(x^4+4)` and `factor(x^4+5*x^2+4)` returned their unfactored expressions despite rational quadratic factors. This is a retained CAS-003 capability gap, not a claim that their returned expressions are unequal to the input. |
| Numerical linear algebra, MAT-015/016/017 | Native `AcceleratedLinearAlgebra.swift` calls DSYEV,DGEEV,DGESVD and QR DGEQRF/DORMQR/DTRTRS. Portable Jacobi and analytic small-matrix paths remain explicit. | Before repair, general2×2 `eigen` lost the1e-20 eigenvalue of diag(1,1e-20); the existing symmetric diagonal path preserved it. Larger nonsymmetric native execution still requires actual Mac evidence. |
| Exact matrix operations, MAT-001–010/017 | `MathMatrix.swift` performs rational elimination and exact scalar operations using GMP-backed values; expression and numerical adapters share operation dispatch. | Floating general matrix multiplication/LU/RREF remain separate algorithms; no BLAS coverage is implied merely by Accelerate imports. |
| Probability, DIST-001/002/009 | `Distributions.swift` uses exact GMP/MPFR moment formulas, while PDF/CDF/quantile and special functions retain their separate numerical implementations. | Original normal(sd1e-300,x4e-299), scaled t(df1,scale1e-300,x1e-100) and exponential(rate1e300,x8e-298) PDF calls returned0 despite representable densities. These failures are assigned separately to the coordinated density repair. |
| Numerical calculus/ODE, CAS-007/011/013 | Existing quadrature, safeguarded roots and adaptive ODE modules execute in process with explicit convergence/limits; they are not SymEngine methods. | Numerical observations and residual checks do not establish global completeness. The audit did not replace these verified paths or add a new dependency. |

The two matrix failures were actual successful CLI responses, not unsupported
operation text. The original55 CLI/MCP evidence and independent eigen references
are retained with `SmallEigen.md`. The density examples were independently
checked using log-domain normal, Cauchy and exponential closed forms. Neither
finding establishes a Darwin result; that requires the source-specific CI.
