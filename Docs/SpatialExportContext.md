# 三维导出中的文档定义与颜色上下文

本专项接续同一 Axiom 0.1.0 Beta 1，不代表发布或最终验收。

## 已保留的并行实现

基准为 `5be65bb5b2920efcd4afedfd32dc26da020752b9`，包含 cloud
`5be1d0a70241420cc99567e9723d12625389daa7` 的三维视图与接口修复、
二维 `260cbb6` 及其完整真实证据、文档兼容、文件组织与原生统计 UI 测试。
不重复替换 5be 的采样器或 per-render captured engine。
已有独立记录为 `Docs/Evidence/Cloud-SpatialContext67.json` 及原 ZIP。

## 剩余生产入口

当前 `PlotRendering.draw3D` 的 PDF/PNG 路径仍先单独识别图元、再采样、
最后再次准备颜色的工作区。视图修复不能自动证明这个导出入口正确。

为使 Linux 的检查实际调用生产代码，本基线仅将该方法中纯粹的几何和原始
palette 准备段移到 `SpatialPlotRendering.scene`；原方法立即调用新入口。
默认曲线 512 个样本、曲面 40、区域 24 的采样配置不变，后续等距投影、
深度排序、光照、Core Graphics 绘制与颜色插值后缀逐字保留。本次抽取仍
保留原有多次 makeEngine 行为，尚未声称修复。

`SpatialExportContextTests` 的 7 个方法通过 samples/objects 两种颜色模式
共记录 14 个真实准备结果：空间曲线、参数面、显式面、隐式面、严格不等式、
自动识别与显式指定的空间三角形。测试模块提供有计数的真实函数
`observedHeight()` 与 `observedColor(h)`；它们不是生产输入或用户数据。
独立数学参考要求首次捕获 h=1，所有平面/曲线对应坐标为 1，颜色红通道
为 30/255，定义和不依赖坐标的颜色函数各执行一次。几何容差 1e-13、
颜色容差 1e-14 在保存原始失败后保持不变。

测试直接记录实际几何、palette、函数调用次数与原始 XCTest 失败。基线与
后续修复使用相同测试文件，不将复制的 UI 测试代码冒充 native drawing。
当前没有执行此新专项，真实源码 SHA、CI 日志和完整收据将在执行后记录。

## 验证边界

`.github/workflows/spatial-export-context.yml` 只在独立分支 push 时运行 Linux：
先核对锁定依赖/SwiftMath/版本，再构建实际 CLI/MCP，执行 7 项出口回归、
保留现有 3D/2D palette 与上下文测试，以及原空间实体、统计持久化、惰性列表、
集合形状参考。各独立检查不因首项数学失败而省略；总结果仍如实失败。

这是生产导出的共享数学准备检查。Mac SDK、真正 PDF/PNG 的绘制及像素、
SceneKit/Metal、相机交互和实机验收仍由主线程统一原生批次验证，不追加
另一套 Mac。全部原始 358 项最终验收仍待完成。
