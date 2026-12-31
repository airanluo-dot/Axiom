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
and this record. Product Sources remain byte-identical to 9306. Actual before
execution is pending. Both original implementation receipts remain preserved;
neither is substituted for future combined-source verification.

## Focused commands

python3 script/test_complex_matrix_inverse_unified_reference.py --check-reference
swift test --parallel --jobs 2 --filter 'ComplexMatrixInverseTests|ComplexMatrixInverseBoundaryTests|MatrixBridgeTests|MatrixExpressionTests|MatrixRangeReplayTests|SmallEigenTests|GaussianInverseScalingTests|UnifiedComplexMatrixInverseTests|GaussianDeterminantTests' --xunit-output artifacts/complex-matrix-unified/Tests.xml
python3 script/test_complex_matrix_inverse_reference.py --binary-dir .build/debug
python3 script/test_complex_matrix_inverse_unified_reference.py --binary-dir .build/debug
python3 script/test_complex_matrix_inverse_native.py

This branch runs focused Linux verification only. No Mac run or complete
matrix acceptance is implied.
