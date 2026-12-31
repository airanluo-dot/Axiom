# 原生统计检查器横向可见性

## Build 82 · 依据实测外框与绘图区分配高度

[Build 81 原始附件摘录](Evidence/MacWindow81/Integrated/PR7/CanvasFailure.json)与
[Build 80 记录](Evidence/MacWindow80/Integrated/Main/CanvasFailure.json)
表明，提议高度 618、606 点时的 AX 窗口高分别是 621、609 点。
标题栏占用的是框内的 52 点，先前模型又从屏幕可用高度额外减去了标题栏。
当前初始放置给桌面留出上下共 16 点，独立保留检查器底部 12 点。
公式区域取绘图栏的 30%，在 184 到 200 点间调整。标题、编辑框与采样提示继续显示。
原生学生曲线检查要求高至少 350 点，统计图的 300 点门槛适用于不同流程。

[本地对照](Evidence/MacWindow82/LocalChecks.json)保留了之前的估算和失败。
覆盖 670 到 800 点的可用高度，并将默认文档的标题区、公式编辑、图形工具条与采样提示同时计入。
未降低任何原生 UI 或像素门槛。以新作业的真实屏幕读数确定实际结果。

## Build 81 的绘图区域

Build 80 的[实际界面](Evidence/MacWindow80/Integrated/PR6/CanvasFailure.json)中，
可用内容高 557 点，编辑器最大高 200 点，工具条、分隔线和采样提示占用 58 点，
只留下 299 点高的图形。保持窗口垂直留白并把上限调为 56 点，
绘图页的非滑块编辑器按当前栏高度的三分之一、在 180 到 200 点之间布局。
紧凑卡片减少上下留白，保留标题和公式输入。笔记页仍使用原尺寸。
现有画布高度、所有像素对照、检查器可见性和实际双击流程均保持不变。

## 首次显示与已保存窗口分开处理

[Build 79 观测值](Evidence/Main-8b0f7b6/HostedUI.json)说明，仅修正恢复后的外框不能涵盖新建文档。
在 1024 × 768 显示环境，可见区域高 674，窗口高 677，检查器边缘在屏幕坐标 708 而可见下缘为 705。
保留原始屏幕条件和所有原生断言。代码使用 SwiftUI
[初始窗口布局](https://developer.apple.com/documentation/swiftui/windowplacementcontext)
提供的可见区域。新文档在垂直方向预留可用高度的 10%，最多 72 点，仍以 1280 × 820 为上限。
检查器内滚动区域底部预留 12 点。原显示器可见区域、最小窗口尺寸和跨屏判断均不放宽。
这些调整针对新窗口及实际控件布局，不推断操作系统产生 3 点差异的内部原因。

## Build 75 原件与后续修正

[实际布局与进程记录](Evidence/HostedWindow75/HostedUI.json)来自
[Mac 作业 164096764516](https://github.com/airanluo-dot/Axiom/actions/runs/52997986447/job/164096764516)。
两个交点及文档验证通过。统计检查器的右边缘与屏幕对齐，
首个直方图的检查器下缘为 708，可见屏幕下缘为 705。
窗口高度 677、可用高度 674。该运行停止在首次录入，不能归因于重新打开或缺少计算结果。

文档窗口观察器在显示范围变化和窗口重新可见时重新读取
[屏幕可见区域](https://developer.apple.com/documentation/appkit/nsscreen/visibleframe)。
仅收回超出可用宽度或高度的维度。保留其他维度和原有手动调整、跨屏、全屏、最小尺寸保护。
检查器必须完整位于可见区域，原有 AX 和画布检查不变。
[本地测试](Evidence/HostedWindow75/Readback.json)保存三次运行，包括首次修复的残留问题。

## 已有真实失败

Build 69 的 [run 52976879480 / job 164036089223](https://github.com/airanluo-dot/Axiom/actions/runs/52976879480/job/164036089223) 在重开统计文档后失败，完整原件见 [NativeUIFailures-69-70](Evidence/NativeUIFailures-69-70/README.md)。1024×768 原图与 AX 显示窗口宽 1178、检查器 x=898…1178；第一次输入时窗口宽 1024。检查器的数值被屏幕右边缘裁切，24 次纵向滚动不能修复这个横向问题。Build 70 的相同步骤通过，是另一源提交的原成绩，不能抹掉此失败。

## 候选修复及验证边界

Plot2DView 原先在工具条提示中使用三个 ViewThatFits 分支，其中两个 Text 横向 fixedSize。多图时还加入曲线 Picker。当前候选去掉提示的横向固定尺寸，保留单行省略、完整 help/辅助功能文本，并让提示先向实际控件让出宽度。曲线选择、声音追踪、缩放、重置与真实 Canvas 不删除、不替换。文档状态恢复与用户手动调整尺寸仍由系统管理，没有在测试中搬动窗口或改变显示分辨率。

在已有真实学生 UI 流程的全部六处统计读回调用中增加显示边界检查：将 AppKit 各显示器可见矩形转换为 XCTest 坐标，保存原检查器框、全部文档窗口框和实际显示框，再要求检查器完整位于某一可见显示区域。保留原命名/数值、enabled/hittable、24 次滚动、绘图像素、原文件保存/重开和 CLI/MCP 读回断言。每次检查前记录实际几何，再由原有统计和设置回执及异常出口保留，后续失败可区分横向越界与垂直滚动。

此源码检查点尚未实际构建或执行；不能声称已修复原生 UI。下一次严格组合的 macOS 27 / Xcode 27 run 必须通过原学生/统计步骤及新增边界断言，原始失败继续保留。根线程执行器当前不可用，Mac 仅使用已授权现有 Actions 资源；Linux 结果不替代此验收。

## 原生布局依据

[Apple 的 defaultWindowPlacement 文档](https://developer.apple.com/documentation/swiftui/scene/defaultwindowplacement(_:)) 说明默认位置只用于初始窗口，恢复使用最近位置/大小；[WindowResizability](https://developer.apple.com/documentation/swiftui/windowresizability/) 说明内容约束影响窗口尺寸。[布局尺寸提案](https://developer.apple.com/documentation/swiftui/proposedviewsize) 区分最小与理想尺寸。这里针对工具条尺寸约束修改；造成这次恢复尺寸变化的完整系统调用路径仍需下一次原生结果确认，不把静态推断冒充运行诊断。

## 已整合的并行恢复窗口处理

同时采用 `63ea8c1846d6166ca7ee1ff7f36235a33936563f` 中的文档本地 AppKit 观察器。它处理由系统恢复造成、宽于单个显示器可见区域的窗口；不替换 DocumentGroup 的 delegate，不操作其他文档，不干预用户已经开始的手动调整，不调整跨屏窗口、全屏或 sheet，且保持高度。只有系统最小宽度允许时才收回宽度；先去除工具条提示的固定最小宽度可让原生内容正常压缩。

原 `Cloud-RestoredWidth73.zip` 中的四项 Linux 矩形控制已独立回读 XML，0 失败/错误/跳过。它只验证几何选择逻辑，不能验证 AppKit 观察器或恢复后的真实 UI。第一次无限矩形控制失败原件保留。旧 Build 69 / 70 的原生成绩和下一次严格组合的成绩分别记录。新的 UI 屏幕边界检查仍不主动搬动或缩放窗口；由产品在真实生命周期内处理。

## 合并前的证据传输校正

独立源码审查发现最初未执行候选试图新增独立 `stat-inspector-layout-N.json`，不符合现有附件白名单与 packet 测试身份约束。合并前已移除此新文件类型；观察数组保存在原有 `StatisticalUIResults.json` / `StatisticalSettingsUIResults.json` 的 `inspectorLayouts` 字段。原 packet 身份、附件白名单、截图/AX 要求和设置回执哈希链均保留。没有运行或宣称这个未执行候选通过。
