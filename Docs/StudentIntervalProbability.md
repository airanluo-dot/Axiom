# Student t 区间概率

本模块接续 DIST-002 / DIST-010 的有限区间概率缺口。全部 358 项最终验收仍待完成，本分支不发布、不修改版本或原覆盖门槛。

## 原始源码与待复现输入

基准为严格分支 `2806df84f4e310ca1812f36e0b350550067ad2f0`。
`Distributions.swift` 的 Git blob 为 `cd6fc0a29c9ea77d4885a70367f4850208184ff3`。
现有 Student t 区间通过两次已投影的 CDF / survival 相减；中心窄区间可能丢失真实非零质量。
例如 `tdist(1).cdf(0,2^-80)` 的独立闭式是 `atan(2^-80)/pi`。
`tdist(2).cdf(0,2^-80)` 的独立闭式是 `2^-80/(2*sqrt(2+2^-160))`。
两者都为正且可由 binary64 表示。这里的源码推断不是实际 helper 运行结果，真实失败须由本分支首轮 CI 保存。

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

原始 XCTest XML、完整协议回执、源码指纹、实际版本及二进制 SHA256、构建/测试日志均保留于 `artifacts/student-interval/`。收集器不覆盖失败状态，也不将基线失败改为通过。当前候选尚未执行，后续基线与修复结果须分别记载其真实源码和 run。

本地执行环境不可用；没有运行本地 Swift、没有启动 Mac。本模块原生编译/行为以及全库组合需由主线程后续统一验证。
