# Complex inverse unification checkpoint

This isolated branch starts from tested source 9306d64a8191e8dbd9fb091a83b5218b861ad94f
and its permanent evidence 8bef48fff990885b43b0021dbfd897167a0cf354. It does not
alter the strict release policy, version or complete 358-item scope.

The parallel 3de04eb9b17ba9759d8042be435d6e48b6cb3c4c implementation adds a bare
MathEngine route, row-denominator restoration, exact large-cell differences and
monomial signed-zero handling. Its three GaussianInverseScalingTests methods
are retained verbatim here. Its local evidence is not a result for this branch.

Four additional fixed API methods require bare and installed engines to share
rounded residual checks, the 85-dimensional Gaussian dense work range, a
1024-dimensional permuted scalar matrix and a 5001-digit rational ratio.
For A=I+iJ of order n, J²=nJ proves A^-1=I-i/(1+ni)J, independently of either
matrix elimination implementation. Final expected components use one
integer-ratio division, with zero tolerance in component equality tests.
The scalar 3i control has exact binary64 product residual 2^-54, so a requested
relative tolerance of 1e-20 must report non_convergence rather than singularity.

Seven separate fixed CLI/MCP cases retain the same rational Laplace reference
construction and zero-ULP comparisons as the original 32-case suite. They cover
permuted negative zero, different row denominators, a 10^45 difference, the wide
ratio, two strict residual failures and an exactly representable strict-tolerance
control. Large dimensions are exercised by the public Swift API methods; they
are not falsely counted as extra CLI/MCP cases.

The before checkpoint changes only tests, fixtures, branch-only verification
and this record. Product Sources remain byte-identical to 9306. The actual before
result is recorded below. Both original implementation receipts remain preserved;
neither is substituted for future combined-source verification.

## Focused commands

python3 script/test_complex_matrix_inverse_unified_reference.py --check-reference
swift test --parallel --jobs 2 --filter 'ComplexMatrixInverseTests|ComplexMatrixInverseBoundaryTests|MatrixBridgeTests|MatrixExpressionTests|MatrixRangeReplayTests|SmallEigenTests|GaussianInverseScalingTests|UnifiedComplexMatrixInverseTests|GaussianDeterminantTests' --xunit-output artifacts/complex-matrix-unified/Tests.xml
python3 script/test_complex_matrix_inverse_reference.py --binary-dir .build/debug
python3 script/test_complex_matrix_inverse_unified_reference.py --binary-dir .build/debug
python3 script/test_complex_matrix_inverse_native.py

This branch runs focused Linux verification only. No Mac run or complete
matrix acceptance is implied.

## Actual unchanged-product before

Source `dced80795f3bbf2ba897a2986172ccd7cf856bb4`, fingerprint `3a503a92eac78ffa87085e53f9594efd72ef7bfd14de1f22c0237946789514a0`.
Actual Linux x86_64 run [52977118992](https://github.com/airanluo-dot/Axiom/actions/runs/52977118992),
job `164027007874`, Swift 6.2 / Build 68. The product diff from 9306 is empty;
all setup, dependency, helper-build and source-identity checks succeeded.

All 39 selected methods executed: **32 passed, 7 failed, zero skipped**. Each
failed method stopped at the bare MathEngine unsupported entry. Any later
installed-engine statements in those throwing methods did not run and are not
reported as failed numerical observations. In particular, the baseline did not
reach a separate installed-engine 85-dimensional inverse assertion.

The new seven protocol cases passed **6/7 through each helper**, with no
transport/verifier issues. The sole failed case used the actual variable
`v=-0.0` in `matrix([[0,3],[complex(v,2),0]])`; the reciprocal's real zero at
(0,1) was +0 instead of the required source-oriented -0. All other new cases,
original inverse 32/32, matrix 97/97, range 124/124, small-eigen 20/20 and lazy
32/32 passed per interface. Actual rational C ABI checks passed **42/42**.

Complete original logs, both raw protocol receipts, the raw collector and XML
are preserved under `Evidence/ComplexMatrixUnified-Before*`. Artifact
`18334523840` has SHA256
`18ad85aa99052b8eed8e5c950ddd9052345e4e6ffc9162d0f7402dd9e6639c8a`.
No Mac result or complete capability acceptance is inferred.
