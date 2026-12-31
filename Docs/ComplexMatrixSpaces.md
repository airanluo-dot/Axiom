# Nonreal matrix rank and vector spaces

This isolated MAT-017 task starts at
8f95e2a11662d4fe896e1cf02ca85c9e9dd54c8e, after the source-bound RREF
before/after result in [ComplexMatrixRREF.md](ComplexMatrixRREF.md).
The original complete 358-item acceptance and strict release gates remain
unchanged. This task does not claim complete matrix or native UI acceptance.

## Original public boundary

The public MatrixOperation and named builtins already expose rank,
nullspace, leftnullspace, rowspace and columnspace. At this product base,
nonreal inputs for those operations still fall through to the real-only
numerical backend. Source inspection alone is not recorded as an executed
failure. The new before workflow will run actual bare/installed engine
methods and 48 fixed CLI/MCP requests before product code changes.

The independent small matrix [[i,1,0],[-1,i,0]] has exact rank one.
Its row-space basis is the row (1,-i,0), its original-column basis is
the column (i,-1), its right-kernel basis is (i,1,0) and (0,0,1),
and its left-kernel basis is (-i,1). These are ordinary exact linear
identities. As in the existing real and exact APIs, leftnullspace means
kernel(transpose(A)), not kernel(conjugateTranspose(A)).

## Planned shared implementation boundary

Reuse the already-linked FLINT 3.6.0 gr_mat_rref_den_fflu result and its
verified canonical pivots, independent original columns and exact
A[:,P]*R=A identity. No new factorization, custom Gaussian elimination,
C translation unit or dependency is needed.

Rank is the exact rank of the original rational and stored binary64 input
components. Tolerance cannot erase a tiny nonzero complex pivot. Rank and
original-column selection do not need to project unrelated free RREF
coordinates, so they can remain available when those coordinates exceed
binary64 range.

rowspace returns nonzero reduced rows. columnspace returns the original
typed pivot columns, preserving exact rational cells and stored zero
orientations. nullspace chooses one basis vector per free column with
that free coordinate one and the other free coordinates zero. leftnullspace
uses the same construction on the un-conjugated transpose. Trivial spaces
return an empty list. Basis vector row/column shapes follow the existing
typed API.

Computed complex basis components are projected once using the existing
checked MPFR path, rejecting nonzero overflow or underflow. Row-space
projection retains the RREF reconstruction contract. Each projected
kernel vector v must satisfy

||A v||_infinity <= tolerance * max(1, ||A||_infinity * ||v||_infinity),

using exact rational evaluation of the original and returned binary64 bits
in the real block infinity norm. Left-kernel checks use transpose(A).
An entrywise sufficient certificate may avoid redundant residual work;
if it is inconclusive, the actual residual must decide. Input rank is
unaffected by this final-output tolerance.

The existing public 1024 dimension limit, finite Gaussian reduction work,
coefficient, memory and output budgets remain explicit. Synchronous FLINT
elimination has no mid-call cooperative cancellation hook. Cancellation
checks around bounded calls and basis construction remain required.

The structured matrix envelope retains its existing input-provenance
convention: an operation on nonreal inputs reports exact=false and
arithmetic=binary64-real-or-complex, even when its typed rank result is an
exact integer. A direct formula's rank value remains that exact integer.
No public metadata is silently redefined by this task.

## Fixed before/after validation

The new 48-case fixture uses independent Python Fraction row reduction only
as a development reference. It checks exact rank-nullity, original-column
identities, canonical free coordinates, un-conjugated left kernels,
zero-ULP projected components and original typed column cells. It includes
a 5001-digit exact ratio, minimum subnormal pivots, unrequested projection
failures, strict tolerance, signed zero, user overrides and lazy branches.

The 16 new XCTest methods exercise bare MathEngine, the installed engine,
original basis representations, retained real semantics, requested range
errors, cancellation and both thin 1024-dimensional shapes. The workflow
also retains the existing 62 methods, 31 RREF, 32+7 inverse, 27 determinant,
97/124 matrix, 20 eigen and 32 lazy cases, plus the 26 RREF, 42 inverse and
20+10 Gaussian ABI controls.

Commands:

python3 script/test_complex_matrix_spaces_reference.py --check-reference
swift test --parallel --jobs 2 --filter ComplexMatrixSpaceTests
python3 script/test_complex_matrix_spaces_reference.py --binary-dir .build/debug

The branch-only workflow is Linux x86_64 with the already-verified pinned
official Swift 6.2.4 image. No new Mac job is started. This checkpoint only
freezes the tests; no new before/after execution is claimed yet.

## Explicit capability transition after implementation

The original RREF run's 31 cases and 15 methods remain immutable in its
permanent source-bound evidence. Its retained rank refusal was a real
missing capability, not a requirement that rank remain unsupported.

After actual implementation, the existing case ID
nonreal-rank-remains-explicit will keep its exact request and become a
single positive rank-one assertion. The corresponding old XCTest will
replace only that rank refusal with the exact integer assertion. The
eigen refusal, every other original case, input and tolerance remain
unchanged. The collector preserves the exact before/after bytes and checks
that these are the only two authorized capability-transition edits. It
never accepts both unsupported and a successful result for the same check.
