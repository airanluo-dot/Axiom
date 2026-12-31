# 非实复数矩阵特征值与特征向量

## 范围与当前状态

本项对应原完整范围 MAT-015（eigenvalues）、MAT-016（eigenvectors）。基准为严格 Build 76 `acaf8c924bfc6cf1b72011f8dff3053c33201816`；独立分支 `codex/complex-matrix-eigen-20261231`。当前只冻结失败基线，尚未修改产品源码、未运行本专项测试。完整矩阵、原生应用和最终验收仍未完成。

当前 AxiomMath 已有非实复数 determinant/inverse/RREF/rank/向量空间；eigenvalues/eigenvectors 仍转入只接收实数的可选数值后端。最小反例 `matrix([[i,1],[1,-i]])` 的特征多项式为 λ²，代数重数为 2，几何维数为 1。两个请求必须给出完整重数与相应右特征向量，不能假定存在完整特征基。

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

## 成熟后端与拟实施合同

复用既有已锁定 FLINT 3.6.0；其 [gr_mat_eigenvalues](https://github.com/flintlib/flint/blob/v3.6.0/src/gr_mat/eigenvalues.c) 实际调用成熟特征多项式和根接口，[gr_mat_nullspace](https://github.com/flintlib/flint/blob/v3.6.0/src/gr_mat/nullspace.c) 返回精确右核。复数代数数域使用 [gr_ctx_init_complex_qqbar](https://github.com/flintlib/flint/blob/v3.6.0/src/gr/qqbar.c)，最终用 [qqbar_get_acb](https://github.com/flintlib/flint/blob/v3.6.0/src/qqbar.h) 与现有有理数投影桥验证 binary64 舍入。没有新增第三方依赖或重写 QR/Jacobi。

实施边界为非对角矩阵最多 4 阶；对角矩阵保持公开 1…1024 阶。精确实数元素必须保留原有理数，complex/real 元素保留原 binary64 位。零分量与真正极小非零区分，不能将不可表示非零分量归零；distinct 精确根若投影碰撞要明确未收敛。根与向量仅在请求时投影；缺陷谱返回合法配对向量并明确可线性相关，不假造完整基。tolerance 不决定精确代数重数，也不被提升为机器 epsilon。

范围、资源上限和实际已执行结果会随可验证实现补充。当前文档不声称 FLINT 新路径已经由产品实际调用或已通过。

## 已执行的原失败（2026-12-31）

源码 `3a6574c0d2bf6455b2d9bb2720cd784070df55e6` 的 [Linux run 53002190651](https://github.com/airanluo-dot/Axiom/actions/runs/53002190651) 已结束失败。真实 Swift 6.2.4 / Linux x86_64；指纹 `858a411ed4d4940b6d90e2c5675c7b75f222a6702ad087b2e6d0d1c72f5121d4`；产品 Sources 与基准完全相同。

96 个所选 XCTest 实际执行：80 通过、16 失败、0 skip；原 78 方法全部通过，新 18 方法中的实数保留与取消控制通过，16 个缺口/边界方法失败。56 个原始请求全部得到 CLI/MCP 回复，各 2/56 通过；原 97/124、32/7、27、31、48、20、32 协议参考全部通过；42/26/20/10 原 ABI 控制通过。collector verificationIssues=[]，证据有效且产品仍失败。

原 `[[i,1],[1,-i]]` 的公式/builtin 请求实际返回 unsupported_operation，尚未给出任何谱；structured `matrix op:eigenvalues/eigenvectors, expression` 则更早返回 operation_error / Unknown matrix operation。两种首错分开保留：后者未进入数学引擎，前者与裸/安装引擎 XCTest 共同证实非实谱能力缺口。完整日志、原始 requests/replies、XML、源码/二进制/资源指纹永久保存在 `Docs/Evidence/ComplexMatrixEigen-Before-3a6574c*`。后续结果不得覆盖或改写这些原件。
