# Student t 与卡方分布的分位数

## 旧二进制上的失效

[原始证据](Evidence/InferenceQuantiles-Build62-Before.zip) 保留 Build 62 的
实际 CLI 与 MCP 命令、收发文本、参数、期望、输入文件和二进制哈希。
冻结二进制关联 `7e947ee76a4c3438fe83a342f73c906e24399b3c`，源码指纹
`d0bc537c3071cc3117237b1787440c1f35fe94f82d345f6ca532368c94bb15cd`。
[固定检查](ValidationCases/InferenceQuantiles.json) 涵盖 DIST-002、DIST-003、
DIST-011 与 INFER-003、INFER-004、INFER-016 相关的分位数边界。旧接口均为
**9/82**。检查要求一般数值和带符号下溢逐位一致，部分差异只涉及末位。

| 分布及概率 | 旧结果 | 独立参考 |
| --- | --- | --- |
| t(1)，1 的前一个 binary64 值 | 1.911387046407552×10¹⁵ | 2.8670805696113295×10¹⁵ |
| t(2)，1 的前一个 binary64 值 | 54794158.00594589 | 67108863.999999985 |
| t(2)，0.5 的后一个 binary64 值 | 1.1102230246250934×10⁻¹⁶ | 3.1401849173675503×10⁻¹⁶ |
| χ²(2)，1 的前一个 binary64 值 | 72.66267092313586 | 73.4736011393542 |

普通二分拿已舍入的 CDF 和目标概率比较。同一 CDF 值可能覆盖多个坐标，
在尾部和中位数附近尤其明显。直接提高迭代上限无法恢复这些信息。

## 实现和范围

- `Distributions.swift` 中标准及带位置、尺度的 Student t 与卡方分布调用
  `InferenceQuantiles.swift`。正态分布、一般 gamma、密度和原有概率区间实现保持原样。
- 自由度为 1 或 2 时，使用柯西分位数、二自由度 t 的代数逆、标准正态平方或
  指数逆的解析恒等式。已有 FLINT/Arb 的 `arb_cot_pi`、`arb_hypgeom_erfinv` 和
  `arb_log1p` 保留尾部信息，仿射转换在最终投影前完成。
- 其余参数按有限 binary64 的数值顺序二分，最多 64 步。每步前后检查取消。
  在 t 自由度不超过 2⁶⁴、卡方自由度不超过 1024 的范围内，
  `axiom_inference_quantile_order` 用原生不完全 beta 或 gamma 球比较目标和
  给定坐标的实际概率。每次比较的精度从 128 到 4096 位。剩余两个相邻值
  通过其精确中点决定最近舍入，真正的中点相等选择偶数有效尾位。
  比较无法分辨或分位数超过有限坐标范围时返回错误。
- 超出上述自由度预算时，继续使用原有通用分布核，在上半区直接比较生存概率，
  返回达到阈值的浮点坐标。这一分支没有逐位舍入保证。当前实现也没有对大规模
  重复抽样的吞吐量或 Mac 图形交互帧率作出承诺。
- 自由度 1024 的卡方低分位数暴露了大参数时下不完全 gamma 展开的性能问题。
  最初压力探测 60 秒超时。现在 gamma 的自变量至少为 1 时在 Arb 球内从
  正则上不完全 gamma 求补，保留必要精度。重复同批 77 个压力输入已执行完毕，
  包括原超时点。原日志、补充实验、变更后的运行记录都在验证归档中。

## 独立验证

[测试生成器](../script/generate_inference_quantile_reference.py) 只在开发时使用
mpmath 1.3.0。解析式分别按 420 和 540 位计算，其余分位数在 120 和 160 位
按对数坐标二分 210 步。两次得到的 binary64 期望逐位一致。
[可执行验证器](../script/test_inference_quantile_reference.py) 保留 JSON `-0` 的符号，
独立检查 MCP 结构化输出、文本和 CLI 回复。

[独立模块记录](Evidence/InferenceQuantiles-Checks.zip) 记录 Linux x86_64 的
GCC 14.2、Clang 17 两次独立原生验证。各通过 67 个解析值或中点夹逼用例、
15 个非法输入和资源边界、67 个并发用例。原推断概率的 59 个参考、
11 个边界和 59 个并发用例继续通过。直接调用实际 AutomationService 时，
82 个新用例及此前 104 个推断用例均通过。Swift 6 独立同步数值 XCTest
为 38 项通过。完整 SwiftPM、更新后的真实 CLI/MCP 和 Apple Silicon 需在
集成提交上单列结果，以上模块运行不计入原生 UI 或产品验收。

```sh
python3 script/test_native_math.py
python3 script/test_inference_native.py
python3 script/test_inference_quantile_native.py
swift test --filter 'InferenceQuantile|SummaryInference|NormalTail|NumericalBoundary'
swift build --product axiom
swift build --product axiom-mcp
python3 script/test_inference_reference.py
python3 script/test_inference_quantile_reference.py
```

原生 Mac 测试使用 `python3 script/native_swift_test.py` 加相同参数。
