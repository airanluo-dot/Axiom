# Matrix operations and vector spaces

## Interfaces

Use a typed matrix such as `matrix([[1/3,2],[3,4]])`. Arithmetic on ordinary
nested lists still follows list semantics. The explicit `matrix` operation also
accepts nested scalar rows and compatible matrix blocks. The scope of a
formula remains intact when supplying `otherExpression`, `scalarExpression`
or `rhsExpression`. Structured commands call the requested matrix algorithm
directly. A formula such as `trace(A)` still honors a user-defined `trace`.

For example, these requests exercise the same algorithms used by the Mac
matrix tool, local CLI and MCP.

```sh
axiom matrix '{"op":"columnspace","expression":"[[0,1,2,-1],[0,2,4,-2],[1,0,3,5]]"}'
axiom matrix '{"op":"rowspace","expression":"matrix([[1,2,3],[2,4,6]])"}'
axiom matrix '{"op":"leftnullspace","values":[[1,2,3],[2,4,6]]}'
axiom request '{"operation":"evaluate","arguments":{"expression":"matrix([[1,2,3],[4,5,6]])[2,1;3,1]"}}'
```

| Formula or matrix op | Typed result for an m by n matrix of rank r |
|---|---|
| `rows` | The m individual rows as 1 by n matrices |
| `columns` | The n individual columns as m by 1 matrices |
| `rowspace` | The r nonzero reduced rows as 1 by n matrices |
| `columnspace` | The r original pivot columns as m by 1 matrices |
| `nullspace` | n−r basis columns satisfying A v = 0 |
| `leftnullspace` | m−r basis columns satisfying transpose(A) v = 0 |

Each formula returns a list. A trivial space has an empty basis. The legacy
binary64 `values` interface returns basis vectors as arrays of coordinates.
For that interface `rows` and `columns` return arrays of individual matrix
objects. Source indices are one-based. Output pivot and free-column offsets
are zero-based. Repeated row and column selectors retain their order and form
the Cartesian submatrix. Both dimensions are bounded before materialization.

## Arithmetic

Exact row operations retain GMP-backed rationals. A negative power now uses
the same supplied tolerance as an explicit inverse. The ordinary numerical
default remains 1e-12. A pivot skipped at that relative tolerance clears the
active portion of its column. Existing pivot rows keep their free entries.

For extreme units, the numerical workspace applies integer powers of two
to rows and columns before elimination. For B[i,j] = A[i,j] 2^(-r[i]-c[j]),
divide each original row weight by 2^r[i] and each row-relative column weight
by 2^c[j]. This leaves the scaled pivot test invariant. When the pivot in
row i is at p, restore a reduced entry in column j by multiplying it by
2^(c[j]-c[p]). Appended columns follow the same rule. An inconsistent row
is compared against its own right-hand-side scale in working units.
Determinants restore the sum of all coefficient row and column exponents.
Rank and original-column selection can remain available when an RREF
coordinate itself would exceed binary64 range.

Ordinary real matrix products and traces use compensated summation with
the fused multiply-add product residual. Severe cancellation or an unsafe
intermediate causes a replay of the actual input bits using GMP rationals
and the existing MPFR projection. Mixed typed real/rational contractions
retain the rational entries until this final projection. A real result
that cannot be projected to finite nonzero binary64 receives a diagnostic.
This boundary retains the existing complex arithmetic and Accelerate
decomposition paths. It adds no product dependency.

## Evidence and outstanding checks

The frozen Linux helpers supplied for this check reported Build 61.
Their accompanying checkout was `e2b3112fe6181ff2296c256c200a914ddcd1ee17`,
fingerprint `4d31694119203cd88b317bdf07d5ffa5441779433339f458e9d6874ad6b3fedf`.
The [initial 45-request probe](Evidence/MatrixOperations-Build61-Probe.json.gz)
retains original requests and replies. The [fixed negative baseline](Evidence/MatrixOperations-Build61-Before.json.gz)
passed 61/97 cases on each of CLI and MCP with zero harness issues.
Among the failures were a trace of 99 instead of 7 under a same-named function,
a dot product of 0 instead of 3 after cancellation, missing basis operations
and an exact noninteger index that rounded to 1. The index, dimension and
exponent checks depend on the shared exact integer conversion.

[The fixed cases](ValidationCases/MatrixOperations.json) map to MAT-001 through
MAT-014 and MAT-017. Independent checks use closed forms, Python Fraction
arithmetic over the represented bits, minor determinants for rank,
subspace membership and exact original-equation residuals. Each case keeps
its original expected result and numeric budget.

[Isolated Swift 6.2 checks](Evidence/MatrixOperations-Build61-Isolated.zip)
ran 26 Linux XCTest methods directly against the local math and numerics
sources and 741 independent power-of-two scaling cases. The archive preserves
the initial failed wide solve and the later successful run. It identifies
the source files and early standalone runner errors. Check the integrated
source separately. After the repository dependency checks, run the following.

```sh
swift test --filter 'MatrixBasisTests|MatrixEliminationTests|MatrixOperationBindingTests|ExactMatrixTests|MatrixBridgeTests|MatrixScalingTests|LinearAlgebraStabilityTests'
swift build --product axiom
swift build --product axiom-mcp
python3 script/test_matrix_operations_reference.py
python3 script/test_linear_algebra_reference.py --skip-build
```

Repeat with the identified test host and actual executables on macOS.
The numerical references do not cover the native editor. The initial probe
also records gaps in bare `matrix` and `#24` input, semicolon-separated
matrix comprehensions and matrix-valued integration from the
[public matrix requirements](https://help.desmos.com/hc/en-us/articles/49219289186317-Matrices).
The complex determinant, inverse and row reduction extensions are described below. General
complex decompositions and conditioning estimates remain separate work.

For dimension literals, row and column comprehensions, and editable grid shortcuts, see [matrix input](MatrixInput.md).

## Determinants of complex matrices

`det(matrix([[1,i],[i,1]]))` returns 2. A matrix with a nonreal entry uses
an exact calculation on the supplied components. Rational real entries stay
rational. Each finite binary64 component denotes its stored value. The two
components of the final result are rounded once and the result is marked
approximate. An unrepresentable nonzero component reports a range error.
All-rational input still takes the existing exact rational route.

For dense matrices the engine clears denominators separately in each row,
computes a Gaussian-integer determinant with FLINT 3.6.0
[`gr_mat_det_fflu`](https://flintlib.org/doc/gr_mat.html#c.gr_mat_det_fflu),
and restores the product of the row scales before rounding. The dense path
accepts orders through 128, at most 4 MiB of encoded integer pairs, and at
most 8,192 bits per cleared component. It limits the sum of row bit heights
to 131,072 and the product of that sum with the square of the order to
134,217,728. Larger triangular matrices use the exact diagonal product with
the existing matrix work limit. Resource failures are reported separately
from singularity. Use the typed matrix operation for a structured complex
input or an expression such as `det(matrix([[1/3,i],[i,2/3]]))`.

## Inverting complex matrices

Use `inverse(matrix([[1/3,i],[i,1/7]]))` or the corresponding structured
`matrix` request with `op` set to `inverse`. Negative integer powers call
the same inversion operation. Ordinary list operations and a user function
named `inverse` retain their respective meanings.

A nonreal entry normally selects the Gaussian-integer backend. If A is the input,
the engine builds M = D A with the individual denominators cleared. FLINT
solves M X = d I by fraction-free elimination. The bridge verifies M X and
X M separately against d I, with nonzero d. Returning X D / d recovers the
original inverse. Each component is then rounded to binary64. A singular
matrix, a dimension mismatch, a component out of range and a work limit
give distinct diagnostics. The binary64 output carries no claim that a
rounded matrix product must be exactly the identity.

Matrices with a single nonzero in each row and column use transposed
reciprocals through order 1024, including diagonal and permutation matrices.
Dense inverses are bounded by 8 n³ ≤ 5,000,000 for the two Gaussian products,
the above integer input bounds and a 16 MiB native return limit.
An exact rational FLINT block solve covers long ratios and verifies tight
residuals when the entrywise bound is inconclusive. It has separate
[work and memory limits](ComplexMatrixInverse.md). Tolerance controls
rounding residuals. It never determines the rank of the complex input. Exact real
matrix inversion and approximate real tolerances retain their existing paths.
Complex eigendecomposition is still unsupported.

## Reduced row echelon form of a complex matrix

Use `rref(matrix([[1,i,2],[0,0,0]]))` to keep the imaginary component in
the leading row. Rectangular and rank-deficient matrices are supported.
The computation clears exact row denominators, including the original
binary64 component values of inexact inputs, and obtains a common-denominator
reduction using FLINT. Increasing pivots, unit pivot columns, zero trailing
rows, independent pivot columns and reconstruction are checked before output.

The original input determines the pivots. Tolerance governs reconstruction
after projection and cannot discard a small nonzero pivot. Approximate
outputs retain their provenance. The work bound is
`8 × rows × columns × min(rows, columns) ≤ 5,000,000`, with separate encoding
and coefficient limits. See [the direct checks](ComplexMatrixRREF.md).
