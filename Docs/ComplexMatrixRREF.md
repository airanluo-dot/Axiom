# Nonreal complex RREF checkpoint

This is one bounded implementation task within the existing MAT-010 requirement.
It does not complete matrix acceptance or permit a release. The isolated branch
starts at fe34a1235084d2561246bd92a8b2df8abe010177, retaining the verified
combined complex determinant and inverse. Version, Coverage and release gates
are unchanged.

## Original limitation and independent fixed checks

At the unchanged fe34 product base, the shared matrix dispatcher routes nonreal determinant and inverse
operations to the Gaussian bridge. RREF still enters the real-only numerical
bridge, so a matrix such as [[i,1,0],[-1,i,0]] has no implemented row reduction.
Its second row is i times its first. Its exact canonical RREF is
[[1,-i,0],[0,0,0]].

The before checkpoint adds 31 fixed actual CLI/MCP requests and 15 public
XCTest methods, without changing product Sources. The independent checker
uses Python Fraction Gaussian arithmetic only during development. It retains
each original fraction or binary64 component, computes canonical pivots and
checks exact A[:,P] R = A. Each successful complex component has a zero-ULP
comparison; nonzero range errors and strict rounded-residual errors are explicit.
No reference answer is supplied as a product input.

Bare MathEngine and the installed numerical engine must share the new route.
The controls also cover rectangular matrices, zero leading columns/rows,
different rational row denominators, a 5001-digit ratio whose rank would change
if first rounded to Double, minimum nonzero binary64 output, retained real
RREF, user overrides, explicit builtins and unselected branches. Thin 1024-row
and 1024-column matrices retain the public shape boundary. Cancellation,
unsupported unrelated complex operations and a generic dense work limit are
separate tests. The original 47 matrix methods, 97/124 matrix cases,
32+7 inverse cases, 27 determinant cases, 20 small-eigen cases and 32 lazy
list cases remain unchanged.

## Locked mature interface checked before implementation

ThirdParty/native-math.lock.json pins FLINT 3.6.0, LGPL-3.0-or-later, shared
linkage and archive SHA256
b95e2c7792f5eea4a1c8d2d42c4098434756832e57a094b295eb5dfdc9b4c36b.
No dependency version or build configuration is changed.

The exact published header and implementation provide:

gr_mat_rref_den_fflu(slong *rank, gr_mat_t R, gr_ptr den,
                     const gr_mat_t A, gr_ctx_t ctx)

R is the canonical RREF multiplied by a common nonzero denominator. This
interface works over an integral domain that is not a field, which matches
the existing gr_ctx_init_fmpzi Gaussian-integer context. The implementation
uses FLINT's fraction-free elimination. Rank-deficient rectangular matrices
are valid. Non-success status cannot be treated as rank zero. The zero-input
implementation writes rank=0 and den=1; callers must supply initialized zero
output storage because that branch does not overwrite R.

Primary fixed sources:

- https://github.com/flintlib/flint/blob/v3.6.0/src/gr_mat.h
- https://github.com/flintlib/flint/blob/v3.6.0/doc/source/gr_mat.rst
- https://github.com/flintlib/flint/blob/v3.6.0/src/gr_mat/rref_fflu.c
- https://github.com/flintlib/flint/blob/v3.6.0/src/gr_mat/test/t-rref_den_fflu.c
- https://github.com/flintlib/flint/blob/v3.6.0/src/gr/fmpzi.c

## Frozen numerical boundary

Input rank is exact over the original rational or binary64 component values.
Tolerance must not discard a small nonzero complex pivot. Only the final
components are projected once, and every nonzero component must remain finite
and nonzero. Canonical algebraic zeros do not manufacture an input zero sign.

For returned B and pivot columns P, the rounded reconstruction contract is

||A[:,P] B[0:rank,:] - A||_infinity
    <= tolerance * max(1, ||A[:,P]||_infinity * ||B[0:rank,:]||_infinity)

using the real block infinity norm and exact rational evaluation of the
original and returned binary64 bits. The [3i,1] control has a rounded free
entry -i/3; its reconstruction residual is 2^-54, so tolerance 1e-20 must fail.
The [2i,1] counterpart is exactly representable and must succeed at that
tolerance. This boundary does not change the real numerical backend's
existing relative-rank semantics.

The Gaussian work reservation is
8 * rows * columns * min(rows,columns) <= 5,000,000, with the existing public
1024 dimension limit and explicit coefficient/input/output bounds.
Row-denominator clearing is an exact row scaling and therefore does not
change RREF; unlike inverse, no column scale is restored. Finite coefficient
and memory budgets remain errors, not singularity or a fabricated zero rank.
The synchronous FLINT call has no mid-call cooperative cancellation hook;
cancellation is checked at the shared entry and around the bounded call.


## Shared implementation and certification

MathMatrix's existing nonreal dispatcher now includes only the additional
rref operation. Bare engines, composition-layer engines, user formulas,
qualified builtins and structured operations therefore reach the same route.
The real exact and real numerical branches are unchanged. Unrelated nonreal
rank, eigen and space operations remain explicit unsupported cases.

GaussianMatrix.swift retains every exact real rational and lifts approximate
components from their actual binary64 bits. It clears denominators separately
for each row with the existing GMP arithmetic. No input cell is first rounded.
The native call is gr_mat_rref_den_fflu in the already-linked FLINT 3.6.0
Gaussian-integer context. Determinant, inverse and RREF share one C++
function-local initialization guard; there is no duplicate context initializer
or determinant translation unit.

For native R=N/d and its pivot columns P, the bridge first checks canonical
pivots, normalized common denominator and trailing zero rows. It uses FLINT
gr_mat_rank_fflu to prove rank(A[:,P])=rank, then checks
A[:,P]*N[0:rank,:]=d*A exactly with FLINT multiplication. The independent
columns and canonical rank establish the complete row-space equality.
An all-zero matrix is handled as an exact successful rank-zero result.
These are verification identities, not a replacement elimination algorithm.

Each final real/imaginary component uses the existing checked MPFR rational
projection once. The result remains typed approximate complex data; exact
rank does not label its rounded entries as exact rationals. If the existing
entrywise projection certificate is inconclusive, Swift computes the actual
rounded reconstruction residual from the original input rationals/bits.
Only that residual can reject the requested tolerance. A weak sufficient
certificate does not silently relax or reject the actual numerical contract.

The native ABI additionally enforces 4 MiB input, 100000 digits per signed
integer excluding its minus sign, aggregate row heights at most 131072 bits,
a conservative 256 MiB live exact-matrix reservation and 16 MiB output.
The reservation accounts for fraction-free minor heights, intermediate
products and live rectangular verification matrices. These are resource
limits rather than rank thresholds. The 5001-digit fixed ratio remains
admissible; thin 1024 by 1 and 1 by 1024 shapes keep the public dimension
boundary. A synchronous FLINT call still has no cooperative mid-call
cancellation hook.

The new native checker compiles the actual product C++ source with
-Wall -Wextra -Werror, identifies the loaded locked FLINT/GMP/MPFR symbols,
and executes 26 independent result, malformed-input, budget and output
ownership controls. It explicitly checks the upstream zero-input branch,
rectangular ranks, wide coefficients and both maximum thin shapes.
Its command is:

python3 script/test_complex_matrix_rref_native.py --native-prefix .native-math --output artifacts/complex-matrix-rref-native

The implementation has now executed in the source-bound Linux run below.
All original 31 fixed protocol cases and all 62 selected methods retain
their inputs, expectations and tolerances. The before evidence remains
a separate historical result. Mac compilation, UI and full MAT-010
acceptance remain pending.

## Verification commands and status

python3 script/build_native_math.py --check
python3 script/verify_swiftmath.py
python3 script/test_complex_matrix_rref_reference.py --check-reference
swift build --jobs 2 --product axiom
swift build --jobs 2 --product axiom-mcp
swift test --parallel --jobs 2 --filter ComplexMatrixRREFTests
python3 script/test_complex_matrix_rref_reference.py --binary-dir .build/debug

The branch-only Linux workflow retains the original raw failures and does not
start a Mac job. It pins the actual official Swift image used by the verified
ffdd inverse run:
swift:6.2-noble@sha256:0c3cb5ee1d26d362bed002529027e9eda5389bd67319a2bb0734ede78be6e122,
whose recorded compiler is Swift 6.2.4. The workflow verifies swift --version.
The actual before run is complete: source
9f8a99cf56fd16b4dece46f3fde4cbdb876b91b3, fingerprint
e8c821b65b3416fab4b89759ac7c46cf67ca1a80f3395d53648e0b58660f0f0f,
[run 52987589635](https://github.com/airanluo-dot/Axiom/actions/runs/52987589635),
job 164061830281. Product Sources were byte-identical to fe34.

The real 62-method XCTest XML contains 50 passed methods, 12 failed methods
and no skipped methods. All original 47 methods passed; the new set contains
three passed and 12 failed methods. Both the bare and installed engine
original failures are present. CLI and MCP each passed 6/31. All original
32+7 inverse, 27 determinant, 97+124 real/mixed matrix, 20 small-eigen and
32 lazy controls passed per helper. The 42 rational inverse and 20+10
Gaussian determinant/inverse ABI controls passed.

The collector reports evidenceValid=true and passed=false: the run is
correctly failed for the actual missing product capability. Original replies
show unsupported_operation for nonreal RREF; they are not preparation errors.
[The before manifest](Evidence/ComplexMatrixRREF-Before-9f8a99.json)
links permanent full logs, exact XML, original requests/replies and the
collector receipt, with hashes. The future implementation must retain these
31 inputs and 15 methods unchanged. No new RREF implementation or Mac
verification ran at that before checkpoint.


## Actual after results

The complete successful Linux run used source
88bc23c40908e6e3b7d797db02e2517d6140d964 and fingerprint
5a682f526444e766ea663374f3680da3438c8b8200fe51d73a4493a95fad7b36:
[run 52990236413](https://github.com/airanluo-dot/Axiom/actions/runs/52990236413),
job 164071345138. Actual compiler: Swift 6.2.4, Linux x86_64; FLINT 3.6.0
was identified from the loaded locked library.

- 62/62 selected XCTest methods passed, with zero failures and zero skips.
- Both actual helpers passed all 31 new fixed RREF cases.
- Both helpers retained 32 inverse, seven unified inverse, 27 determinant,
  97 typed matrix, 124 matrix range, 20 small-eigen and 32 lazy cases.
- All 26 new Gaussian RREF ABI controls passed. The actual loaded
  gr_mat_rref_den_fflu, gr_mat_rank_fflu and gr_mat_mul symbols belong to the
  locked FLINT installation; their path and binary hash are in the receipt.
- All 42 rational inverse, 20 Gaussian determinant and 10 Gaussian inverse
  ABI controls passed again.
- All 22 frozen test/reference files match the original before checkpoint
  byte-for-byte. No case, zero-ULP assertion or tolerance was relaxed.
- The collector reports evidenceValid=true, passed=true and no issues.

[The after manifest](Evidence/ComplexMatrixRREF-After-88bc23.json) identifies
the permanent complete job log, original 31 request/reply record, exact
62-method XML, full collector receipt and the exact 26-case native JSON.
The native JSON bytes were independently compared with the original
collector SHA256 before saving. This is Linux evidence, not Darwin or UI
acceptance.

The intermediate
[61bb89 run](Evidence/ComplexMatrixRREF-InitialAfter-61bb89.json) is retained
as failed. Its product tests and protocol checks passed, but the new native
verifier terminated with a segmentation fault and produced no ABI receipt.
The official FLINT header declares extern char flint_version[], whereas
that verifier incorrectly treated the array contents as a pointer.
Commit 88bc23 only corrected the verifier's array-address read; its four
product files are unchanged from 61bb89. The later successful 26-case
receipt does not replace the earlier failure.

## Integration handoff

Register the fixed reference script in the existing complete Linux/Mac
reference list without changing its 31-case fixture:

python3 script/test_complex_matrix_rref_reference.py --binary-dir .build/debug

Run the separate actual C ABI check in both environments:

python3 script/test_complex_matrix_rref_native.py --native-prefix .native-math --output artifacts/complex-matrix-rref-native

Preserve artifacts/complex-matrix-rref/ReferenceResults.json and
artifacts/complex-matrix-rref-native/Results.json. The focused collector
script/collect_complex_matrix_rref_evidence.py additionally expects its
own SourceIdentity.json and 62-method Tests.xml; it is not a substitute
for the complete integrated XCTest result.

This isolated branch did not modify the public reference registry, Version,
Coverage, release workflow or strict acceptance gates. The full 358-item
target remains pending. Nonreal rank, nullspace and space extraction are
separate remaining product capabilities at this checkpoint.

## Combined integration

[The integrated Linux checks](Evidence/Cloud-ComplexRREF73.json) retained all
15 RREF methods and the 31 protocol inputs, and covered the final 62-method
matrix selection. The main verification workflow calls the direct RREF ABI
test on both Linux and macOS. The reference registry now includes the fixed
CLI/MCP checker. The first trial uses the [current policy](ReleaseValidation.md).
