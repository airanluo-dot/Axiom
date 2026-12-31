# Complex inverse unification checkpoint

This isolated branch starts from tested source 9306d64a8191e8dbd9fb091a83b5218b861ad94f
and its permanent evidence 8bef48fff990885b43b0021dbfd897167a0cf354. The 358-item feature reference and the
[trial publication policy](ReleaseValidation.md) are independent of this numerical test.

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

In the [original isolated run](https://github.com/airanluo-dot/Axiom/actions/runs/52977118992),
the product sources were byte-identical to 9306d64. Seven of 39 methods failed
and each helper passed six of the seven additional requests. These checks are
now included in the shared regression suite. The [combined implementation](ComplexMatrixInverse.md)
has been in the integration history since 14d86be. No parallel dispatch layer
is needed in AxiomAutomation. Both earlier implementations and the failure
records are retained with their original source identities.

## Focused commands

python3 script/test_complex_matrix_inverse_unified_reference.py --check-reference
swift test --parallel --jobs 2 --filter 'ComplexMatrixInverseTests|ComplexMatrixInverseBoundaryTests|MatrixBridgeTests|MatrixExpressionTests|MatrixRangeReplayTests|SmallEigenTests|GaussianInverseScalingTests|UnifiedComplexMatrixInverseTests|GaussianDeterminantTests|ComplexInverseToleranceTests' --xunit-output artifacts/complex-matrix-unified/Tests.xml
python3 script/test_complex_matrix_inverse_reference.py --binary-dir .build/debug
python3 script/test_complex_matrix_inverse_unified_reference.py --binary-dir .build/debug
python3 script/test_complex_matrix_inverse_native.py

This branch runs focused Linux verification only. No Mac run or complete
matrix acceptance is implied.


## Selected combined implementation

The product implementation is selected from parallel source
14d86be7ee8f677a071106665881c7dc239b7566. Its effective math changes supersede
the initially proposed second wrapper; no new independent Gaussian solver
is written here. The seven selected product files retain their original
blob contents. The rational C inverse/header remain byte-identical to 9306.

The performMatrixOperation function in MathMatrix.swift owns the nonreal inverse
route before an
optional numerical backend. Bare MathEngine, installed engines, powers,
structured operations and the native workspace therefore reach the same
tolerance-aware function. Named user functions retain their existing override
semantics. The Automation-only duplicate inverse dispatch is removed.

The Gaussian backend uses FLINT gr_mat_nonsingular_solve_den_fflu at original
order, restores each exact row denominator on the inverse columns, and verifies
both exact products. Gaussian determinant and inverse share the same
GaussianMatrix.cpp translation unit and one initialized fmpzi context. There
is no simultaneously compiled GaussianDeterminant.cpp and no second fmpzi
method-table initializer.

An entrywise exact projection certificate
|B - A^-1| <= tolerance * |B| in the real-block representation is sufficient
for BOTH actual infinity-norm product bounds, by submultiplicativity.
The normal nearest-even error bound is at most 2^-53 relative to the rounded
normal component. Smaller tolerances and subnormals use exact stored-bit
rational comparisons. This sufficient certificate does not loosen tolerance.
When inconclusive, the bounded rational inverse checks the actual products;
an inability to fit that proof remains an explicit resource error, not a
numerical pass. A Gaussian resource limit likewise permits only the separate
bounded rational algorithm, never an unchecked result. Other errors and
cancellation are not caught by that path.

Monomial inputs preserve the public 1...1024 range and transpose the actual
scalar reciprocal positions, including oriented zeros. Their products reduce
to exact scalar-block residuals. Dense Gaussian work remains 8*n^3 <= 5,000,000
(maximum n=85), with the pre-existing coefficient and native memory limits.
The rational route keeps its own 2n work, 256 MiB expanded reservation and
100000-digit input bounds; it does not inherit the Gaussian 2467-digit
encoding limit. This is not a promise that every input up to all independent
maxima fits a combined work budget.

The retained native workspace call chain is:
WorkspaceView.evaluate -> WorkspaceCalculationInput.evaluate in
LocalExplanationService.swift -> WorkspaceEvaluator.evaluate/build ->
NumericalFunctionBridge.install. Native math tools use
NativeMathToolRequests -> AutomationService -> matrixExpressionOperation ->
engine(args). CLI and MCP call that same AutomationService, and document
contexts use WorkspaceEvaluator.makeEngine. Bare MathEngine now shares the
core route directly. This source inspection is not a new native UI run.

Five original Gaussian determinant tests, three original tolerance tests,
the unchanged 27-case determinant reference and its 20 determinant / 10
inverse native ABI controls accompany the combined candidate. The 42 original
rational C ABI controls and 32 original inverse protocol cases remain intact.
The new after run must execute 47 Swift methods plus the separate seven
unification cases and all retained reference sets. The actual combined-source
result is recorded below; prior cloud local receipts and 9306 CI remain separate
historical evidence rather than substitutes for this checkout.

The shared full-reference registrar is owned by the integrating thread.
Keep both commands, with 32 and 7 cases respectively:
python3 script/test_complex_matrix_inverse_reference.py --binary-dir .build/debug
python3 script/test_complex_matrix_inverse_unified_reference.py --binary-dir .build/debug
The 27-case determinant checker remains:
python3 script/test_complex_determinant_reference.py --binary-dir .build/debug
Native ABI commands remain test_complex_matrix_inverse_native.py and
test_native_math.py. No public registry, version, Coverage or release policy
is changed by this isolated checkpoint.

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

## Actual combined-source after

Source `ffdd5d19e21d1b7154b3184a6d39bf45987725e6`, fingerprint `21af1890331df63568fc32c23e9330a8ed2440d62f8f20a1680acf1821eabc15`.
Actual Linux x86_64 run [52978934475](https://github.com/airanluo-dot/Axiom/actions/runs/52978934475),
job `164033026822`, Swift 6.2 / Build 68. The complete focused job succeeded.
Its original XML records **47/47 methods, zero failures and zero skips**. These
include the unchanged 32-method inverse/matrix group, the three original
ScalingTests, four new public API methods, five original determinant methods
and three original tolerance methods. Both bare and installed engine calls now
reach and pass the independent 85-dimensional closed-form assertions; the
1024-dimensional permuted matrix and negative-zero reciprocal assertions pass.

The original 32-case inverse and added seven-case unification checkers pass
**32/32 and 7/7 per interface** at their unchanged zero-ULP comparisons. The new
permuted case's actual CLI and MCP raw outputs both retain -0. The independent
determinant 27/27, original matrix operations 97/97, range 124/124, small-eigen
20/20 and lazy-control 32/32 also pass per interface. All reference and collector
verification-issue arrays are empty. All 16 frozen file hashes are identical
to the actual before run; neither fixture, tolerance nor original checker was
relaxed to achieve this result.

Actual rational C ABI controls pass **42/42**. The separately compiled complete
native bridge passes all **20 determinant and 10 Gaussian inverse ABI controls**,
including independent exact two-sided Python integer products and output
failure contracts. Loaded fmpq and Gaussian symbols resolve to the same pinned
FLINT 3.6.0 binary. Its SHA256 is
`31ab69647558d7471df09860ff952421391318054e00d3a4283ebbc33d6cec3b`. Existing native math checks also pass:
647 integer, 15 elementary, 6 polynomial,
42 interval and 34 rational-binary64 checks.

Complete original logs, raw references, raw collector, XML and the original
native-math JSON are preserved under `Evidence/ComplexMatrixUnified-After*`.
Artifact `18334094445` has SHA256
`7aa1c48a37da1fc3e217dbf56d3e4df37ac6687e2a315b8883892defd3e54fe4`.
The imported-source map records each exact upstream blob; no duplicate
Gaussian determinant translation unit or separate fmpzi initialization was
introduced. No shared registry, version, release policy or acceptance list was
changed in this branch.

This Linux result is tied to the source above. The integrating thread must
run the existing complete Linux/Mac suites against its combined source and
include both inverse reference commands and native ABI outputs. The focused
collector is intentionally specific to its 47-method XML; it must not be used
to mislabel a full-suite XML. Native macOS execution, physical use and complete
MAT-008 / full Beta 1 acceptance remain pending.
