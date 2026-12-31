# Gaussian determinant 原始结果复核

本记录只读取现有证据，没有新建 CI、运行产品、调用编译器或改变产品实现、夹具和发布门槛。

原件来自提交 `38412fcf023bfb35cf943b929434e71703730f37` 的 `Docs/Evidence/Cloud-GaussianDeterminant68.zip`。独立核验为 **112,985 字节**，SHA256 `f9efd6e73e5e4699712923f6a7ba1895d54d91c1e3eb1bf56296d93c0a37687c`。17 个成员的原字节数和 SHA256 全部匹配来源清单。这里的 `OriginalEvidence.zip` 复用同一 Git blob `f88d1ab1d4469328ca103f9be56de6f25eba0353`。

## 行列式 before 与 after

原 before 回执为源码 `95e092cd962ea1777644065ae6b757585a9f93f7`、指纹 `ec67957208c4b69d353107cf9dfbc976534df504fc50b09eea3f446f3deae209`，CLI/MCP 各 **3/27**，每个接口有 24 个原失败。

after 回执为 `5cbb7d3a7f6a510e6425cba36ab3851478cffd45` 上的工作区候选，指纹 `c47079a9bddb1361d88c4a6e7cb0f39ffff0d5b5cc0d31501f2f9f11d606b424`，CLI/MCP 各 **27/27**，verificationIssues 为空。原工作区修改清单保存在联合复核回执；不能把它写成 clean 38412fc 或严格整合源码的新执行。

两个原 JSON 的 `cases` 数组片段 **20,729 个字符逐字相同**，SHA256 均为 `0b56ed87c49c69c2c9ecaa19d0e57440009a7be37a2594813c6970e1e613cf09`；checker SHA256 均为 `aecbf9cafe8c84a89dcdb9f5fb27d923bafea33a5e16b26ee60502babf1843c4`。这只证明这 27 项协议夹具未变，不代表本轮所有新增测试从未修正。

最终原 XML 实际包含 **31 个唯一 XCTest 方法**，零 failure/error/skipped。原 ABI 回执实际列出 **20 条检查**，报告 Linux x86_64、FLINT 3.6.0、调用符号 `gr_mat_det_fflu`，加载的 `libflint.so.24.0.0` SHA256 为 `093869a383d58da930454b2172841ac3501fbe5abc16c1637fce753577e333ec`。这些是原 Linux 执行记录，不是 Darwin 或原生 UI 结果。

## 必须保留的两次新增夹具修正

1. **3×3 并发用例的手算期望修正。** 原 `gaussian-pre.xml.orig` 为 12 个方法中 1 个失败。完整日志保留该方法的 24 次并发断言：实际 `-4i`，原误期望 `-1-3i`。输入矩阵为 `[[1,i,2],[0,1,i],[i,1,0]]`，按第一行展开为 `-i-i-2i=-4i`。因此修正的是新测试的错误期望，不能把这份首轮失败隐去或说原夹具未改。
2. **8192-bit 大小探针修正。** 原 `first-size-control.log` 保留 `excess-bits` 预期 status 3、实际 status 0 的失败。本次用现有 V8 BigInt 独立核算，`10^2466` 恰有 8192 bits，并未越过原界限。新控制使用 `2^8192−1`（8192 bits，成功）和 `2^8192`（8193 bits，资源限制），明确覆盖原界限两侧，没有放宽产品限制。

## 与 inverse 基线分开

归档还含另一任务的原 inverse 失败：30 个方法中 10 个失败，CLI/MCP 各 7/32。它对应独立原源码指纹 `7b764560c81c99ecf0cc67db524f7800af6798f702763b74c6f42ff08e9b9041`。这些失败被原样保存，不能由 determinant 成果推断 inverse 已完成。

[Readback.json](Evidence/GaussianDeterminant68-Readback/Readback.json) 包含全部 17 成员清单、原来源、按 XML 元素统计的结果、ABI 列表、二进制身份、逐字夹具比较和工作区边界。关键原始日志、before/after JSON 与 XML 可直接在同目录读取；其余原件完整保留在原 ZIP 中。

读取使用既有 MIT fflate 0.8.2、js-sha256 0.11.1、sax-js 1.4.1，在工具 V8 中解包、校验及严格解析。没有将这些读取工具接入产品，也没有重算完整已提交源码集的指纹。原生运行另行记录。358 项和实体 Mac 体验保留作参考，Beta 1 使用[试用发布规则](ReleaseValidation.md)。
