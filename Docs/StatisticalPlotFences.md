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
拟修复仅复用现有 GMP Rational，对实际 binary64 样本的原值、半样本中位数和
围栏作精确比较；显示字段、负零、原始观察值、重复离群点及包含离群点模式保持原契约。
没有新增求解器、数值库或运行时外部进程。

## 验证范围

固定 13 组 hexadecimal binary64 数据，包含正负围栏、偶数半样本、subnormal、
严格边界相邻值、重复离群点、极大范围、单样本及包含离群点模式。
开发参考使用 Python fractions.Fraction 从原始 binary64 值建立精确参考，
并核对预先固定的离群点原始索引。产品运行不依赖 Python。

每组分别调用 statistics、table.chart 和实际 SVG export：每接口 39 项操作检查。
SVG 检查真实文件中的箱体、五段须线/端帽/中位线、逐个离群点、坐标和源样本说明，
并保留两个接口各自原始文件。显示坐标的 1e-10 屏幕点比较用于渲染投影，离群点判定
完全使用精确有理比较，没有引入容差。

~~~sh
python3 script/test_statistical_plot_fences_reference.py --binary-dir .build/debug --output artifacts/statistical-plot-fences/ReferenceResults.json
swift test --parallel --filter 'StatisticalPlotTests|TableChartTests|StatisticalChartRenderingTests|BoxPlotFencePrecisionTests|StatisticalFenceRenderingTests'
~~~

基线提交只加入固定输入、验证器、回归和独立 Linux 工作流；产品源码保持基准内容。
真实运行完成后保存源码 SHA、助手与资源校验值、原始请求响应、失败和日志。
新增 Core Graphics 位图测试只由下一次统一 Mac 运行；语法解析不等于 SDK 编译、
原生像素执行或实际 UI 验收。本专项不代表三类统计图或完整 358 项目标已通过。
