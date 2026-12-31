# 均匀分布有限范围与最终投影

本模块接续已有公开 uniformdist 能力，不重写其它分布。全部 358 项最终验收仍待完成；本分支不改版本、覆盖门槛或发布政策，不启动 Mac。

## 原始源码边界与实际基线

基准为 Student t 修复已闭环的严格分支提交 `fc8cf9b8e6a5e901f47ccad6e374c5a90974f927`，实际版本仍为 Build 72。四个 Student t 产品修复完整保留；不冒称主线程后续 Build 76 已在本轮运行。

`Distribution.validate()` 和 `MathDistribution.init(family: .uniform, ...)` 原先都要求有限有序端点之外还要 `(maximum-minimum).isFinite`。因此 [-1e308,1e308] 的原行为先受到这个 guard 限制，不能根据公式片段就宣称实际返回 0。

原 CDF、PDF、survival 和区间概率先做 Double 差再除法；quantile 已用凸组合避免直接计算宽度，但每个乘积仍先投影。固定输入包括普通范围 a=-2^-53,b=1，以及 ±leastNonzeroMagnitude 的 1/4、3/4 分位数。这些是独立数学期望，实际失败必须由下述原生机器码 helpers 和 XCTest 记录，基线提交不改 Sources。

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

独立收集器严格要求 32 个唯一 XCTest 身份、111 请求/协议以及原 78 个 Student 区间控制，保留实际 sourceCommit、源码指纹、helper SHA、原 XML 与完整日志。任何失败仍令整体失败。原件目录为 `artifacts/uniform-range/`，before 与 after 已分别永久保存到下述 Evidence 目录。原始失败和后续通过各自绑定实际源码，不能跨提交混用。

## 修复边界

只有真实 before 定位后才修改产品。候选优先复用既有 GMP Rational 与 MPFR 有界投影，对完整线性式/比值最后一次舍入；不新写大数、不改全局精度、不引入 Python 运行时。若移除中间宽度限制，必须同时验证全部可达 uniform 操作：PDF、CDF、survival、区间、quantile、random 和 summary。真正无法表示的最终密度/矩仍按原错误或 omission 合同报告，不静默输出 NaN、无穷或错误零。

Student t 原 c6 整体失败及 e73 仅 ABI 续查证据不受本任务改动。Mac / Apple Silicon、完整组合和最终产品验收仍由主线程后续统一。

## 首轮实际基线：498b636d

[run53003807082](https://github.com/airanluo-dot/Axiom/actions/runs/53003807082)，job `164116346292`，真实源码 `498b636deb0ba3f903e3bda4aa25e59756c70302`，FP `589ea200d95c4559690beb7e72808ac8072b2dbaeabd2732424834406d58ceb3`。helpers 实际 Build 72，产品与 fc8 完全相同。

- 依赖检查、独立参考自检和两个 helpers 构建成功。原 XML 有 32 个唯一方法，25 通过、7 失败、0 error/skip；原 24 个控制均通过。
- CLI/MCP 各完整执行 111 请求，原检查器各 53/111 通过，verificationIssues 为空；原 Student t 区间控制每接口 78/78 通过。
- wide 端点首先被参数 guard 拒绝，真实没有得到概率 0。普通 a=-2^-53,b=1 的 PDF / 右侧区间返回 1，而独立最终结果为 nextDown(1)；CDF 返回 2^-53 而应为其 nextDown。
- ±leastNonzeroMagnitude 的 1/4、3/4 分位数分别返回 −least、+least，而完整仿射式应最终舍入为 −0、+0。相同中间舍入影响固定种子样本，近最大值分位数也有真实误差。
- 不能把全部 58 条原检查失败都称为产品缺陷：其中 3 条来自本次新参考对 summary 范围合同的误解。既有 `StatisticalRounding.optional` 先按原始精确幅值比较最小/最大有限范围；真实标准差小于 least 时应 omission 加诊断，即便最近 IEEE 值恰好是 least，也不放开该既有合同。新单测后半段的相同 tiny-SD 期望也须更正；不改变产品 summary 算法。
- `wide-summary/variance` 的原检查仅匹配 domain_error，因此错误地接受了分布构造阶段的同码拒绝。后续将加强为字段本身的真实诊断，不把它当作方差操作已经执行。

原件在 `Docs/Evidence/UniformRange-Before/`。原 collector ZIP 为 72,286 字节，SHA256 `7bb6cd9d4e452fa28e9331b3fcb60abf3f6a5817045bf89e14d820f365a1488b`，14 成员全核验。原 decoded job log 的 UTF-8 bytes/SHA 为 457,775 / `893f6b78b86950b1c89e1daa0615ba7f856487825b2b45227ad0851ae370893b`。官方外层 ZIP 仅保存 metadata，没有冒称已重新下载核验。

48 个原输入保持不变；原数值失败、原范围参考错误与后续纠正分别留档，不覆盖首轮 53/111 和 7 个失败方法。

## 已实际验证的最小产品修改

已先保存真实 before，候选只改三个产品文件：

- `Distributions.swift`：uniform 校验保留有限且有序端点，去除中间宽度必须装入 Double 的额外限制；PDF/CDF/survival/区间/quantile 转发专用完整有理式。sample 复用同一已构建 measure，保留 SimulationRandom 的原种子和开区间网格。
- `UniformMeasure.swift`：使用既有 GMP Rational 保留实际 binary64 端点、差、比值和仿射式，最后调用原 MPFR binary64 投影。概率的真实最终下溢可为 0；quantile 的最终负零保持，p=1 保留原最大端点的零符号。最终密度范围仍由原 public pdf 检查；不把非有限密度塞入结果。
- `StatisticalValues.swift`：仅同步删除 uniform 的中间宽度 guard，原有限参数、顺序、精确输入投影保护和 Codable 验证继续保留。

原 `StatisticalRounding`、summary 公式、其它分布和 Student t 桥接源码不改。新增参考只修正已确认的 optional-summary 范围合同，并加强字段错误诊断；原 48 组输入、7 处真实失败的其它断言、0 ULP 数值标准不改。新 tiny-SD 断言从本次误写的 nearest-least 改成原合同规定的 nil 加标准差范围诊断，原错误测试仍在 before 历史/原件中。

此阶段已在下述实际 Linux run 完成 Swift 编译与 32 方法、111/协议及 Student78/协议完整运行。没有运行新的 Mac，也没有改全局精度、GMP/MPFR 依赖或任何发布门槛。

## 实际修复结果：bf166b1

[run53005182531](https://github.com/airanluo-dot/Axiom/actions/runs/53005182531)，[job164120956163](https://github.com/airanluo-dot/Axiom/actions/runs/53005182531/job/164120956163)，真实源码 `bf166b170f17cbf2931c11362bd3b3ccfa19d281`，干净工作区 FP `23d87a7c076daab7cff90f749e0a72fc210eec981454e60882d94dfce2a90a0a`。Ubuntu / x86_64，固定 Swift 6.2.0 镜像；两个 helpers 真实版本仍为 Build 72。整体 job 为 success。

| 原始检查 | 修复后实际结果 |
| --- | --- |
| 原生数学依赖检查、SwiftMath 校验 | 均通过 |
| XCTest 原 XML | 32 个唯一方法，32 通过，0 failure/error/skip；其中新 8 项、原控制 24 项 |
| Uniform 固定 48 输入展开 111 请求 | CLI 111/111，MCP 111/111，完整执行、verificationIssues 为空 |
| 原 Student t 区间 78 请求 | CLI 78/78，MCP 78/78 |
| filtered Swift Testing XML | 0 项；未额外计入通过数 |

两端点 [-1e308,1e308] 的右半区间实际返回 0.5；原普通差值 CDF 返回正确的 `0x1.fffffffffffffp-54`。subnormal 1/4 分位数在两个接口的原始 JSON 中均保留 `-0.0`，IEEE bits 为 `0x8000000000000000`；3/4 为正零。真实密度溢出与原矩字段 omission 合同继续通过固定控制。未把近似密度当区间积分，也未更改其它分布的数值容差。

实际 helpers SHA256：

- axiom：`64d5c74a986f02a27d4745862bd28742844c564d01e123061aa6135055b2de0c`
- axiom-mcp：`6da48e5d52cae6891dfd4f4a6398395cd79ff6e5e3a9baba69a0818c67b330ae`

原件在 [UniformRange-After-BF/Readback.json](Evidence/UniformRange-After-BF/Readback.json)。`Evidence.zip` 保存完整 ReferenceResults / StudentResults（含实际 stdin、stdout、stderr、退出状态）、原 XML、构建与检查日志。collector ZIP 为 74,009 字节，SHA256 `15930a70274c9bf5705ae8f6d11ec5ca225becb0818bf43403151c0a252a1e48`；从实际 job log 的连续 base64 帧恢复，14/14 成员原 bytes/SHA 独立核对。完整 decoded job log 的 UTF-8 bytes/SHA 为 445,914 / `1829cc172164523f1d0e861c89174311ffaa3d95ec542846ae6c50a9692c6447`，无损保存为 `Job.log.gz`。官方外层 upload-artifact ZIP 18345079872 仅保存 API metadata，未声称已下载并独立核验该外层包。

48 个原输入与 before 逐项相同。新参考/单测的 optional-summary 合同纠正和 variance 错误来源加强已在上节逐项说明；原 53/111 与 7 个失败方法从未覆盖，也没有用修订检查器重新计算 before 成绩。

## 主线程集成与尚未执行

[IntegrationManifest.json](Evidence/UniformRange-After-BF/IntegrationManifest.json) 列出三个产品文件的基准/修复 blob、新测试和脚本。合入时保留主线程已添加的 Student checker 顶层计数字段及其它并行成果，只应用本次 uniform 增量。

在 `script/run_reference_checks.py` 的唯一 suite 清单中登记 `test_uniform_range_reference.py` 一次，保留所有原 suite。默认回执为 `artifacts/uniform-range/ReferenceResults.json`，每接口期望 111；检查器已经提供由真实 protocol 状态导出的 `cliPassed` / `mcpPassed`，仍要求全部执行与无 verificationIssues，不能只读计数字段。

```sh
# 统一 debug / release / 移动后 helpers，分别保存对应来源的新回执
python3 script/test_uniform_range_reference.py
python3 script/test_uniform_range_reference.py --binary-dir .build/release --output artifacts/uniform-range/ReleaseResults.json
python3 script/test_uniform_range_reference.py --binary-dir /actual/relocated/helpers --output artifacts/uniform-range/RelocatedResults.json
```

上述 release / relocation 命令是后续验证入口，本次 focused job 只运行 debug helpers。Mac / Apple Silicon / macOS 27 / Xcode 27、完整组合、离线移动后调用与全部 358 项最终验收仍待主线程实际运行；本次不发布、不改版本、不改覆盖状态。
