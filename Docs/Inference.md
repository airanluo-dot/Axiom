# 统计推断、边界与独立参考

## 复现

[原始记录](Evidence/Inference-Build62-Before.zip) 对应冻结的 Build 62 CLI 和 MCP，
关联提交 `7e947ee76a4c3438fe83a342f73c906e24399b3c`，源码指纹
`d0bc537c3071cc3117237b1787440c1f35fe94f82d345f6ca532368c94bb15cd`。
检查器的独立开发树基于 `8e197686feac64e9fc3d74523163e97cfe5902cf`，
两个提交间的推断源码相同。归档保留 76 个真实探测请求、104 个固定检查
的输入、误差上限、预期、原始收发文本、二进制及资源哈希。

原始两接口均为 **28/104**，无传输或检查器异常。16 项仅缺少新要求的
结构化左右尾字段，另外 60 项涉及数值、边界、末位舍入或拒绝条件。
这些对照只针对旧二进制。

| 原始输入 | 原始行为 | 核对标准 |
| --- | --- | --- |
| 已知总体标准差 1，数据 `[1e200,3,-1e200]` | 均值 0，双尾概率 1 | 均值 1，z 为 √3 |
| `[1e16,1e16,1e16+2]`，原假设均值 1e16 | t 为 0 | 均值与原假设相差 2/3，标准误 2/3，t 为 1 |
| 两组 n=2、样本标准差同为最小正次正规数 | Welch 自由度 0.5 | 自由度 2 |
| t 为 4.6×10¹⁶¹，自由度 2 | 双尾概率为零 | 应舍入为最小正次正规数 |
| Wilson 区间，0/5 或 5/5 | 下限略大于 0 或上限略小于 1 | 对应端点恰为 0 或 1 |
| 两组 4/5、1/2，原假设差为 1 的前一个浮点数 | 交换两组并反转假设差后，统计量绝对值变化 | 统计量仅改变符号，标准误一致 |
| Pearson 拟合优度，观测值 `[1e200,3e200]`，期望值各 2e200 | 平方中间值上溢 | 统计量约 1e200，可表示 |
| z 为 38.49，双侧图示 | 拒绝合法的 p 值 | 每侧单独舍入为 0，联合概率舍入为最小正次正规数 |

## 共享计算

- `MeanTestSample` 支持原始数据、摘要和混合的独立双样本。复用
  `ListStatistics` 的 GMP 有理数矩，保留输入 binary64 的真实数值。
  配对观测先作精确差。均值、标准误、带符号统计量和 Welch 自由度分别投影，
  避免用已经舍入的均值与原假设比较。合并方差只在显式指定时使用。
- 单样本 t 检验拒绝零方差。独立双样本允许一组为常数，两组方差都为零时
  拒绝。双侧置信区间保持双侧，即使检验仅指定一个方向。自由度 1 和 2
  的 Student t 临界值采用解析表达式。其余临界值调用共享分布的分位数。
  给定临界值后，用 GMP 整数平方根余数包围半径，分别检查两个端点的舍入。
  无法分辨的区间返回明确错误。检验使用的连续分布和近似统计模型仍有自身的
  数值精度和样本适用条件。
- 单比例的方差在平方根前保留为有理数。Wilson 下限利用两个根的乘积求得，
  并保留全失败和全成功的精确端点。独立双比例使用受约束二项似然；
  先检查单侧边界导数，再在内部用精确有理式判定导数符号。
  每 32 次细分核对方差上下界给出的标准误和统计量舍入，最多 256 次。
  置信区间继续使用 Newcombe 混合 Wilson 法。
- Pearson 检验先在有理数域计算边际和、期望频数和非负分量。
  在共同的 2⁻¹¹⁵² 网格上分别累计下界和余数上界，避免不同期望分母不断相乘。
  两端不能确定同一个有限结果时报告错误。拟合优度仅接受正总量，
  总量匹配的原相对容差 10⁻⁹ 不再被固定的绝对容差掩盖。
- `statistics`、`statistics.diagram` 和表达式使用同一检验结果。
  新结果包含 `leftPValue` 和 `rightPValue`，旧文档缺少这两个可选字段仍可解码。
  图示用原始统计量重新计算联合概率，单独尾部舍入后不能相加还原联合概率时给出警告。
  卡方只允许右尾。互相矛盾的原假设、置信水平、总体标准差或合并方差选项会报错。

## 数学库与测试

[InferenceTails.cpp](../Sources/CNativeMath/InferenceTails.cpp) 直接调用已有
FLINT 3.6.0 的 `arb_hypgeom_beta_lower`、`arb_hypgeom_gamma_lower` 和
`arb_hypgeom_gamma_upper`，用 MPFR 4.2.2 将区间向外投影。依赖来源、
哈希和许可见 [原锁文件](../ThirdParty/native-math.lock.json)。
Student t 输入自由度限制在 1 到 2⁶⁴。卡方原生补充路径限制在 1 到
1024 个自由度，更大的表格沿用已有分布核。首次无此限制的探测中，
自由度 10000 的下尾计算耗时约 8.65 秒，后续更大输入触发 30 秒的开发探测超时。
现有预算将显式原生调用的工作精度限制在 128 到 4096 位。
Swift 在进入和离开原生调用时检查取消，已经进入的单次同步计算不能中途抢占。

[独立验证记录](Evidence/Inference-NativeChecks.zip) 属于 Linux x86_64 下的独立模块检查。
GCC 14.2 与 Clang 17 各通过 59 个固定原生参考、11 个错误或资源边界、
59 个并发调用，并核对了实际加载的 FLINT 和 MPFR 位置及调用前后的 MPFR
状态。独立 Swift 数值检查通过 35 项 XCTest，直接调用共享 AutomationService
的 104/104 项检查通过。正式 SwiftPM、实际更新后
CLI/MCP、Apple Silicon 和界面验收由相应集成提交另行记录。

[固定集](ValidationCases/Inference.json) 中每个请求标有原始需求 ID。
INFER-001 至 008 涵盖单、双样本均值与比例检验及两类卡方检验，
009 对照图示的两个尾部、视窗和 SVG，010 至 019 检查成员值、区间端点与估计值。
[生成器](../script/generate_inference_reference.py) 使用 Python Fraction 和
mpmath 1.3.0，分别在 420 和 540 位工作精度下核对参考结果。
一般 t 临界值在 90 位下对独立不完全 beta 函数二分 175 次。
概率以独立确认的公开统计量和自由度为参数。
原生概率、分数、估计值、自由度和标准误均逐位核对；
普通正态尾部相对容差 2×10⁻¹⁴，t 区间端点 5×10⁻¹²，其他端点 3×10⁻¹⁴。
所有零值、非零次正规数及 Wilson 的精确端点均严格核对。
参考生成器只用于开发，产品不依赖 Python。

```sh
python3 script/build_native_math.py --check
python3 script/verify_swiftmath.py
python3 script/test_native_math.py
python3 script/test_inference_native.py
swift test --filter 'Inference|TwoProportion|StatisticalSummaryInput|NormalTail'
swift build --product axiom
swift build --product axiom-mcp
python3 script/test_inference_reference.py
```

macOS 27 的 Swift 测试使用 `python3 script/native_swift_test.py` 加相同参数。
完整 UI 和所有 358 项验收要求不变。
