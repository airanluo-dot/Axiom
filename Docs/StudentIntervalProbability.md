# Student t 区间概率

## 集成验证

[Build 76 原始复现](Evidence/StudentInterval76/Readback.json)在同一份冻结输入上
记录 39 组参数及每组两条调用路径。两个 Linux 构建中 CLI 和 MCP 均完整处理 78 次请求，
分别通过 20 次，58 次与高精度参考不符。原始失败的覆盖范围请以该 JSON 为准。

集成后的接口脚本同时保留分阶段计数和完整结果。对未完成的协议，顶层通过数为 null。
`script/run_reference_checks.py`、优化构建和移动后的助手都运行这组不改变容差的参考。
验收记录与 [Beta 1 试用政策](ReleaseValidation.md)分别维护。

## 上游实现记录

本模块接续 DIST-002 / DIST-010 的有限区间概率缺口。全部 358 项最终验收仍待完成，本分支不发布、不修改版本或原覆盖门槛。

## 原始源码与最初待复现输入

基准为严格分支 `2806df84f4e310ca1812f36e0b350550067ad2f0`。
`Distributions.swift` 的 Git blob 为 `cd6fc0a29c9ea77d4885a70367f4850208184ff3`。
现有 Student t 区间通过两次已投影的 CDF / survival 相减；中心窄区间可能丢失真实非零质量。
例如 `tdist(1).cdf(0,2^-80)` 的独立闭式是 `atan(2^-80)/pi`。
`tdist(2).cdf(0,2^-80)` 的独立闭式是 `2^-80/(2*sqrt(2+2^-160))`。
两者都为正且可由 binary64 表示。这些是最初的源码推断；后文分别保存首轮真实失败、修复后共享结果和独立 ABI 接续结果。

## 冻结输入和独立参考

`Docs/ValidationCases/StudentIntervalProbability.json` 固定 39 组输入，每组同时通过结构化 distribution 操作和公开表达式调用，合计每接口 78 请求。
输入覆盖 df=1、2 的中心/镜像/跨零、相邻非中心端点、平移与缩放、有限中间溢出、subnormal 与最终 underflow、完整有限范围；另有 df=3、5 和参数/反向/等端点控制。
7 个新的 XCTest 保留真实空区间、NaN、无限端点与正负零语义；原 14 个尾部/正态区间/native inference 方法不变。

独立参考只用于测试：整数自由度 Student t 密度经 `x=sqrt(nu)*tan(theta)` 换元，区间等于有限次余弦幂积分的差。脚本在 Decimal 1200 位及 1600 位分别求值，核对最终 nearest binary64 一致；不使用产品 CDF、密度近似或把参考答案传回请求。CLI/MCP 对照要求精确 binary64 相同，ULP 容差为 0。

## 实际验证入口

```sh
python3 script/build_native_math.py --check
python3 script/verify_swiftmath.py
python3 script/test_student_interval_reference.py --check-reference
swift build --jobs 2 --product axiom
swift build --jobs 2 --product axiom-mcp
swift test --parallel --jobs 2 --filter 'StudentIntervalProbabilityTests|DistributionTailTests|NormalIntervalAccuracyTests|NativeInferenceTailTests|NativeInferenceCancellationTests' --xunit-output artifacts/student-interval/Tests.xml
python3 script/test_student_interval_reference.py
python3 script/test_inference_reference.py --output artifacts/student-interval/InferenceResults.json
python3 script/test_normal_interval_reference.py --output artifacts/student-interval/NormalResults.json
```

Focused Linux 工作流使用现有固定 Swift 6.2.0 镜像、依赖锁和检查。每个 helper 批次在解析前保存实际 stdin/stdout/stderr/exit/timeout，CLI 失败后仍独立执行 MCP。超时或不完整批次明确为 incomplete；不把未执行项当数学失败。原 180 秒单批预算不变。

原始 XCTest XML、完整协议回执、源码指纹、实际版本及二进制 SHA256、构建/测试日志均保留于 `artifacts/student-interval/`。收集器不覆盖失败状态，也不将基线失败改为通过。下文基线与修复结果分别记载其真实源码和 run，不用后续工具提交替代原产品结果。

本地执行环境不可用；没有运行本地 Swift、没有启动 Mac。本模块原生编译/行为以及全库组合需由主线程后续统一验证。

## 首轮实际基线：d4baacc8

- 源码：`d4baacc8fba0b5a3472587fc30f03f7fbb179ccc`，FP `858ec1a40cad5a642b4bdf6b870b8bb55f33ef41b07e7f8b0c621d4a1b1030fa`。实际 helpers 为 Build 72；没有把它叫作主线程后续 Build 75。
- [实际 Linux run52998109065](https://github.com/airanluo-dot/Axiom/actions/runs/52998109065)，job `164097179450`，结论 failure。依赖检查、两个 debug helpers 构建及独立参考自校验通过。
- 原 XML 21 个唯一方法，17 通过、4 失败，0 error/skip；7 个新增方法中 4 个失败，原 14 个方法全部通过。
- 两协议均 exit 0、stderr 空，完整执行 78 请求。原检查器各 19/78 通过：58 个数值不符，另 1 个错误码夹具不符。后者是逆序表达式原本已有 `domain_error` 保护，不能记为产品缺陷；仅更正此预期，保留原响应和原夹具历史。
- `tdist(1).cdf(0,2^-80)` 实际返回 0；`tdist(2).cdf(0,2^-80)` 实际返回 `5.551115123125783e-17`。独立 nearest binary64 应分别为 `0x1.45f306dc9c883p-82` 与 `0x1.6a09e667f3bcdp-82`。跨零的两份最小 subnormal 半区间也不能在相加前分别舍入为 0。
- 原 inference 104/104、normal interval 35/35，每个接口都通过。

原件在 `Docs/Evidence/StudentInterval-Before/`：完整分阶段协议/源码/二进制收据、原 XML、构建和测试日志在原 `Evidence.zip` 内，原 decoded job log 以 `Job.log.gz` 保存。逐帧和全部 16 个 ZIP member 的 bytes/SHA256 已独立核验。外层 upload-artifact ZIP 只保存官方 metadata，未下载，不能将内部 collector ZIP 的校验称为外层包校验。

这些是修复前的实际失败，不是修复结果。下一步保持数学期望/普通远尾/空与无穷端点语义，增加既有 FLINT/Arb 的完整区间有界计算，在最终概率上一次投影。

## 有界区间实现

新增 `axiom_student_interval_binary64` / `NativeInferenceTails.studentIntervalProbability`，并只从 `Distribution.probability` 的两种 Student t 枚举调用。原单点 CDF、survival、inference probability 与 quantile 的函数体不变。

- 端点、location 和 scale 先作为精确 binary64 输入放入 Arb，再完成仿射变换；中间量不回写 Double。
- 通过现有 FLINT 3.6.0 `arb_hypgeom_beta_lower` 正规化不完全 beta 球求值，近中心保留中心质量，同侧远端使用尾质量差，跨零则相加。最终仅在 outward MPFR 两端投影成同一个 binary64 时成功。
- 复用 beta 积分上界时，极小单尾保留为带半径的球，不设为数学 0。若这个上界不足以决定整个区间的最终舍入，则重算真实 beta 球。最终概率下溢由最终区间证明，正零输出不丢失可表示的非零值。
- 工作精度为 128、256、512、1024、2048、4096 位；全部阶段仍不收敛则返回明确错误与最后位数，不增加无限循环。已有 MPFR flags 的保存/恢复沿用原 RAII，不改变全局默认精度或指数范围。
- 空区间、参数无效、反向区间与非有限端点的原 Swift 入口处理仍保留。原 39 组数学输入不变；仅纠正首轮已证实的逆序表达式错误码夹具。

成熟库的一手来源是固定 [FLINT 3.6.0 beta API 文档](https://github.com/flintlib/flint/blob/v3.6.0/doc/source/arb_hypgeom.rst)、[实数包装](https://github.com/flintlib/flint/blob/v3.6.0/src/arb_hypgeom/wrappers.c) 与[底层不完全 beta](https://github.com/flintlib/flint/blob/v3.6.0/src/acb_hypgeom/beta_lower.c)。本任务只调用已有固定依赖，没有新增库或替换共享缓存；原已运行的 FLINT 多项式模块测试不算作 Arb 模块测试。

候选 focused 流程额外运行 `python3 script/test_student_interval_native.py`：在 artifacts 中编译真实产品 C++ 源，检查动态加载的 FLINT/MPFR 实际路径和 SHA256，使用相同 36 个有限正常输入、17 个 C ABI 边界控制及 36 次并发调用，并核对 MPFR 环境不变。没有向 `.native-math` 写测试产物。实际三阶段结果见下文，保留各自不同的源码、执行范围和结论。

## 实际修复后共享结果：c6b647da；独立 ABI 检查器阻塞

[run52999959451](https://github.com/airanluo-dot/Axiom/actions/runs/52999959451)，job `164103396618`，真实源码 `c6b647da7c874e363a241bd8b4f80d0afe310198`，FP `f6bea9600f21fbf7f2c7055c30e9fe4d7650f27da507ee62925e1d6bc8d0f2fd`。实际 helpers 仍为 Build 72。

- 两个 debug helpers 构建成功；真实 21/21 XCTest 通过，0 fail/error/skip。
- 39 固定输入的 78 请求，每接口均 78/78，完整响应、stderr 空、verificationIssues 为空。原 104 inference 与 35 normal interval 请求也各接口全部通过。
- 总 job 仍为 **failure**。新独立 C ABI 检查器把收据名误写为 `receipt.json`；真实 builder 在第 104 行使用 `BuildReceipt.json`。它在编译前抛 FileNotFoundError，故独立 ABI 编译/调用为 0，不能写成通过。这不否定已经经真实 Swift helpers 调用的新原生函数结果，但独立加载与环境检查仍需完成。
- 原件在 `Docs/Evidence/StudentInterval-After-C6/`，完整原 ZIP、XML、全部 helper 回执、编译/测试日志和原失败 `native.log` 均保留，17 个 member 的 bytes/SHA 已核验。

后续仅修正检查器的确切收据路径，并对四个产品文件保持字节不变，独立运行尚未执行的 C ABI 检查，不因收集器错误重跑已通过的共享产品测试。下一份回执须明确它未执行 Swift/XCTest/CLI/MCP；不能把 c6 成绩改署新的工具源码 SHA。原生 Mac 及完整候选仍待主线程统一。

## 收据修正后的独立 ABI 接续入口

检查器已对照真实 builder 改用 `.native-math/BuildReceipt.json`，并在读取收据前先创建原始回执；加载的 FLINT/MPFR image hash 还须逐一匹配该收据的实际 installed artifact。不能以任意相似文件名静默 fallback。

此次 focused job 只运行此前缺失的直接 C ABI 检查。它强制当前 Sources/Package/Schema/ThirdParty 与 `c6b647da` 一致，输出 `swiftTestsExecuted=false`、`cliMcpExecuted=false`，保留之前共享测试的真实来源；它不重新执行或代签 c6 的 21/78/104/35 成绩。

```sh
python3 script/build_native_math.py --check
python3 script/verify_swiftmath.py
python3 script/test_student_interval_native.py
```

`script/collect_student_interval_evidence.py` 保留完整组件收集入口，`script/collect_student_interval_native_evidence.py` 只用于本次缺失 ABI 的接续证据。主线程的全库组合仍需重新构建并执行原完整门槛。

## 独立 ABI 实际闭环：e73f3897

[run53001132112](https://github.com/airanluo-dot/Axiom/actions/runs/53001132112)，job `164107332125`，结论 **success**。源码 `e73f389758efa830a141d106a7c824bb465fc5a2`，FP `0126e1b70e9d42bafeada975e1838b6dc7f98fcf4b93eae2e0df2f60fc00d016`。Sources tree 与 c6 均为 `dc1fa2668ebd0f3580dd9f03e209bc7991189f83`，Sources / Package / Schema / ThirdParty 差异为空。

- 实际 g++ 13.3.0、`-O2` 编译产品 `InferenceTails.cpp`，在 artifacts 生成测试动态库；没有向共享原生依赖缓存写测试产物。
- 36/36 正常数值、17/17 C ABI 边界、36/36 并发调用全部通过，数值与独立参考 binary64 完全相同。所有非空数值样例实际在 128 位投影确定，空区间无需提升精度。
- `dladdr` 得到实际 FLINT / MPFR 库路径，其 SHA256 逐一匹配原 `BuildReceipt.json`。MPFR 默认精度、指数范围和 flags 前后相同。
- 本轮 **没有运行 Swift、XCTest、CLI 或 MCP**。c6 的共享结果仍属于 c6 / run52999959451；c6 原整体 failure 和 ABI 编译前的收据路径错误继续保留。
- 原件在 `Docs/Evidence/StudentInterval-Native-E73/`。collector ZIP 为 34,096 字节，SHA256 `55a6670dc27087af9f089a0be4f6cb5aab505fbace3a227fa5b9d9ee6d37eed9`；8 个成员逐项核验。decoded job log 的 UTF-8 字节为 147,104，SHA256 `011f31e54148fce1789d018b9313741b12c0ed259d0d7377266826b1f753749e`。
- 官方外层 artifact `18343339016` 的 85,946 字节与 digest 是 API 元数据；未下载该外层 ZIP，不将内部 collector ZIP 校验冒称外层校验。

上述只证明本次固定范围的 Linux 数学与接口路径。既有 FLINT upstream 收据只包含多项式模块，未声称已运行 Arb upstream 全测试；工作精度上限也不等于另有墙钟预算。Mac / ARM64、完整组合与全部 358 项最终验收仍待主线程统一执行。

## 主线程最小整合清单

`Docs/Evidence/StudentInterval-Native-E73/IntegrationManifest.json` 列出相对 strict2806 的四个产品 blob；原 CDF / survival / inference / quantile 路径没有重写。7 个新增 XCTest 方法和原 14 个控制分别计数；89 个直接 C 调用检查不算作 Swift 方法。

在 `script/run_reference_checks.py` 中 `test_normal_interval_reference.py` 后只登记一次 `test_student_interval_reference.py`。默认输出是 `artifacts/student-interval/ReferenceResults.json`，39 输入 × 2 路径 = 78 请求/协议。新正常执行入口仍为：

```sh
python3 script/test_student_interval_reference.py --binary-dir .build/debug --output artifacts/student-interval/ReferenceResults.json
python3 script/test_student_interval_native.py --output artifacts/student-interval/NativeResults.json
```

正式整合时两项须绑定实际完整源码和二进制重新执行；本分支 frozen focused workflow 与收集器保留历史范围，不能代替全库门槛。原 78 条中的唯一错误码夹具更正已明确记录，所有数值期望保持不变。
