# Certified small real-matrix eigenpairs

## Original observed failure

The general `matrix` operation with `op: "eigen"` returned eigenvalues `[1,0]`
for `[[1,0],[0,1e-20]]` and `[1e300,0]` for `[[1e300,0],[0,1e-100]]`.
Both omitted values are nonzero and representable. The separate existing
`eigenSymmetric` diagonal path returned the correct second example, with zero
residual. The general result reported success with a small residual; a small
backward residual alone did not certify each small eigenvalue.

In `AcceleratedLinearAlgebra.swift`, global binary64 normalization could erase
an entry, and `center - sqrt(discriminant)` could erase a nonzero root even
without underflow. The old pair checker only required finite results. This is
the first proven numerical loss; it precedes JSON or the CLI/MCP adapters.

`Evidence/SmallEigen-Build55-Before.json` retains all20 actual requests and raw
responses through both retained Build55 helpers. Each interface passed10/20;
there were no protocol or verifier failures. Version, executable/resource
hashes and the separately inspected source checkout are retained. Baseline
mode never turns a mathematical failure into a pass.

## Reuse of existing native computation

Both Linux and macOS use the same bounded1×1/2×2 path. This does not route around
macOS tests. General3×3 and larger native matrices continue to call Accelerate
DGEEV, and the existing native3×3 eigenpair test is unchanged. No new library,
large-integer implementation, runtime Python or subprocess is introduced.

For a2×2 matrix, existing GMP-backed rationals retain the actual four input
binary64 bit patterns. The trace and discriminant are computed exactly.
GMP square-root/remainder identifies exact rational radicals; otherwise the
existing MPFR outward interval evaluator determines the final rounded roots.
The original expression `center ± sqrt(discriminant)` is narrowed only after
cancellation is resolved. No finite matrix coefficient is normalized away.

Real vector directions use the original symbolic algebraic root, not the
already rounded reported eigenvalue. Existing MPFR projection normalizes each
component after the exact or interval direction is formed. For conjugate roots,
the normalization square is rational, so the existing certified square-root
projection suffices. Repeated and defective eigenvalues may have dependent
eigenvectors; the result continues to say that a complete eigenbasis is not
assumed. A mathematically nonzero root or required normalized component outside
finite nonzero binary64 range is an explicit error, not a manufactured zero.

The actual returned binary64 vectors and eigenvalues are then lifted back to
exact rationals to calculate `AV−VΛ`. The scaled backward-error test compares
exact squared magnitudes to the requested tolerance. The reported maximum
absolute residual is rounded with MPFR, preventing an intermediate sum/product
from overflowing or hiding the measured error. This check complements the
certified root projection; it is not used as proof that a tiny root equals zero.

## Independent references and execution status

`ValidationCases/SmallEigen.json` contains20 fixed references. Its generator
uses standard-library Python `Fraction` on each input binary64 value and the
closed quadratic formula evaluated with Decimal2500 and Decimal5000. Both
independent precision runs must produce the same final binary64 root. Product
output is never read when generating expectations. The root requirement is
**0 ULP**; no reference or original assertion was relaxed.

The cases cover diagonal and nondiagonal small roots, cancellation in dense
matrices, irrational roots, ordinary/tiny/large conjugate pairs, extreme real
scales, minimum subnormal roots, repeated/defective roots, an exact zero root,
true overflow and unrepresentable normalized components. The real CLI/MCP
verifier also independently recomputes normalization, backward residual and
reported residual metadata with Decimal2500, and requires protocol agreement.

```sh
swift test --filter SmallEigenTests
python3 script/test_small_eigen_reference.py --binary-dir .build/debug
```

The implementation and references were submitted for the coordinated root
build. No Swift compilation or post-fix CLI/MCP execution was performed in this
sub-worktree. Their actual result belongs in the integration checkpoint after
those commands execute. Mac evidence and all original MAT-015/MAT-016/MAT-017
acceptance remain distinct; this source change does not grant full acceptance.
