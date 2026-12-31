# 原生点流程的辅助功能崩溃：原始证据

## 已实际发生

Build 66 的源码 `0b8c18459b12e37c28440a25a05f319bf01ce05e`（源码指纹 `6510640fd22964b22793ae51a934d19957f193c062b1cded983666832f3cee48`）在 [Mac 运行 52945996033](https://github.com/airanluo-dot/Axiom/actions/runs/52945996033/job/163923598129) 执行了 1 条 XCUITest，结果为 0 通过、1 失败、0 跳过。环境为 Apple Silicon 虚拟 Mac、macOS 27.0.1、Xcode 27.1，不能称为用户物理设备验收。

原始 UIResults 的 `currentStep` 为 `point-drag-trace-undo`。此前两式、真实画布像素、两个已证明交点、系统保存重开及文件字节不变已经完成；独立第二窗口、实际结果 5、插入/撤销/重做、独立文档与块 ID 也已完成。第三文档通过可见编辑器输入 `(1,2)`，随后辅助功能查询期间 Axiom 进程退出，测试最终报告找不到公式源码切换控件。点拖动、键盘追踪及自动保存尚未执行到。

## 原始崩溃与限制

同一 xcresult 中的 `26C42C10-0C21-44C0-9DB4-E4D483544E5A.ips` 是 Axiom PID 25722 的真实报告，37081 字节，SHA256 `d134a4916fe3630b0f48aef0b691a84a75700c6c39a56bc6346af3d21c703e87`。异常为 `EXC_BAD_ACCESS / SIGSEGV / KERN_PROTECTION_FAILURE`，栈保护页访问失败；主线程记录原始 67368 帧、递归深度 5611。重复路径涉及 SwiftUI `AccessibilityNode.accessibilityLabel`、`applyProperties` 和 AppKit `NSAccessibilityOverrideValueForAttribute`；下层是 XCTest 对元素 title/identifiers 的实际查询。

这不是识别模型或数学推理进程的报告。栈没有指明唯一的产品控件，不能把源码切换器当成根因，也不能仅缩小查询范围绕过辅助功能问题。原日志显示进程退出前已完成点源输入，未出现点拖动。

原产物没有 `failure.png` 或 `99-final-ui-state.png`：捕获逻辑在应用仍运行时才截图，本次进程已经退出。保留的 `pre-point-insertion-accessibility.txt` 是失败插入菜单重试阶段的实际层级，不能称为崩溃瞬间的层级。当前没有伪造或补画失败截图。

## 证据保存

[NativePointAccessibility-0b8c/Receipt.json](Evidence/NativePointAccessibility-0b8c/Receipt.json) 记录两个原始 ZIP 的完整大小、SHA256、3 个只读 Linux reader 的真实源码与运行 ID。reader 均成功校验下载字节与发布元数据，未执行产品、Swift 或 Mac 测试：

- [52949851922](https://github.com/airanluo-dot/Axiom/actions/runs/52949851922)：读取原 UI 产物。
- [52950101839](https://github.com/airanluo-dot/Axiom/actions/runs/52950101839)：读取原 xcresult 中的崩溃与 AX 附件。
- [52950370191](https://github.com/airanluo-dot/Axiom/actions/runs/52950370191)：提取未重排、未重编码的原始 UTF-8 收据。

同目录保存 UIResults、NativeStudentUIResults、ReadbackResults、实际 XCUITest 日志、原始 .ips 和插入阶段 AX 文本。ReadbackResults 的失败保持不变，不能把可读回两曲线等同于整个点与自动保存流程通过。

## 下一步

已通过的较早点流程没有新增点检查器读数；本次新增点读数把可选择 SwiftUI Text 与自定义 accessibilityLabel 组合。先将这个小范围作为候选隔离对象，保留原生 trace 背景、键盘/鼠标和所有旧断言；直接由系统只读可选择文本字段维护同一标签、值、标识和复制能力。只有同一 XCUITest 与原生 AX 生命周期检查实际通过，才能确认候选有效。

本提交仅保存证据，没有修改产品。原始 358 项范围、物理验收和完整发布门禁均保留。
