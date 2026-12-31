# 原生统计检查器横向可见性

## 已有真实失败

Build 69 的 [run 52976879480 / job 164036089223](https://github.com/airanluo-dot/Axiom/actions/runs/52976879480/job/164036089223) 在重开统计文档后失败，完整原件见 [NativeUIFailures-69-70](Evidence/NativeUIFailures-69-70/README.md)。1024×768 原图与 AX 显示窗口宽 1178、检查器 x=898…1178；第一次输入时窗口宽 1024。检查器的数值被屏幕右边缘裁切，24 次纵向滚动不能修复这个横向问题。Build 70 的相同步骤通过，是另一源提交的原成绩，不能抹掉此失败。

## 候选修复及验证边界

Plot2DView 原先在工具条提示中使用三个 ViewThatFits 分支，其中两个 Text 横向 fixedSize。多图时还加入曲线 Picker。当前候选去掉提示的横向固定尺寸，保留单行省略、完整 help/辅助功能文本，并让提示先向实际控件让出宽度。曲线选择、声音追踪、缩放、重置与真实 Canvas 不删除、不替换。文档状态恢复与用户手动调整尺寸仍由系统管理，没有在测试中搬动窗口或改变显示分辨率。

在已有真实学生 UI 流程的全部六处统计读回调用中增加显示边界检查：将 AppKit 各显示器可见矩形转换为 XCTest 坐标，保存原检查器框、全部文档窗口框和实际显示框，再要求检查器完整位于某一可见显示区域。保留原命名/数值、enabled/hittable、24 次滚动、绘图像素、原文件保存/重开和 CLI/MCP 读回断言。新记录每次检查都即时保存，后续失败可区分横向越界与垂直滚动。

此源码检查点尚未实际构建或执行；不能声称已修复原生 UI。下一次严格组合的 macOS 27 / Xcode 27 run 必须通过原学生/统计步骤及新增边界断言，原始失败继续保留。根线程执行器当前不可用，Mac 仅使用已授权现有 Actions 资源；Linux 结果不替代此验收。

## 原生布局依据

[Apple 的 defaultWindowPlacement 文档](https://developer.apple.com/documentation/swiftui/scene/defaultwindowplacement(_:)) 说明默认位置只用于初始窗口，恢复使用最近位置/大小；[WindowResizability](https://developer.apple.com/documentation/swiftui/windowresizability/) 说明内容约束影响窗口尺寸。[布局尺寸提案](https://developer.apple.com/documentation/swiftui/proposedviewsize) 区分最小与理想尺寸。这里针对工具条尺寸约束修改；造成这次恢复尺寸变化的完整系统调用路径仍需下一次原生结果确认，不把静态推断冒充运行诊断。
