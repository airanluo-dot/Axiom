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
failure. The preserved before workflow ran actual bare/installed engine methods and
48 fixed CLI/MCP requests before product code changes; its exact results
and original failures appear below.

The independent small matrix [[i,1,0],[-1,i,0]] has exact rank one.
Its row-space basis is the row (1,-i,0), its original-column basis is
the column (i,-1), its right-kernel basis is (i,1,0) and (0,0,1),
and its left-kernel basis is (-i,1). These are ordinary exact linear
identities. As in the existing real and exact APIs, leftnullspace means
kernel(transpose(A)), not kernel(conjugateTranspose(A)).

## Shared implementation boundary

The implementation reuses the already-linked FLINT 3.6.0 gr_mat_rref_den_fflu result and its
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
official Swift 6.2.4 image. No new Mac job is started. The actual before run is complete: source
240b644b5df4e241af3e14e2ace2e79c1766f1a1, fingerprint
86b205ec89c0d89dc141e25386810701b23a09edb404dd37cbd9c56e878cd5a0,
[run 52993825461](https://github.com/airanluo-dot/Axiom/actions/runs/52993825461),
job 164082837019. Product Sources match the verified RREF base.

The 78-method XML records 64 passed methods, 14 failed methods and no
skips. All original 62 methods passed; the new set has two passes and
14 failures. CLI and MCP each passed 4/48. All original RREF/inverse,
determinant, real/mixed matrix, eigen and lazy controls passed, as did
the 26+42+20+10 native ABI checks. Both bare and installed engine
failures are present; full actual replies reject the new nonreal
operations rather than reporting a protocol preparation failure.

The collector reports evidenceValid=true, passed=false and no
verification issues. [The original before manifest](Evidence/ComplexMatrixSpaces-Before-240b64.json)
links permanent complete logs, original request/reply records and exact
XML. It also preserves the complete original RREF fixture and XCTest
bytes before the later explicit rank-capability assertion change.
No new space implementation has executed at this before checkpoint.

## Explicit capability transition after implementation

The original RREF run's 31 cases and 15 methods remain immutable in its
permanent source-bound evidence. Its retained rank refusal was a real
missing capability, not a requirement that rank remain unsupported.

After actual implementation, the existing case ID
nonreal-rank-remains-explicit keeps its exact request and has become a
single positive rank-one assertion. The corresponding old XCTest
replaces only that rank refusal with the exact integer assertion. The
eigen refusal, every other original case, input and tolerance remain
unchanged. The collector preserves the exact before/after bytes and checks
that these are the only two authorized capability-transition edits. It
never accepts both unsupported and a successful result for the same check.


## Implementation checkpoint

The product change factors the existing exact reduction result out of its
final projection. The same native call and all existing exact certificates
remain unchanged. The private result retains original rational/binary64
components, exact reduced coordinates and canonical pivot columns.

The shared dispatcher routes the five new nonreal operations to this result.
Rank returns its certified integer. Original-column extraction copies the
original MathValue cells directly. Row-space extraction reuses the existing
checked RREF projection. Kernel vectors use the certified free-column
construction, then final checked projection and the actual original-equation
residual when needed. Left kernels apply this same route to the ordinary
transpose. Real matrix branches remain unchanged.

Only GaussianMatrix.swift and MathMatrix.swift contain product changes.
The C++ bridge, headers, locked libraries and new 26-case native verifier
are unchanged from the already-verified RREF checkpoint. No new elimination
algorithm or native symbol is introduced. No source string, callback,
condition or random operation is reevaluated while extracting a basis.

The 48 new protocol cases and 16 new methods remain byte-identical to the
before source. [The explicit rank transition](ComplexMatrixSpacesRankTransition.md)
documents the sole former rejection upgraded in the earlier RREF corpus.
The after workflow checks these exact source differences and all
78 selected methods. Its actual Linux result is recorded below; Mac
results remain separately identified.

## Actual after result

Source 2db91f66e83f9e2dff4db6bac652095da089e939 ran in
[52996333964](https://github.com/airanluo-dot/Axiom/actions/runs/52996333964),
job 164091236641. The actual source fingerprint is
8fc2573c7c49a600a6497dea80f4cf351a9fcc0c5f05df729f7cd9fde8833e29.
The clean Linux x86_64 checkout used Swift 6.2.4 and the locked FLINT
3.6.0 library. It changed only GaussianMatrix.swift and MathMatrix.swift
under Sources relative to the verified RREF base.

The exact XML records 78/78 passed methods, zero failed methods and no
skips. All 16 new methods passed alongside the original 62 methods.
The 48 fixed independent reference cases passed 48/48 through each actual
CLI and MCP helper. The original 31 RREF cases also passed, with the one
explicit rank-capability transition described above. The 32+7 inverse,
27 determinant, 97 typed matrix, 124 range, 20 eigen and 32 lazy cases
all passed through each helper. The linked C ABI controls passed
26 RREF, 42 rational inverse, 20 Gaussian determinant and 10 Gaussian
inverse checks. These C checks executed on Linux, not Darwin.

All 26 protected files match their fixed before source byte for byte.
This includes the new 48-case fixture, its checker, all 16 new methods,
and the unchanged native RREF bridge and verifier. The collector records
evidenceValid=true, passed=true and no verification issues. The authorized
rank assertion transition is checked separately against the complete
preserved original fixture and XCTest bytes. No check accepts both a
failure and a successful mathematical result.

[The after manifest](Evidence/ComplexMatrixSpaces-After-2db91f.json) links
the permanent complete job log, raw validation receipt, exact XML,
original requests and replies, actual binary and adjacent-resource hashes,
and native receipts. The previous failed source, original responses and
all original failed assertions remain in the before manifest. The after
product commit is f2b63c6a7c63e99b3691281c8cbd03a8feb9e6b2; the subsequent
2db91f66e83f9e2dff4db6bac652095da089e939 records the explicit assertion
transition and the after workflow, rather than changing the new cases.

For the next complete Linux and Mac reference run, register the existing
command once:

```sh
python3 script/test_complex_matrix_spaces_reference.py --binary-dir .build/debug
```

It has 48 fixed cases and writes
artifacts/complex-matrix-spaces/ReferenceResults.json. Keep the existing
31-case RREF checker and 26-case native RREF verifier registered as well;
this module does not introduce another C ABI. The focused collector
expects its specific 78-method XML and must not be applied as a count
gate to an unrelated complete-suite XML.

The current result does not prove Mac execution, native UI behavior,
complete matrix acceptance or release readiness. Full MAT-017 and the
original 358 requirements remain subject to their existing acceptance.
