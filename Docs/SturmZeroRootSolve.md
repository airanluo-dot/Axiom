# Exact zero-real-root factor proofs in equation solving

## Integrated result

[Solver change 66e45c9](https://github.com/airanluo-dot/Axiom/commit/66e45c99b8c2a46fb0c1a7f6e1917a03f243d1ef)
used the same fixture and seven new tests as the retained failure below.
The [Linux results](Evidence/Cloud-Sturm67.json) include 70 focused methods
and 22/22 checks through each helper after the change. They do not establish
a Darwin result. See also the [before and after archive](Evidence/Cloud-Sturm67.zip).

The exact factorization bridge verifies the coefficient product before
returning square-free integer factors. Linear and quadratic factors use
existing exact formulas. Every odd-degree polynomial has a real zero.
For a quartic factor, `RationalPolynomialFactorization.Factor.realRootCount()`
calls FLINT's Sturm count. A result of zero discharges this branch over
the entire real line. A positive count supplies no root coordinates.
The original interval and domain tests still apply to all candidates,
and unlocated branches continue to prevent a completeness claim.
The original degree limit, arithmetic budgets and cancellation checks apply.

The event stream includes the proof alongside the corresponding factor.
The bilingual `native-sturm-no-real-roots` step uses that observation from
the same solve and preserves earlier candidates and pending branches.
No individual Sturm sequence terms are inferred by the UI.

## Fixed independent references

`Docs/ValidationCases/SturmZeroRootSolve.json` contains 22 immutable inputs and
expectations. Test-only Python Fraction arithmetic verifies the exact positive
sum-of-squares certificates for the nonvanishing factors. For example:

\[
x^4+x+1=(x^2-1/2)^2+(x+1/2)^2+1/2>0.
\]

The suite includes reflection, translation, nonzero rational/negative content,
multiple factors, multiplicity, original and cancelled rational poles,
irrational poles, known linear/quadratic roots, a closed endpoint and a
restricted interval. Cubic and quartic real-root controls retain incomplete
results, as does a degree-six positive irreducible factor outside the narrow
bridge. Empty original domains and same-execution learning branches are checked.

Rational and quadratic display coordinates retain the existing 8-ULP allowance.
Only unresolved numerical cubic/quartic controls use the existing solver
reference's 1e-8 absolute allowance. No original fixture or tolerance is changed.
The original 17 native factor-solver, 39 exclusion and 27 quadratic-projection
cases run independently even when the new before assertions fail.

## Reproduction and evidence

```sh
python3 script/build_native_math.py --check
python3 script/verify_swiftmath.py
python3 script/version.py
swift build --jobs 2 --product axiom
swift build --jobs 2 --product axiom-mcp
swift test --parallel --jobs 2 --filter 'SturmZeroRootSolveTests|NativePolynomialSolveTests|LearningPolynomialSolveTests|RationalFactorSolverTests|SolverDomainPrecisionTests|SquareFreeSolverTests' --xunit-output artifacts/sturm-zero-root-solve/Tests.xml
python3 script/test_sturm_zero_root_solve_reference.py --binary-dir .build/debug
python3 script/test_native_polynomial_solve_reference.py
python3 script/test_polynomial_exclusions_reference.py
python3 script/test_quadratic_projection_reference.py
```

The dedicated receipt retains actual source/fingerprint, raw requests and
responses, binary/resource SHA256, XCTest XML and fixed-file hashes. All
independent failures remain failures. Linux evidence does not establish Darwin,
native UI, all algebraic completeness or complete feature acceptance.


## Actual before result

The original product was executed in
[run 52961776745](https://github.com/airanluo-dot/Axiom/actions/runs/52961776745),
job 163976097863, source `24ad5d493bf14480c0a7e850ffb7939fd6371743`.
The actual source identity records no product difference from db1851c0 and no
worktree changes. Fingerprint:
`ae1a457de31bd5a678a0b9fdfc456e9735521750dc3ba76572d23445c7406799`.

The run failed: actual XML records 51 XCTest methods, 47 passed, four failed,
zero skipped. The new seven account for three passes and four failures.
CLI/MCP each pass 5/22, with no transport/verifier issue. The original 17/39/27
references and all 44 selected old XCTest methods pass. In particular, the
original positive quartic returns `undetermined`, `isComplete=false`;
the actual higher-degree and positive-real-root controls retain their intended
incomplete semantics.

Permanent evidence: `Evidence/SturmZeroRootSolve-Before-Reference.json`,
`Evidence/SturmZeroRootSolve-Before-Validation.json`,
`Evidence/SturmZeroRootSolve-Before-Tests.xml`,
`Evidence/SturmZeroRootSolve-Before-Summary.json` and the complete `SturmZeroRootSolve-Before.log`.
This is a failing baseline, not a product repair or native result.


## Integration with the independent solver branch

Both histories contain the original seven methods and 22 immutable checks.
The merged code keeps the exact root-count result on the verified factor
when recording the corresponding remainder. The derivation consumes this
record directly, without a second coefficient search or a second root count.
The result notes include the number of discarded factors. A cubic is already
known to have a real root and needs no native test for an empty real zero set.

No original test, fixture, tolerance, C ABI, library lock or version is modified.
The 22 cases and seven new methods also remain byte-identical to their failed
before run. The after workflow additionally executes the existing 28-case C ABI
script, which checks real loaded FLINT/GMP/MPFR symbol paths and library hashes,
and the coverage gate controls.

`script/run_reference_checks.py` now includes
`test_sturm_zero_root_solve_reference.py` immediately after the original
native factor-solver suite. The source baseline actually had 67 registered
scripts; all 67 remain, making 68 with this addition. The default command uses
the real `.build/debug/axiom` and `axiom-mcp`, with 22 fixed cases per
interface. Full Linux/Mac integration will therefore run the same checks.

The scope remains real equation solving. A zero real-root count does not claim
absence of complex roots. Exact native counting is documented by the
[FLINT API](https://flintlib.org/doc/fmpz_poly/_fmpz_poly_num_real_roots_sturm.html);
the repository's unchanged native lock remains FLINT 3.6.0 with its existing
verified archive and LGPL shared linkage. No new dependency is introduced.

## Actual after result and integration boundary

Source `08124f397c705a93a4d2507beec6f4d5f101cd93` passed
[run 52964121499](https://github.com/airanluo-dot/Axiom/actions/runs/52964121499),
job 163983902034, on Linux x86_64 / Swift 6.2. Fingerprint:
`c7bef9439c5f2f002c6849ef2cdbc3d8f651c9e14fdb7d7d17dc742329b9895f`.

Actual XML: 51/51 XCTest, zero skipped. Actual helper checks: 22/22 per interface,
with unchanged 17/17, 39/39 and 27/27 retained references. The existing product
C root-count ABI passes 28/28 and records the loaded native symbol paths and
library hashes. All original fixed input, checker and assertion-file hashes
match the failed before run. Source/worktree checks report no issues or changes.

The permanent `Evidence/SturmZeroRootSolve-After-Summary.json` points to the
complete raw job log, original reference JSON, consolidated evidence and actual
XCTest XML. The before files remain unchanged. These are portable results only;
Mac, physical usage, higher-degree root isolation and full CAS acceptance remain
pending.

A read-only comparison found the parallel implementation in commit
`66e45c99b8c2a46fb0c1a7f6e1917a03f243d1ef`. It carries a proven-empty flag
with each factor and remainder event, counts only quartics (an odd degree has
a real root), and registers the new rule's bilingual display title. Both
implementations preserve positive-count unresolved branches. Preserve that
catalog addition and valid explicit factor provenance when integrating. Do not
attribute this source-specific CI result to the parallel or eventual merged
source; run the combined source through the unchanged fixed checks.

Exact reproduction additions for this after run:

```sh
python3 script/test_coverage_gate.py
python3 script/test_polynomial_real_root_count.py
```

## 严格集成中的最终求解分支

后续严格接续分支选择并行提交 `46670831cfbf30dc16d9cce1daf0ae5f39db023a` 的三份求解源码及 `66e45c99b8c2a46fb0c1a7f6e1917a03f243d1ef` 的双语规则目录。精确零计数随同一次求解中的因子及 remainder 事件传递；仅对已验证的无重根整系数四次因子调用既有计数接口，每个因子调用一次。奇次因子不能获得全实轴零实根结论，仍保持未确定；实根证明明确不否定复根。几何的既有计数接口与实现未变。

本文件上面的 `08124` 成绩仍只属于原 `08124` 源码，完整 before/after 原件保留。并行组合记录位于 [Cloud-SturmCombined67.json](Evidence/Cloud-SturmCombined67.json) 及 [原日志集合](Evidence/Cloud-SturmCombined67.zip)。它们也只描述其记录的提交/指纹。包含图形、文件操作和 App 宿主变更的最终严格集成还须运行完整验证，不能把这些子集成绩直接标成本集成或完整 Beta 通过。
