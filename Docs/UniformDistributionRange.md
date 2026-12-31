# 均匀分布有限范围与最终投影

本模块接续已有公开 uniformdist 能力，不重写其它分布。全部 358 项最终验收仍待完成；本分支不改版本、覆盖门槛或发布政策，不启动 Mac。

## 已确认的源码边界；实际基线待执行

基准为 Student t 修复已闭环的严格分支提交 `fc8cf9b8e6a5e901f47ccad6e374c5a90974f927`，实际版本仍为 Build 72。四个 Student t 产品修复完整保留；不冒称主线程后续 Build 76 已在本轮运行。

`Distribution.validate()` 和 `MathDistribution.init(family: .uniform, ...)` 都要求有限有序端点之外还要 `(maximum-minimum).isFinite`。因此 [-1e308,1e308] 的当前行为先受到这个 guard 限制，不能根据公式片段就宣称实际返回 0。

CDF、PDF、survival 和区间概率仍先做 Double 差再除法；quantile 已用凸组合避免直接计算宽度，但每个乘积仍先投影。固定输入包括普通范围 a=-2^-53,b=1，以及 ±leastNonzeroMagnitude 的 1/4、3/4 分位数。这些是独立数学期望，实际失败必须由下述原生机器码 helpers 和 XCTest 记录，基线提交不改 Sources。

[Desmos 官方分布说明](https://help.desmos.com/hc/en-us/articles/360022401451-Probability-Distributions)公开列出均匀分布的最小/最大参数、PDF、单界/区间 CDF、分位数、矩和随机采样。本任务没有运行或复制其计算引擎；极端范围期望来自均匀分布的标准闭式与原始 binary64 输入，不声称是 Desmos 在线服务的实际极端输出。

## 固定输入与独立参考

- `Docs/ValidationCases/UniformDistributionRange.json` 固定 48 组输入，展开 111 个请求/协议。包含宽度中间溢出、普通差值提前舍入、subnormal 分位数、真实最终下溢/溢出、端点/反向/参数错误、随机采样和全部矩字段。
- Python Fraction 精确保留每个 binary64 输入，使用分布闭式算完整有理表达式，最后一次 nearest-even 投影。标准差从完整方差在 Decimal 1400/1800 位分别开方并核对最终投影相同。数值检查 ULP 容差为 0。
- 固定种子的结构化 sample 用既有 SimulationRandom 的开区间网格及独立 Fraction 仿射结果逐项比较。表达式 random 使用其原有种子派生机制，验证真实数量、有限支撑和同种子 CLI/MCP 一致，不把它与结构化 seed 的不同入口强行当作同一随机流。
- summary 明确保留实际有限字段、不可表示字段的 omission 与诊断；表达式单个不可表示矩继续要求 domain_error。CDF/survival 的无穷端点、NaN、PDF 支撑和种子原流另由 8 个新 XCTest 固定；原 24 个矩/密度/Student 区间和尾部方法保留。
- JSON 数字 token -0 在检查器中保留符号；不能由 Python 的整数解析把真实负零变成正零再作结论。

## 真实执行入口

```sh
python3 script/build_native_math.py --check
python3 script/verify_swiftmath.py
python3 script/test_uniform_range_reference.py --check-reference
swift build --jobs 2 --product axiom
swift build --jobs 2 --product axiom-mcp
swift test --parallel --jobs 2 --filter 'UniformDistributionRangeTests|DistributionMomentScalingTests|DistributionSummaryCancellationTests|DistributionDensityScalingTests|StudentIntervalProbabilityTests|DistributionTailTests' --xunit-output artifacts/uniform-range/Tests.xml
python3 script/test_uniform_range_reference.py
python3 script/test_student_interval_reference.py --output artifacts/uniform-range/StudentResults.json
```

Focused Linux 使用仓库已有 Swift 6.2.0 固定镜像、原依赖锁与两项依赖检查。CLI/MCP 各自执行；原 stdin/stdout/stderr/exit/timeout 先保存后解析，不能因一个接口失败抹去另一个，也不能把未执行项计作数学失败。原 180 秒单批预算不变。

独立收集器严格要求 32 个唯一 XCTest 身份、111 请求/协议以及原 78 个 Student 区间控制，保留实际 sourceCommit、源码指纹、helper SHA、原 XML 与完整日志。任何失败仍令整体失败。原件目录为 `artifacts/uniform-range/`，后续分别永久保存 before 与 after；当前尚无实际本轮结果。

## 修复边界

只有真实 before 定位后才修改产品。候选优先复用既有 GMP Rational 与 MPFR 有界投影，对完整线性式/比值最后一次舍入；不新写大数、不改全局精度、不引入 Python 运行时。若移除中间宽度限制，必须同时验证全部可达 uniform 操作：PDF、CDF、survival、区间、quantile、random 和 summary。真正无法表示的最终密度/矩仍按原错误或 omission 合同报告，不静默输出 NaN、无穷或错误零。

Student t 原 c6 整体失败及 e73 仅 ABI 续查证据不受本任务改动。Mac / Apple Silicon、完整组合和最终产品验收仍由主线程后续统一。
