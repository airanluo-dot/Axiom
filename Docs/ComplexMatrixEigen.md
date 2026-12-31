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
