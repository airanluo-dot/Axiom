# 原生统计设置 UI 接续

本增量接在 5afa2f0395a3f8f5a31dd3eb2d22696527f91e1d 的默认统计流程之后，仍使用同一个独立统计 XCTest，目标总数仍为 2。默认三图完整输入、82 个原画布探针、旧学生方法及全部原 helper 不变；原 `StatisticalPlotPersistence.json` 的 17 个协议案例也不变。

固定新参考位于 [ValidationCases/NativeStatisticalSettingsWorkflow.json](ValidationCases/NativeStatisticalSettingsWorkflow.json)。此文件是测试断言，不提供给产品作为识别、计算或绘图输入。

已确认的原始 UI 依据：Build 66 的 0b8c184 原 AX 附件 `01-entered-curves-and-intersections-accessibility.txt` 中，File 菜单存在 `saveDocumentAs:` / `Save As…`。同一原件中的 SwiftUI Picker 以 `PopUpButton` 暴露实际所选文字；原 Switch/CheckBox 暴露 0/1。原件与完整失败记录保留在 `Docs/NativePointAccessibility.md` 所链接的原 artifact 和 reader。

Apple 的 [NSDocument.saveAs(_:)](https://developer.apple.com/documentation/appkit/nsdocument/saveas(_:)) 文档说明此原生动作通过 Save 面板取得新位置并设置文档文件位置。本测试只通过真实菜单/键盘事件发出命令，不直接调用写入 API。是否在当前 SwiftUI DocumentGroup 中实际执行成功，仍以未来 Mac 测试为准。

计划执行顺序已固定：默认阶段完整保存重开后，先通过系统 Save As 创建 `ConfiguredStatisticalWorkflow.axiom`；然后设置直方图 left+density、点图 left+binned、箱线图不单列离群值/位置 -3/高度 2。修改分别经过实际 Picker、Toggle、TextField 和 Apply。Apply 后移交焦点至 Canvas，再验证原生 Undo 和 Redo，并通过真实保存取得 applied/undo/redo 三份原始字节观测；最终系统重开该配置副本。原默认文件每阶段保持原字节。

独立数学参考复用已验证的普通有理数统计参考。新阶段另有 applied、undo、redo、reopened 四组各 41 个图像坐标探针，不修改默认 82 个断言。Undo 恢复箱线图位置/高度 1/1，其余已配置值仍保留。

当前检查点仅保存完整固定参考和实施边界，新增设置操作代码尚在编写，尚未执行新 Mac。主线程当前 7eb 的完整 Mac 保持运行，不因本增量重启或取消。全部 358 项最终验收、Finder 真实选中 URL 和用户物理体验仍 pending。
