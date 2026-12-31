# Complex matrix inverse checkpoint

This extends the existing MAT-008 requirement. Complete matrix functionality,
native macOS execution and final product acceptance remain separate.

## Source and unchanged-product baseline

The isolated branch starts at strict source
0b2982df582207385ac7de4a5a5e7892cd1fbda2.
The before checkpoint adds only fixed tests, independent reference tooling and
this record. It does not change the shared matrix engine. Both actual before and
after runs below are bound to their exact source, binary and adjacent-resource
hashes; the after source is an isolated implementation checkpoint.

Before the fix the matrix value accepted complex scalars, but
`NumericalFunctionBridge.realMatrix` rejected a nonzero imaginary part before inverse
dispatch. The actual unchanged-product CLI/MCP baseline has now reproduced this limitation.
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

## Integrated implementation

The integrated engine uses the existing FLINT 3.6.0 Gaussian-integer
determinant bridge for fraction-free solves. The initial design considered a
real block representation. Direct Gaussian elimination shares the determinant
input and keeps the native matrix at its original order. Both exact products
are checked before the one-time component projection. See
[the algorithm and actual bounds](MatrixOperations.md) and
[linked symbol verification](NativeMathLibraries.md).

The previously unsupported inverse of diag(i,1) is now checked against
diag(-i,1), including both zero entries. The old real-backend rejection for
complex eigenvalues remains in the same regression, now also checking
eigenvectors. All eleven independent inverse methods, 32 inputs, sign
requirements, original error categories and zero-ULP comparisons remain.


## Coefficient and projection boundaries

The default path proves the rounding bound before returning. In the real
block representation, if every rounded component B satisfies
`|B − A⁻¹| ≤ t |B|` entrywise, submultiplicativity gives both residual bounds.
For a normal component, correctly rounded binary64 has relative error at most
2⁻⁵³ with respect to its rounded value. For tighter tolerances or subnormals,
the check uses the actual exact difference. Signed diagonal and permuted
reciprocals use independent two-dimensional scalar residuals.

If the sufficient bound is inconclusive, a second bounded FLINT solve checks
the actual residuals. A row whose cleared integers exceed the first path's
coefficient limits also uses this rational path. Neither route retries a
singular matrix or drops a nonzero component.

The pinned dependency remains FLINT 3.6.0, with the existing repository lock,
license, shared linkage and reproducible build. Its public
`fmpq_mat_inv` directly inverts exact rational matrices and returns zero on
singularity. The new bridge uses the standard real representation of a complex matrix:

`R(A) = [[Re(A), -Im(A)], [Im(A), Re(A)]]`.

It calls `fmpq_mat_inv` and verifies both full exact products and the resulting
complex-block identities before using the existing MPFR projection. It does
not implement LU or change the real-matrix algorithms.

The original input dimension limit remains 1024. Exact diagonal matrices are
a direct sum of 2x2 real blocks; each block calls the same FLINT inverse and
verification path. A general matrix uses one 2n block. The explicit work
reservation is the input component count plus six times each real block's
cubic dimension, limited to the established five-million scalar-work scale.
The generic calculation rejects the dense 96-dimensional boundary case as a
resource limit; there is no case-specific or 96-dimensional product branch.

Exact denominator LCMs and a conservative Hadamard bit bound reserve at most
256 MiB of expanded exact work. Input text is bounded by 64 MiB, individual
integers retain 100000 decimal digits plus a numerator sign, and aggregate
canonical input bit lengths are bounded by 2^24. These explicit work/memory
limits do not relabel a valid matrix as singular. Existing cancellation is
checked before and after the bounded in-process native call. The synchronous
FLINT call has no mid-call cooperative cancellation hook; these work/memory
reservations are not a claim about measured cancellation latency.

Exact rank does not use a floating threshold. The requested tolerance instead
checks both products of the actual returned binary64 inverse against identity,
using exact-bit rational infinity norms and the scale
`max(1, ||R(A)||infinity * ||R(B)||infinity)`. For diagonal inputs, each 2x2
direct-sum block must meet this bound separately, which is at least as strict
as the whole-matrix bound. A failed rounded residual is a
non-convergence error. Each nonzero projected component must remain finite and
nonzero, so genuine output overflow or underflow is an explicit range error.

C rational zeros are canonical +0. The Swift adapter retains the established
scalar reciprocal zero orientation for diagonal entries that originated as
complex values, including Re(-0+i) -> Re(-i)=-0 and an explicit +0 imaginary
source -> -0 reciprocal imaginary component. Other exact algebraic zeros have
no signed rational orientation. All new complex output remains approximate in
the existing public metadata; exact real inputs stay on their original path.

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
swift test --parallel --jobs 2 --filter 'ComplexMatrixInverseTests|ComplexMatrixInverseBoundaryTests|MatrixBridgeTests|MatrixExpressionTests|MatrixRangeReplayTests|SmallEigenTests' --xunit-output artifacts/complex-matrix-inverse/Tests.xml
python3 script/test_complex_matrix_inverse_native.py
python3 script/test_complex_matrix_inverse_reference.py --binary-dir .build/debug
python3 script/test_complex_matrix_inverse_native.py
python3 script/test_matrix_operations_reference.py
python3 script/test_matrix_range_reference.py
python3 script/test_small_eigen_reference.py
python3 script/test_list_control_reference.py
```

The branch-only workflow runs Linux. No Mac test, physical acceptance or
release permission is inferred from its outcome.

## Actual unchanged-product before result

Source `76561cc5795e5fc1c039a4b9b973d1108690a0d7`, fingerprint `440ba7f660901d408b25483033a039a42be8b5dc32e86a3952929208035a32c4`.
Run [52971962289](https://github.com/airanluo-dot/Axiom/actions/runs/52971962289),
job `164009894633`, Linux x86_64 / Swift 6.2 / Build 68. Dependency verification,
fixed independent-reference self-check and both actual helper builds succeeded.
The product source diff from strict `0b2982df582207385ac7de4a5a5e7892cd1fbda2` is empty.

All 30 selected XCTest methods executed: 20 passed, 10 failed, zero skipped.
The 19 retained methods and the new cancellation control passed. The actual
CLI and MCP each passed 7/32 fixed cases, with no protocol/verifier issues.
The first request, `inverse(matrix([[i]]))`, returned `unsupported_operation`;
its independently computed exact inverse is `-i`. Original 97 matrix-operation,
124 matrix-range, 20 small-eigen and 32 lazy-control cases passed per interface.
The before collector correctly failed on the new mathematical case set.

Complete original logs, requests/responses, XML and source-bound receipts are
retained under `Evidence/ComplexMatrixInverse-Before*`; the summary indexes
the original artifact and all byte hashes. No Mac or final acceptance is claimed.

## After candidate scope

The frozen 32-case protocol fixture/checker and eleven before XCTest methods
are byte-for-byte unchanged. Two separate after controls cover a 5001-digit
exact ratio and requested residual tolerance. The original MatrixBridgeTests
inverse input `inverse(matrix([[i,0],[0,1]]))` is retained and now requires the
actual inverse `diag(-i,1)`; its former unsupported expectation is obsolete for
this newly implemented capability. The same original complex-eigen rejection
and invalid-tolerance controls remain. This is a documented capability change,
not a removed imaginary-part assertion.

The C ABI checker compiles these actual product translation units, verifies
42 mathematical/negative controls and records the loaded `fmpq_mat_inv`,
`fmpq_mat_mul`, GMP and MPFR symbol origins against the installed locked
libraries. Its expected inverse comes from the independent fixed Laplace
reference. Both the portable and Mac lanes run this ABI checker independently
of the CLI and MCP reference suite. The original failure and separate
pre-integration boundary failures remain archived with the source-specific
reports. Results from different sources are not interchangeable.

## Actual isolated after result

Source `9306d64a8191e8dbd9fb091a83b5218b861ad94f`, fingerprint `a3ba1b0670ddc6b50a7d49645874fd4779f00f6d28dd419a2fc6250456cf9330`.
Run [52974675268](https://github.com/airanluo-dot/Axiom/actions/runs/52974675268),
job `164018878787`, Linux x86_64 / Swift 6.2 / Build 68. Dependency verification,
SwiftMath/version checks, actual C compilation, both helper builds and the
strict evidence collector succeeded. Source and worktree checks remained clean.

All 32 selected XCTest methods passed, with zero failures and zero skips:
11 unchanged complex-inverse methods, 2 new boundary methods, 7 retained matrix
bridge methods, 4 matrix-expression methods, 6 matrix-range methods and 2 small-eigen
methods. The frozen protocol cases passed **32/32 through CLI and 32/32 through MCP**,
with their original zero-ULP comparisons. Original matrix-operation 97/97,
matrix-range 124/124, small-eigen 20/20 and lazy-control 32/32 also passed per
interface. All reference/collector verification-issue arrays are empty.

The actual product C ABI passed **42/42** mathematical and failure-contract
checks. Its loaded `fmpq_mat_inv` and `fmpq_mat_mul` symbols resolve to the
installed locked FLINT 3.6.0 library; GMP and MPFR symbol paths and binary hashes
are also recorded. The before/after dictionary of ten frozen fixture, checker
and test SHA256 values is identical. The two additional boundary tests and the
explicitly upgraded original inverse capability assertion have separate hashes.

Complete original job logs, CLI/MCP requests and responses, raw XML and the
consolidated source-bound receipt are retained under
`Evidence/ComplexMatrixInverse-After*`. The native-ABI parsed copy is labelled
as a decoded object; its original artifact-byte SHA256 is separately preserved.
The after artifact is `18333379841`, SHA256
`04d906a23c98096014befd24e0b903efd8e6c1fd6f70318c97809d7ff3f7a2d8`.

This is verification of the isolated source above. A different parallel inverse
implementation or a later integration does not inherit this result. Native App,
Darwin linkage/execution, complete matrix coverage and final acceptance remain
unverified here. MAT-008 is not fully accepted by this checkpoint.
