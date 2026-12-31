# Complex matrix inverse checkpoint

This extends the existing MAT-008 requirement. Complete matrix functionality,
native macOS execution and final product acceptance remain separate.

## Source and unchanged-product baseline

The isolated branch starts at strict source
0b2982df582207385ac7de4a5a5e7892cd1fbda2.
The before checkpoint adds only fixed tests, independent reference tooling and
this record. It does not change the shared matrix engine. Actual before/after
execution results will be recorded with their exact source and binary hashes.

The existing matrix value accepts complex scalars, but
`NumericalFunctionBridge.realMatrix` rejects a nonzero imaginary part before inverse
dispatch. This is a source observation until the actual CLI/MCP baseline runs.
Ordinary real exact and numerical paths already have independent references;
general native eigenpairs and SVD already use Accelerate and are not replaced.

## Frozen mathematical reference

`ValidationCases/ComplexMatrixInverse.json` fixes 32 cases and zero-ULP component
comparisons. The checker independently constructs the Gaussian-rational
adjugate by a small Laplace determinant, and verifies both matrix products
exactly. It does not use row reduction, FLINT, Axiom output or expected values
as product input. Original binary64 components are lifted from their exact
bits; separate exact rational matrix cells retain their fractions.

The fixed cases cover scalar/diagonal/dense/permutation matrices, nonreal and
Hermitian inputs, mixed exact cells, source variables, powers, user overrides,
explicit builtin calls, lazy branches, finite extreme scales, subnormal and
signed-zero behavior, singularity, non-square shapes and output range errors.
The eleven public API XCTest methods also retain the original 1024-dimensional
input limit with a complex diagonal matrix, explicit expanded dense work
limits and cancellation. Existing complex eigensystem rejection stays explicit.

## Intended mature implementation boundary

The pinned dependency remains FLINT 3.6.0, with the existing repository lock,
license, shared linkage and reproducible build. Its public
`fmpq_mat_inv` directly inverts exact rational matrices and returns zero on
singularity. The new bridge will use the standard real representation of a
complex matrix and verify the exact inverse product before projection; no
new LU solver or numerical backend is being written.

The public complex matrix dimension limit must not be silently halved by the
internal 2n representation. Expanded allocation and arithmetic work must be
checked explicitly. Unsupported output range, resources and cancellation must
remain errors, never zero coefficients or claims of singularity.

Primary library contract checked at its pinned source:
- https://github.com/flintlib/flint/blob/v3.6.0/src/fmpq_mat.h
- https://github.com/flintlib/flint/blob/v3.6.0/doc/source/fmpq_mat.rst
- https://github.com/flintlib/flint/blob/v3.6.0/src/fmpq_mat/inv.c

## Commands

```sh
python3 script/build_native_math.py --check
python3 script/verify_swiftmath.py
python3 script/version.py
python3 script/test_complex_matrix_inverse_reference.py --check-reference
swift build --jobs 2 --product axiom
swift build --jobs 2 --product axiom-mcp
swift test --parallel --jobs 2 --filter 'ComplexMatrixInverseTests|MatrixBridgeTests|MatrixExpressionTests|MatrixRangeReplayTests|SmallEigenTests' --xunit-output artifacts/complex-matrix-inverse/Tests.xml
python3 script/test_complex_matrix_inverse_reference.py --binary-dir .build/debug
python3 script/test_matrix_operations_reference.py
python3 script/test_matrix_range_reference.py
python3 script/test_small_eigen_reference.py
python3 script/test_list_control_reference.py
```

The branch-only workflow runs Linux. No Mac test, physical acceptance or
release permission is inferred from its outcome.
