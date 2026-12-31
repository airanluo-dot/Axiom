# Exact zero-real-root factor proofs in equation solving

## Integrated result

[Solver change 66e45c9](https://github.com/airanluo-dot/Axiom/commit/66e45c99b8c2a46fb0c1a7f6e1917a03f243d1ef)
used the same fixture and seven new tests as the retained failure below.
The [Linux results](Evidence/Cloud-Sturm67.json) include 70 focused methods
and 22/22 checks through each helper after the change. They do not establish
a Darwin result. See also the [before and after archive](Evidence/Cloud-Sturm67.zip).

The exact factorization bridge verifies the coefficient product before
returning square-free integer factors. Linear and quadratic factors use
existing exact formulas. Every odd-degree polynomial has a real zero.
For a quartic factor, `RationalPolynomialFactorization.Factor.realRootCount()`
calls FLINT's Sturm count. A result of zero discharges this branch over
the entire real line. A positive count supplies no root coordinates.
The original interval and domain tests still apply to all candidates,
and unlocated branches continue to prevent a completeness claim.
The original degree limit, arithmetic budgets and cancellation checks apply.

The event stream includes the proof alongside the corresponding factor.
The bilingual `native-sturm-no-real-roots` step uses that observation from
the same solve and preserves earlier candidates and pending branches.
No individual Sturm sequence terms are inferred by the UI.

## Fixed independent references

`Docs/ValidationCases/SturmZeroRootSolve.json` contains 22 immutable inputs and
expectations. Test-only Python Fraction arithmetic verifies the exact positive
sum-of-squares certificates for the nonvanishing factors. For example:

\[
x^4+x+1=(x^2-1/2)^2+(x+1/2)^2+1/2>0.
\]

The suite includes reflection, translation, nonzero rational/negative content,
multiple factors, multiplicity, original and cancelled rational poles,
irrational poles, known linear/quadratic roots, a closed endpoint and a
restricted interval. Cubic and quartic real-root controls retain incomplete
results, as does a degree-six positive irreducible factor outside the narrow
bridge. Empty original domains and same-execution learning branches are checked.

Rational and quadratic display coordinates retain the existing 8-ULP allowance.
Only unresolved numerical cubic/quartic controls use the existing solver
reference's 1e-8 absolute allowance. No original fixture or tolerance is changed.
The original 17 native factor-solver, 39 exclusion and 27 quadratic-projection
cases run independently even when the new before assertions fail.

## Reproduction and evidence

```sh
python3 script/build_native_math.py --check
python3 script/verify_swiftmath.py
python3 script/version.py
swift build --jobs 2 --product axiom
swift build --jobs 2 --product axiom-mcp
swift test --parallel --jobs 2 --filter 'SturmZeroRootSolveTests|NativePolynomialSolveTests|LearningPolynomialSolveTests|RationalFactorSolverTests|SolverDomainPrecisionTests|SquareFreeSolverTests' --xunit-output artifacts/sturm-zero-root-solve/Tests.xml
python3 script/test_sturm_zero_root_solve_reference.py --binary-dir .build/debug
python3 script/test_native_polynomial_solve_reference.py
python3 script/test_polynomial_exclusions_reference.py
python3 script/test_quadratic_projection_reference.py
```

The dedicated receipt retains actual source/fingerprint, raw requests and
responses, binary/resource SHA256, XCTest XML and fixed-file hashes. All
independent failures remain failures. Linux evidence does not establish Darwin,
native UI, all algebraic completeness or complete feature acceptance.


## Actual before result

The original product was executed in
[run 52961776745](https://github.com/airanluo-dot/Axiom/actions/runs/52961776745),
job 163976097863, source `24ad5d493bf14480c0a7e850ffb7939fd6371743`.
The actual source identity records no product difference from db1851c0 and no
worktree changes. Fingerprint:
`ae1a457de31bd5a678a0b9fdfc456e9735521750dc3ba76572d23445c7406799`.

The run failed: actual XML records 51 XCTest methods, 47 passed, four failed,
zero skipped. The new seven account for three passes and four failures.
CLI/MCP each pass 5/22, with no transport/verifier issue. The original 17/39/27
references and all 44 selected old XCTest methods pass. In particular, the
original positive quartic returns `undetermined`, `isComplete=false`;
the actual higher-degree and positive-real-root controls retain their intended
incomplete semantics.

Permanent evidence: `Evidence/SturmZeroRootSolve-Before-Reference.json`,
`Evidence/SturmZeroRootSolve-Before-Validation.json`,
`Evidence/SturmZeroRootSolve-Before-Tests.xml`,
`Evidence/SturmZeroRootSolve-Before-Summary.json` and the complete `SturmZeroRootSolve-Before.log`.
This is a failing baseline, not a product repair or native result.
