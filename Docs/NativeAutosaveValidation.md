# 原生自动保存验证：实际编辑、Undo、重开及协议读回

## 状态与范围

本增量只补 FILES-009 的原生自动保存证据链，不改变产品文档实现、数学输入或任何覆盖条目的最终验收状态。编写时主执行环境离线；没有运行本增量的 Python 控制、Xcode 编译或 macOS UI。因此本文件不报告新的自动保存通过结果。真实编译、AX 层级、自动保存时机及行为必须由同一次完整 Apple Silicon / macOS 27 / Xcode 27 集成运行确认。

基准采用当时最新 cloud 提交
`e12bccbf03c85486b61a47dc8e28a06f0a303868`。
四个涉及的 UI/附件/读回文件与 `8a414ba48964fc77aeb4e322e8bfae75d593cf0a`、
点交互提交 `2aa7098fd20269c0a66cca68edd279137b29a801` 和正在执行的外部学生运行源码
`92d1709695eb16faadb61fb6d9ad1d68a7c61653` 逐字相同。
既有点流程运行 [52936835735](https://github.com/airanluo-dot/Axiom/actions/runs/52936835735)
不含本自动保存增量，其结果不能作为自动保存结果。

所有原 14 个曲线/多窗口步骤，以及第三份点文档的鼠标拖动、坐标追踪、
Option-Right、两次 Undo、两次 Redo、系统首次保存、系统打开和读回断言均保留。
本增量只替换第三份文档重开后的再次手动保存为对已经自动保存字节的直接核对；
原两条曲线的字节、真实 Canvas 像素、交点与原始文件不变断言保持不动。

## 真实界面路径

第三份文档 `Documents/DraggedPoint.axiom` 已经由可见界面建立和编辑，随后在系统
NSSavePanel 首次保存。测试保留首次保存原件，不生成或注入这个文档。

1. 在唯一实际文档窗口内查找已有 Toggle 的 AX 标签“启用二维图像”。来源是
   `WorkspaceBlockCard` 的“启用”控件与 `BlockKind.plot2D.displayName`；
   查询不进入应用同级 Touch Bar，也不假定 AX 类型或 0/1 值的拼写。
2. 点击一次关闭该块。窗口保持打开且应用保持前台，最多等 90 秒，
   只读观察系统实际写出的 JSON，直到同一文档和块的 `enabled` 为 false。
3. 发出一次原生 Command-Z。再次最多等 90 秒，直到该文件实际写回 true。
   不通过再次点击模拟撤销，不对浮点坐标做逆运算，也不编辑文字。
4. 自动保存后的完整文档除修订 UUID 外必须恢复原语义；禁用阶段唯一允许的字段差异
   是 `enabled`。原 source、文档/块身份、点、样式、变量和 viewport 全部核对。
5. 此后才关闭并通过系统 NSOpenPanel 重开。核对实际编辑器与坐标追踪，再读取磁盘。
   重开后字节须等于撤销后已经保存的字节，而非首次保存的某个假定 revision。
6. 原 CLI/MCP 只读回读器随后独立打开同一个最终文件，并沿已有
   `plot.interaction` 路径核对同一图形和坐标；两个 helpers 都不能创建或修改它。

首次保存之后到重开检查结束不发送 Command-S，不调用产品 snapshot/writer/save，
不调用 CLI/MCP 写操作，不修改系统自动保存偏好，也不以关闭文档触发的写入代替
前台打开期间的自动保存。

## 保留证据及失败处理

新增 `AutosaveResults.json` 是 XCTest 的诊断附件，包含四个阶段：

| 阶段 | 真实磁盘 enabled | 证据 |
| --- | --- | --- |
| initial-save | true | 系统首次保存的原始字节 |
| disabled-autosave | false | 点击 Toggle 之后的原始字节 |
| restored-autosave | true | Command-Z 之后的原始字节 |
| reopened | true | 系统重开之后再次读取的原始字节 |

每个阶段记录原始字节的 base64、SHA256、长度、文件实际修改时间、观察时的墙钟和
单调时钟、原 source、文档/块 ID、真实 revision。两次 UI 事件另记发出时间。
只比较单调时间先后，不要求文件系统的 mtime 粒度足够细，也不把更新时间戳本身
当作内容已经保存的证据。

初始、禁用、恢复阶段分别保存真实全窗口截图和 AX 层级；原重开截图继续保留。
超时或字段差异仍使整条 UI 测试失败，并尽可能保留最后实际磁盘观察。
诊断附件可处于 running、failed 或 awaiting-reopen，附件运输成功不代表 UI 通过。

附件导出器只写诊断文件，绝不从 base64 重建或替换 Documents 中的产品文件。
读回器严格验证附件哈希、四个阶段的原字节、两次状态变化、所有其他字段、
实际事件先后和最终文件的逐字相等。既有旧档案仍可读，但不含这份新证据的档案
不会被本次原生 runner 认作自动保存通过。

## 执行与集成

仍使用已有原生学生入口；不要单独重复全套 Mac 构建：

```sh
python3 script/test_native_student_ui.py --app dist/Axiom.app --output artifacts/native-student-ui
```

入口已要求新的自动保存证据，并对只读回读器传入 `--require-autosave`。
现有 workflow 的同一个 native-student-ui 步骤和 artifacts 目录即可容纳新附件，
不需增加第二次 Mac 调用。实际结果需要同时满足原 xcresult 恰好一条通过且无跳过、
全部原 UI/Canvas/点断言、新自动保存证据以及 CLI/MCP 当前最终文件读回。

可在现有 portability 阶段加入：

```sh
python3 script/verify_native_student_document.py --self-test-autosave
python3 script/test_native_student_ui.py --check-configuration
```

前者只有 21 个内存合成控制（1 个有效结构及 20 个错误证据拒绝控制），不访问产品、
不启动 helpers、不落盘 workspace。覆盖遗漏阶段、未改字节、错误摘要/长度/时间、
手动保存或提前关闭标记、路径/测试错配、源串/viewport/身份被改、
最终文件仍是禁用版本等假阳性风险。未实际运行前不得把这 21 个控制写成通过；
即使通过，也只验证证据检查器，不证明原生自动保存。

若需要单独诊断已经由 UI 保存的现成目录：

```sh
python3 script/verify_native_student_document.py \
  artifacts/native-student-ui/Documents/StudentWorkflow.axiom \
  --binary-dir dist/Axiom.app/Contents/Helpers --source-root . \
  --ui-receipt artifacts/native-student-ui/UIResults.json \
  --require-autosave --output artifacts/native-student-ui/ReadbackResults-recheck.json
```

输入与输出必须使用不同的、尚不存在的结果文件。不要合成缺失的 workspace 或 UI 附件。

## 原生技术依据与仍待验收项

[Apple WritableDocument 官方文档](https://developer.apple.com/documentation/swiftui/writabledocument)
说明系统文档写入及 undo 注册与自动保存的关系。当前
`Sources/AxiomApp/Document/NativeWorkspaceDocument.swift` 沿
`WorkspaceView.workspaceBinding` 的真实编辑调用 change/registerUndo；测试只通过 UI 触发。
等待使用 [XCTNSPredicateExpectation](https://developer.apple.com/documentation/xctest/xctnspredicateexpectation)
公开 API，谓词只读磁盘、不访问主 actor UI 对象。

仍待真正执行：Xcode 27 编译；该 Toggle 的实际 AX 唯一性与点击；在授权原生会话中
两次打开期间自动写回；完整 xcresult/截图/原字节/双协议证据；用户物理 Mac 验收。
这是 FILES-009 的一个明确真实路径，不替代外部并发编辑、崩溃恢复、所有文件格式、
其他文档或完整 358 项验收。没有发布、标签或覆盖完成率变化。

## 本次合并后的检查

检查器现在也处理源编辑区已滚动、标题栏暂不可见的情况。测试只在同一内容块内滚动，仍要求窗口中存在唯一且可点击的启用控件。
运行 `python3 script/verify_native_student_document.py --self-test-autosave` 的 21 个控制均通过。
另用真实的 7fc342f 文档进行只读复验，普通读回通过，带 `--require-autosave` 的调用因没有实际自动保存记录而失败。两种结果均保留。
上述操作只证实验证器行为，首次 Mac 自动保存验证仍待合并构建运行。
