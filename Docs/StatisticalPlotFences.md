# 统计图调用与箱线图边界

## 已有实现与剩余路径

本轮核对基准为 8a414ba48964fc77aeb4e322e8bfae75d593cf0a，沿用现有 main 历史和
并行 cloud 的全部几何、音频、原生界面工作。原始要求 PLOT2-017（histogram）、
PLOT2-018（dotplot）、PLOT2-019（boxplot）仍待完整验收。

现有 Sources/AxiomNumerics/StatisticalPlots.swift 已提供三种算法；
TableChartEvaluator 连接实际表格列和保存的 StatisticalChartConfiguration；
DataTableEditor 的 Swift Charts 显示相同数值；StatisticalChartRendering 的 SVG
与 Core Graphics 共用实际场景。原有 8 个数值、3 个表格、5 个共享 SVG 方法继续运行，
原有 Mac PNG/PDF 方法保留。这些实际模块不能因覆盖清单缺少记录而重复重写。

公开 [Data Visualizations](https://help.desmos.com/hc/en-us/articles/360022405991-Data-Visualizations)
与 [Supported Functions](https://help.desmos.com/hc/en-us/articles/212235786-Supported-Functions)
将三种统计图定义为列表表达式。当前源码没有把 histogram/dotplot/boxplot 安装为
共享表达式函数，WorkspacePrimitivePlotter 与 Plot2DView 也没有统计图表达式入口。
表格图表与这一普通二维工作区路径分别追踪；现有表格数值或 SVG 不能冒充该入口完成。

## 独立反例与修复边界

普通有限样本 [0,0,0,0,1+2^-52,1+2^-52,2.5+2^-50] 的 Moore–McCabe
Q1=0、Q3=1+2^-52。最后一个点严格在 Q3+3/2*(Q3-Q1) 之外。当前连续两次
binary64 舍入可能把上界抬到该点，导致离群点和须线同时错误。

偶数半样本还须保留未舍入的四分位数：
[1,1,1,1,1+2^-52,1+2^-52,1+2*2^-52,1+4*2^-52] 的 Q3 是
1+3*2^-53，上界是 1+15*2^-54。将已经舍入的显示 Q3 转成有理数仍会误判。
本次修复仅复用现有 GMP Rational，对实际 binary64 样本的原值、半样本中位数和
围栏作精确比较；显示字段、负零、原始观察值、重复离群点及包含离群点模式保持原契约。
没有新增求解器、数值库或运行时外部进程。

## 验证范围

固定 13 组 hexadecimal binary64 数据，包含正负围栏、偶数半样本、subnormal、
严格边界相邻值、重复离群点、极大范围、单样本及包含离群点模式。
开发参考使用 Python fractions.Fraction 从原始 binary64 值建立精确参考，
并核对预先固定的离群点原始索引。产品运行不依赖 Python。

每组分别调用 statistics、statistics.chart 和实际 SVG export：每接口 39 项操作检查。
SVG 检查真实文件中的箱体、五段须线/端帽/中位线、逐个离群点、坐标和源样本说明，
并保留两个接口各自原始文件。显示坐标的 1e-10 屏幕点比较用于渲染投影，离群点判定
完全使用精确有理比较，没有引入容差。

~~~sh
python3 script/test_statistical_plot_fences_reference.py --binary-dir .build/debug --output artifacts/statistical-plot-fences/ReferenceResults.json
swift test --parallel --filter 'StatisticalPlotTests|TableChartTests|StatisticalChartRenderingTests|BoxPlotFencePrecisionTests|StatisticalFenceRenderingTests'
~~~

## 已执行的原始基线

基线源码 [07dadd59116305d74d848f48eb3fa9e517279e57](https://github.com/airanluo-dot/Axiom/commit/07dadd59116305d74d848f48eb3fa9e517279e57)
只加入固定输入、验证器、回归和独立 Linux 工作流；产品 Sources 与 8a414ba 相同。
[实际运行 52938577812](https://github.com/airanluo-dot/Axiom/actions/runs/52938577812)
在 Linux x86_64 / Swift 6.2 执行了 24 个 XCTest：18 通过、6 失败。
原有 16 个方法全部通过；新增 4 个数值方法与 2 个 SVG 方法实际失败。

原始收据为 CLI、MCP 各 13/39，但其中 13 项请求的检查器将 API 名误写为
`table.chart`，实际 API 是 `statistics.chart`。这 13 项没有进入表格图计算，
不能算数学失败，也没有改写原收据。有效的另外 26 项每接口各 13 通过、13 失败：
statistics 为 6/13，真实 SVG 为 7/13。普通 7 样本实际返回 outlier 数量 0、
upperWhisker=2.500000000000001；独立参考要求数量 1、upperWhisker=1.0000000000000002。
真实 SVG 同时漏掉离群点并把须线延伸到该点。正负、偶数半样本与 subnormal 的失败均保留。

完整请求、响应、SVG 字节和参考证明见
[Before.json](Evidence/StatisticalPlotFences-Before.json)；
[原始日志](Evidence/StatisticalPlotFences-Before.log) 与
[解释性摘要](Evidence/StatisticalPlotFences-Before-Summary.json) 分开保存。
[原始产物 18319700950](https://github.com/airanluo-dot/Axiom/actions/runs/52938577812/artifacts/18319700950)
为 84,940 字节，SHA256 为 `edaf2e75794ab6b6a702be6cd68d72367dbaac7d126a9fcdec9f373c3751063b`。
源码指纹为 `a3d7d9508048fa5171a75ac08d4b055f5666a85abeb75b3653f434e6ad375b23`。

## 本次源码与已执行验证

写入前再次核对 cloud 的 e4c96458d692b2eab46fbf87054f5ddba0d09819；统计图算法
自 8a414ba 未变化。本分支保留该最新并行历史以及原失败提交。产品只修改
StatisticalPlots.boxplot 的分类：从原始有限 binary64 观察值建立 GMP Rational，
保留半样本中位数再计算精确 3/2 IQR 围栏，使用严格比较。原显示字段与负零保留。
每 1024 个样本检查取消；没有容差、硬编码样本或失败后的近似回退。

检查器只纠正实际 API 名为 `statistics.chart`；为保留原 case ID，内部阶段名仍为
`table.chart`。原 13 组输入、离群点索引、期望和容差未修改。
新套件已登记到 script/run_reference_checks.py，每次完整 CLI/MCP 参考执行均包含它。
依赖验证成功后单独保存缓存，数学失败仍会失败并保留所有原始结果。

产品源码 [0ebb98d2233a213f21507d24cd467618fc8ef9fe](https://github.com/airanluo-dot/Axiom/commit/0ebb98d2233a213f21507d24cd467618fc8ef9fe)
已由[实际运行 52940637840](https://github.com/airanluo-dot/Axiom/actions/runs/52940637840)
在 Linux x86_64 / Swift 6.2 编译真实 CLI/MCP，并完成原 24 个 XCTest，全部通过且无跳过。
固定 13 组样本的 statistics、statistics.chart、真实 SVG 三路径各 13/13，
合计 CLI、MCP 各 39/39。verificationIssues 和工作区变化均为空。
此前 7 个有效数值失败与 6 个真实 SVG 失败已在原输入上通过；表格路径的 13 项
现在使用正确 API 执行通过，不把基线中错误 API 名的拒绝记为数学修复。

原 fixture SHA256 前后均为
`a0fce81871b8a7faf5faf41d332d9197ef7cfabb0c39aff96b1544e71437ffaf`；
实际源码指纹为 `adc567e6da4c404f35518935318d29bddc4b4572ce65dad77d3dc43206d4694a`。
完整 [After.json](Evidence/StatisticalPlotFences-After.json)、
[原始日志](Evidence/StatisticalPlotFences-After.log) 和
[独立结果摘要](Evidence/StatisticalPlotFences-After-Summary.json) 保留实际助手校验值、
相邻资源、版本、原始协议响应和两个接口导出的全部 SVG。
[产物 18319353318](https://github.com/airanluo-dot/Axiom/actions/runs/52940637840/artifacts/18319353318)
为 86,426 字节，SHA256 为
`0de6b18a3881eced3b25dddadeabfe86a9c800ba0f3e97daae9868f5ad4dd758`。
这里记录的是 0ebb98d2 的实际运行；后续保存证据的文档提交没有重新构建产品。
新增 Core Graphics 位图测试只由下一次统一 Mac 运行；语法解析不等于 SDK 编译、
原生像素执行或实际 UI 验收。本专项不代表三类统计图或完整 358 项目标已通过。

## 合并 Build 66 后的本地复测

在 `0ebb98d` 的精确围栏基础上，按有序样本的单调性分别二分查找首个大于等于
下界、首个严格大于上界的原始样本。比较仍使用精确有理数。仅当需要显示离群点时
复制两端数据，保留重复值和零符号。新增 10 万个乱序样本的双端重复边界与零宽围栏
回归。26 个 XCTest、每接口 39 项统计图与 110 项描述统计已在 Linux 实测通过。
[实测收据](Evidence/Cloud-BoxFences66.json)含源码指纹与原件。Mac 本次验证待运行。
