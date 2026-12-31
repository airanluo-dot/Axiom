# 非实复数矩阵特征值与特征向量

## 范围与当前状态

本项对应原完整范围 MAT-015（eigenvalues）、MAT-016（eigenvectors）。基准为严格 Build 76 `acaf8c924bfc6cf1b72011f8dff3053c33201816`；独立分支 `codex/complex-matrix-eigen-20261231`。原失败基线已实际执行并永久保存。产品源码 `209ffea32c78e2b9fdf5295960d803f67a0d4906` 已实际通过所选96个XCTest、新56项双接口参考与64项C ABI；该轮整体仍因一个未升级的历史拒绝控制而失败，下文保留完整原件与明确边界。完整矩阵、原生应用和最终验收仍未完成。

原基线 AxiomMath 已有非实复数 determinant/inverse/RREF/rank/向量空间；当时 eigenvalues/eigenvectors 仍转入只接收实数的可选数值后端。最小反例 `matrix([[i,1],[1,-i]])` 的特征多项式为 λ²，代数重数为 2，几何维数为 1。两个请求必须给出完整重数与相应右特征向量，不能假定存在完整特征基。

## 冻结验证

- `Docs/ValidationCases/ComplexMatrixEigen.json` 固定 56 个请求；真实 CLI/MCP 各执行同一组。参考脚本只把原矩阵和原操作发送给产品，不把已知特征值/向量送入输入。
- 独立开发参考在 Q(√d, i) 中以 Fraction 核对 det(xI−A)=∏(x−λ)，保留精确代数重数；最终特征值 0 ULP，向量单位范数误差 ≤2e−15，原始输入与实际返回 binary64 的双精确有理残差受原请求 tolerance 限制，原几何维数由参考消元交叉核对。
- 18 新 XCTest 通过裸 MathEngine 与安装后引擎调用同一公开 API；保留原 78 相关方法。原非实谱拒绝控制在 before 保持原字节；能力实现时单独记录明确升级，不能同时接受拒绝与成功。
- 保留原 97/124 矩阵、32/7 逆、27 行列式、31 RREF、48 向量空间、20 实数小谱、32 惰性分支固定参考，以及 42/26/20/10 原生 ABI 检查。

复现命令：

```sh
python3 script/test_complex_matrix_eigen_reference.py --check-reference
python3 script/test_complex_matrix_eigen_reference.py --binary-dir .build/debug
swift test --parallel --filter ComplexMatrixEigenTests
```

每次实际运行保存原始请求、stdout/stderr、回复、XCTest XML、源码 SHA/指纹、真实 Swift 版本、helper SHA256 与相邻资源 SHA256。此分支工作流只运行 Linux，不触发额外 Mac。

## 成熟后端与候选实现合同

复用既有已锁定 FLINT 3.6.0；其 [gr_mat_eigenvalues](https://github.com/flintlib/flint/blob/v3.6.0/src/gr_mat/eigenvalues.c) 实际调用成熟特征多项式和根接口，[gr_mat_nullspace](https://github.com/flintlib/flint/blob/v3.6.0/src/gr_mat/nullspace.c) 返回精确右核。复数代数数域使用 [gr_ctx_init_complex_qqbar](https://github.com/flintlib/flint/blob/v3.6.0/src/gr/qqbar.c)，最终用 [qqbar_get_acb](https://github.com/flintlib/flint/blob/v3.6.0/src/qqbar.h) 与现有有理数投影桥验证 binary64 舍入。没有新增第三方依赖或重写 QR/Jacobi。

实施边界为非对角矩阵最多 4 阶；对角矩阵保持公开 1…1024 阶。精确实数元素必须保留原有理数，complex/real 元素保留原 binary64 位。零分量与真正极小非零区分，不能将不可表示非零分量归零；distinct 精确根若投影碰撞要明确未收敛。根与向量仅在请求时投影；缺陷谱返回合法配对向量并明确可线性相关，不假造完整基。tolerance 不决定精确代数重数，也不被提升为机器 epsilon。

源码209ffea的实际C ABI检查已核对上述FLINT调用及加载库路径、版本与SHA256；记录仅适用于该次Linux执行，不替代Darwin或原生App验收。

## 已执行的原失败（2026-12-31）

源码 `3a6574c0d2bf6455b2d9bb2720cd784070df55e6` 的 [Linux run 53002190651](https://github.com/airanluo-dot/Axiom/actions/runs/53002190651) 已结束失败。真实 Swift 6.2.4 / Linux x86_64；指纹 `858a411ed4d4940b6d90e2c5675c7b75f222a6702ad087b2e6d0d1c72f5121d4`；产品 Sources 与基准完全相同。

96 个所选 XCTest 实际执行：80 通过、16 失败、0 skip；原 78 方法全部通过，新 18 方法中的实数保留与取消控制通过，16 个缺口/边界方法失败。56 个原始请求全部得到 CLI/MCP 回复，各 2/56 通过；原 97/124、32/7、27、31、48、20、32 协议参考全部通过；42/26/20/10 原 ABI 控制通过。collector verificationIssues=[]，证据有效且产品仍失败。

原 `[[i,1],[1,-i]]` 的公式/builtin 请求实际返回 unsupported_operation，尚未给出任何谱；structured `matrix op:eigenvalues/eigenvectors, expression` 则更早返回 operation_error / Unknown matrix operation。两种首错分开保留：后者未进入数学引擎，前者与裸/安装引擎 XCTest 共同证实非实谱能力缺口。完整日志、原始 requests/replies、XML、源码/二进制/资源指纹永久保存在 `Docs/Evidence/ComplexMatrixEigen-Before-3a6574c*`。后续结果不得覆盖或改写这些原件。

## 本次候选的实现边界

- 新文件为 `Sources/CNativeMath/ComplexMatrixEigen.cpp`、`include/AxiomComplexMatrixEigen.h`、`Sources/AxiomMath/ComplexMatrixEigen.swift`。`MathMatrix.swift` 只增 eigenvalues/eigenvectors 分派，原 `GaussianMatrix.swift` 与两个矩阵 C 后端逐字保留。`MatrixExpressionOperations.swift` 只增两个 typed expression 操作，不改旧 eigen/eigenSymmetric 实数 bundle。
- FLINT 在复数代数数域求出 distinct 根与整数代数重数，精确重乘特征多项式；右核使用成熟 `gr_mat_nullspace`，验证精确秩与 `(A−λI)V=0`。右向量单位范数、首个非零分量为正实数。代数重数大于几何维数时，只重复已认证的合法方向；不会声称这些列构成完整特征基。
- 非对角根按精确实部、再虚部排序；对角矩阵保持原对角顺序与原零符号，1024 阶仅请求值时不生成向量。两个 distinct 精确根落到同一 binary64 坐标时明确 non_convergence。
- 最终实/虚分量只投影一次。精确有理分量调用现有 GMP/MPFR 一般投影；非有理分量用 qqbar 的包含区间与 MPFR 两端舍入一致。真正非零结果投成零或无穷时明确 unsupported_operation。
- eigenvalues 单独校验投影误差 `|Re(λ−λhat)|+|Im(λ−λhat)| ≤ tolerance × max(1, |Re λhat|+|Im λhat|)`。eigenvectors 同时在原始精确输入与实际返回 binary64 位上检查 `||A vhat−λhat vhat||∞,1 ≤ tolerance × (||A||∞,1+|λhat|1) × ||vhat||∞,1`；绝不把 tolerance 提高到机器 epsilon。返回向量矩阵的实际 binary64 精确秩必须等于原几何维数。
- 非对角输入最大4阶、编码4 MiB、每整数100000十进制位且约分后分子/分母分别不超过131072 bit；FLINT context 的代数次数64、系数高度262144 bit；最终投影精度128…32768 bit。受此有限预算限制的一般不可约谱可能明确 resource_limit 或 non_convergence，不宣称所有四阶谱都可完成。对角路径保留原100000位 Swift 有理数预算。所有同步库调用前后检查 Swift 取消；库内部没有协作取消回调，不承诺未测的取消延迟。
- 新直接 C ABI 验证脚本 `python3 script/test_complex_matrix_eigen_native.py` 固定64项，核对实际加载 FLINT/GMP/MPFR 的路径/版本/SHA256、并发首次初始化、精确谱/投影、调用者 MPFR flags 与失败指针/长度所有权。原生输出仅成功时发布。该脚本不构成原生 App 或用户界面验收。
- 原 RREF/Spaces 各一个 diag(i,1) 拒绝例，以及两个 XCTest 拒绝断言，保留 ID、输入和原始字节；候选明确升级为原对角谱 `(i,1)`、0 ULP。checker 仅增加这类结果的严格解码分支，原其余数值断言不变。完整 replacement 原文逐项记录于 collector；不允许 unsupported 与成功二选一通过。

## 首次候选的真实编译失败

`faf664564d8b0cdc4d21b0c57b86eb784a17f77c` / [run 53003731022](https://github.com/airanluo-dot/Axiom/actions/runs/53003731022) 已失败。新 C++ 文件将 GMP/MPFR 头放在 FLINT 之后，导致 FLINT 固定头中条件声明的 fmpq_set_mpq / arb_get_interval_mpfr 不可见。GCC 原生校验与 Clang helper 构建均真实拒绝；本轮新 ABI、XCTest、协议请求均为 0 个执行，不能称数学失败或通过。原件保存在 `Docs/Evidence/ComplexMatrixEigen-Compile-faf6645*`。修正仅将两头移到 FLINT 之前，原56参考和18方法不变。

## 209ffea 的实际结果与最后一项历史拒绝控制

[run 53004247972](https://github.com/airanluo-dot/Axiom/actions/runs/53004247972) / [job 164117867210](https://github.com/airanluo-dot/Axiom/actions/runs/53004247972/job/164117867210) 已实际结束。环境为 Linux x86_64、Swift 6.2.4、锁定 FLINT 3.6.0；源码指纹为 `6e7f7c29c35b0ecb26a6e6f05709cddb7a4e0629cb4694b12c5d17bc3668d42c`。

96个所选XCTest均实际通过，0失败、0skip；新56项参考CLI/MCP各56/56；新C ABI64/64。原7统一逆、27行列式、97/124矩阵、20实数谱、32惰性分支、31RREF、48向量空间参考，以及42/26/20/10旧ABI检查均通过。原32逆矩阵清单各31/32，因此整体run与原collector仍为失败，不能改写为整轮成功。

遗漏的是 `ComplexMatrixInverse.json` 内原ID `unimplemented-complex-eigen-stays-explicit`：输入仍是 `eigenvalues(matrix([[i,0],[0,1]]))`。该历史控制原要求 unsupported_operation；能力实现后明确升级为同一对角顺序的 `(i,1)`，两分量0 ULP，近似类型元数据不得误称精确。其余31项、所有请求、ID、原容差逐字保留；新checker不同时接受错误与成功。collector保存完整原文替换对，确保除此之外没有放宽。

`Docs/Evidence/ComplexMatrixEigen-209ffea*` 保存原完整job日志、collector、56项请求/回复、64项ABI和96方法XML；原整体失败原件保持不变。原artifact18346356236为1,896,634字节，SHA256 `731972c2bf9cd8115d696c00c84e142a6a4f0f7a7a4917dbb264e83b10d62b4a`；其中原32项逆参考回执的SHA256为 `baf745780d128de1396e9b69f0a932c12af457fa3055bef13bbcd62bbbae06a7`。

独立分支 `codex/complex-matrix-eigen-readback-20261231` 的 `script/read_complex_matrix_eigen_original.py` 仅用GitHub API读取这份既有产物，验证完整ZIP身份/哈希、恢复唯一原回执、分别复算旧31/32和新32/32断言，并运行损坏回复拒绝控制。该读回操作不编译Swift/C、不调用Axiom，不把校验器结果当作新产品运行。其结果尚须以该分支的实际readback收据为准；后续整合源码的完整Linux/Mac验收仍由主线程执行。

完整参考清单应登记：

```sh
python3 script/test_complex_matrix_eigen_reference.py --binary-dir .build/debug
python3 script/test_complex_matrix_eigen_native.py
```

第一条固定56项双接口，写入 `artifacts/complex-matrix-eigen/ReferenceResults.json`；第二条固定64项C ABI，写入 `artifacts/complex-matrix-eigen-native/Results.json`。新谱参考和新ABI均需在下一次完整Linux/Mac批次执行及上传；本专项未执行macOS、原生UI或实机验收。
