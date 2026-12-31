# 三维导出中的文档定义与颜色上下文

本专项接续同一 Axiom 0.1.0 Beta 1，不代表发布或最终验收。

## 已保留的并行实现

基准为 `5be65bb5b2920efcd4afedfd32dc26da020752b9`，包含 cloud
`5be1d0a70241420cc99567e9723d12625389daa7` 的三维视图与接口修复、
二维 `260cbb6` 及其完整真实证据、文档兼容、文件组织与原生统计 UI 测试。
不重复替换 5be 的采样器或 per-render captured engine。
已有独立记录为 `Docs/Evidence/Cloud-SpatialContext67.json` 及原 ZIP。

## 基线入口与真实失败

d4d34d76 基线的 `PlotRendering.draw3D` PDF/PNG 路径先单独识别图元、再采样、
最后再次准备颜色的工作区。视图修复不能自动证明这个导出入口正确。

为使 Linux 的检查实际调用生产代码，本基线仅将该方法中纯粹的几何和原始
palette 准备段移到 `SpatialPlotRendering.scene`；原方法立即调用新入口。
默认曲线 512 个样本、曲面 40、区域 24 的采样配置不变，后续等距投影、
深度排序、光照、Core Graphics 绘制与颜色插值后缀逐字保留。基线抽取仍
保留原有多次 makeEngine 行为，没有将该抽取声称为修复。

`SpatialExportContextTests` 的 7 个方法通过 samples/objects 两种颜色模式
共记录 14 个真实准备结果：空间曲线、参数面、显式面、隐式面、严格不等式、
自动识别与显式指定的空间三角形。测试模块提供有计数的真实函数
`observedHeight()` 与 `observedColor(h)`；它们不是生产输入或用户数据。
独立数学参考要求首次捕获 h=1，所有平面/曲线对应坐标为 1，颜色红通道
为 30/255，定义和不依赖坐标的颜色函数各执行一次。几何容差 1e-13、
颜色容差 1e-14 在保存原始失败后保持不变。

测试直接记录实际几何、palette、函数调用次数与原始 XCTest 失败。基线与
后续修复使用相同测试文件，不将复制的 UI 测试代码冒充 native drawing。
本基线已真实运行：
- 源码 `d4d34d76ebeef609e212dec3f8cba2ad9518711a`；
- [Linux run 52956336661](https://github.com/airanluo-dot/Axiom/actions/runs/52956336661)，
  [job 163958151846](https://github.com/airanluo-dot/Axiom/actions/runs/52956336661/job/163958151846)；
- 7 个方法全部失败，共 34 条断言失败。14 组原始观察全部产生；
  curve / parametric-surface / recognized-primitive 各执行 3 次定义，几何取 h=2、
  RGB 红分量取 90；其余 4 类执行 2 次，几何取 h=1、RGB 红分量取 60。
  原期望仍为 h=1、RGB 红分量 30。两种颜色模式均保留；
- 原 81 项独立 XCTest 全过；空间 99、统计持久化 17、惰性列表 32、
  集合形状 19 项参考均通过，实际 CLI/MCP 的源码指纹一致；
- 源码指纹 `ea0989e4efcc150022a7ffdf7921800e12c8f68d0a7f2a5c62a8ff45baf0a56b`，工作区无改动。

串行 SwiftPM 没有写出此次 context-tests.xml，原收据明确记录这个证据缺口；
不能把 XML 中的 0 视为未执行数学，也不能伪造 XML。完整 console 同时保存
7 个实际失败方法、34 条失败断言及 14 份真实观察。后续复测将保留串行观察，
并独立并行执行同一 7 项获得真实 XML；不改变原输入、断言、几何和颜色容差。

永久原件：
`Docs/Evidence/SpatialExportContext-Before.json`、
`Docs/Evidence/SpatialExportContext-Before.log`、
`Docs/Evidence/SpatialExportContext-Before-Summary.json`。
原 GitHub artifact 为 18325968216（315059 bytes），其下载归档 SHA256 为
`cefd785a1108d2ac3861f499ff98c4efec010078880902dc5589f9651a518934`。
这些是共享生产准备的失败，不是 Mac 画面或安装包测试结果。

## 验证边界

`.github/workflows/spatial-export-context.yml` 只在独立分支 push 时运行 Linux：
先核对锁定依赖/SwiftMath/版本，再构建实际 CLI/MCP，执行 7 项出口回归、
保留现有 3D/2D palette 与上下文测试，以及原空间实体、统计持久化、惰性列表、
集合形状参考。各独立检查不因首项数学失败而省略；总结果仍如实失败。

这是生产导出的共享数学准备检查。Mac SDK、真正 PDF/PNG 的绘制及像素、
SceneKit/Metal、相机交互和实机验收仍由主线程统一原生批次验证，不追加
另一套 Mac。全部原始 358 项最终验收仍待完成。

## 针对性修复与当前执行状态

修复合入最新并行基准 `1ce9432fa675a336894b5735957ff630d76a78d5`，
保留完整 3D 视图、统计、文件、批量与本地解释增量。只调整实际导出准备：

- `SpatialPlotRendering.scene` 接受可选的已捕获 engine；没有调用者提供时
  只建立一次。静态图元识别、原几何采样与 samples/objects palette 全部复用它。
- `rasterOrPDF` 仅在第一个实际 2D/3D 图块需要时建立局部
  `Result<MathEngine, Error>`。同次导出的后续图块共享实际绑定，下一次导出重新
  捕获；没有跨请求缓存。已有类型错误、资源错误和取消继续抛出。
- 2D 绘制只增加现有 `WorkspacePlotPreparation` 的传入，不改变图元、
  统计、区域、曲线的分派、color-before-clip、原颜色编号或几何。
- 纯文本/公式页面不因新增图形缓存而求值普通未用标量。笔记内本来要求求值的
  插值表达式、独立几何文档求值语义没有在此专项重新定义。

原 `SpatialExportContextTests.swift` 的 SHA256 仍固定为
`5422812c7c427df435b4fd989daa43dc9e6b5a4941e9128be7d8c72d03a05deb`。
串行运行保存 14 份成功或失败观察，并行运行同一 7 个方法生成真正 XCTest XML，
两种模式不计作 14 个独立测试，也不从 console 伪造 XML。门禁检查原测试 SHA、
所有观察身份、两种执行结果和真实 XML；原基线中 0 XML 的问题继续保留。

另增 4 项 `SpatialExportCaptureTests` 检查多块/跨维度复用、下一轮重新捕获、
原资源错误、取消；增 3 项仅 macOS 的 `NativeSpatialExportContextTests`，
直接调用真正 `rasterOrPDF`，检查 PNG 解码、PDF 多页、定义/颜色调用和
下一次导出重新取值、无图页不执行普通未用标量。这些原生测试尚未编译或执行，
不能用便携准备结果代替 SDK 或像素验收。共享源码的真实 Linux 结果如下；上述原生测试仍须主线程统一 Mac 验证。

## 修复后实际结果

源码 `59123c873ee7d9e093184cd8f5dc8762bc9efdef` 已通过
[run 52957975324](https://github.com/airanluo-dot/Axiom/actions/runs/52957975324) /
[job 163963577365](https://github.com/airanluo-dot/Axiom/actions/runs/52957975324/job/163963577365)。

| 检查 | 实际结果 |
| --- | --- |
| 原 7 个出口回归 | 串行 7/7；同 7 项并行 XCTest XML 7/7，0 skip |
| 14 个几何/颜色观察 | 每项定义调用 1 次、颜色调用 1 次，坐标 1，RGB 红分量 30 |
| 既有和新增控制 | 85 XCTest 通过（原 81 + 新 4），0 skip |
| 既有切平面 Swift Testing | 5/5 |
| 空间实体固定参考 | CLI 99/99、MCP 99/99 |
| 统计持久化固定参考 | CLI 17/17、MCP 17/17 |
| 原惰性列表固定参考 | 32/32，实际 CLI 与 MCP |
| 集合形状固定参考 | 19/19，原检查器 passed=true、verificationIssues=[] |

共 92 个独立 XCTest 方法和 5 个 Swift Testing；串行/并行重复的原 7 项
只计一次。所有原失败用例、固定输入、颜色规则、容差和原七项源文件 SHA 保持不变。
实际源码指纹为 `cadcb370c63600e89fb31477f7e0c6421ef2e70aed3be60b62546eb28d92918c`，工作区无改动，
最终收据 passed=true、verificationIssues=[]。

实际 helper SHA256：
- axiom：`ca003da5672c7b08551502805d851b6841ada615820a9f1f95ee7f66cb79c376`
- axiom-mcp：`09c98c6788f0373a81d868c7fe483032500cf82d76cef6010bc95d7e673be1ac`

永久原件为 `Docs/Evidence/SpatialExportContext-After.json`、
`Docs/Evidence/SpatialExportContext-After.log` 和
`Docs/Evidence/SpatialExportContext-After-Summary.json`。
完整日志 1304240 UTF8 bytes、原收据 634318 bytes。
GitHub artifact 18326399759，315615 bytes，归档 SHA256
`d1743652cb066139926fdc495b6e2bc8bf50c34bc914cd98eda81ec343c5b8a1`，
包含真实并行 XML、两种运行日志和全部独立参考原件。

复现同一共享回归与原始观察：

```sh
swift test --filter SpatialExportContextTests
swift test --skip-build --parallel --filter SpatialExportContextTests --xunit-output artifacts/spatial-export-context/context-tests.xml
swift test --parallel --filter SpatialExportCaptureTests
python3 script/test_spatial_entities_reference.py
python3 script/test_statistical_plot_persistence_reference.py
python3 script/test_list_control_reference.py
python3 script/test_collection_control_shapes.py
```

没有新增需要注册到 `run_reference_checks.py` 的接口脚本；本次四个原参考脚本
继续沿已有注册执行。新增 XCTest 由现有完整 Swift 测试自动收集，原生 XCTest
由主线程现有正确 test host 的完整 Mac 批次运行。当前 success 只证明共享数学
准备及接口回归；没有实际执行原生绘图、设备 UI 或像素检查。

## 待统一 Mac 的原验证顺序保护

在上述共享 CI 完成后，另作只位于 `#if os(macOS)` 的 3 行改动：
`draw3D` 接收非逃逸的 `graphEngine` 取值闭包，在原
`PlotBounds3D.validate()` 成功后才调用。有限且有序的文档边界仍可能相减
溢出，必须先保留原 3D 范围错误，再决定是否执行定义；不能在调用参数中
提前执行普通定义。没有改变共享 scene、采样、颜色或 Linux 编译路径。

对应新增第 4 个 `NativeSpatialExportContextTests`：
使用有限 `±Double.greatestFiniteMagnitude` 的 z 范围，确认文档本身通过
有限/有序检查，实际原生导出仍抛 `PlotError.invalidArgument`，
且定义和颜色回调均未执行。该顺序风险来自静态调用次序核对，尚未作为
实际 Mac 失败或通过报告。此前 3 个原生用例同样仍待统一 Mac SDK 编译和执行。

本附加源码没有新的执行成绩；上一节 Linux 结果仍严格对应
`59123c873ee7d9e093184cd8f5dc8762bc9efdef`。避免只为 macOS 条件代码
重复整套 Linux 构建，附加提交不单独启动 Mac，也不将该源码标为原生通过。

不能用便携准备结果代替 SDK 或像素验收。新源码的 CI 结果将在实际完成后补记。

## 合并后的独立复核

保持七个原方法的源码字节不变。另在 SpatialExportCaptureTests 中验证跨图形快照、
下一份文档重新读取、取消和资源错误。合并后的 66 项 XCTest 及 5 项 Swift Testing
在 Linux 上通过。串行重跑保留 14 份真实观测，每份只执行一次定义和一次颜色回调。
[原始输入、命令与结果](Evidence/Cloud-SpatialExport67.json) 和
[测试日志](Evidence/Cloud-SpatialExport67.zip) 已分开保存。
四项原生 PNG、PDF 方法已加入实际 XML 发现检查，在当前源码上仍待 Apple SDK 验证。

The combined Mac checks additionally require invalid spatial bounds to fail
before evaluating any graph definition. The initial mixed snapshot tests
and this fifth native method have distinct names in the native discovery check.
