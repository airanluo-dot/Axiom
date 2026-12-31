# 独立 Finder 文档验证

## Build 79 的文档声明

[原始进程记录](Evidence/HostedWindow75/HostedUI.json)显示，
Build 75 的默认应用和双击后前台应用都位于
`.build/Xcode/Build/Products/Debug/Axiom.app`。当时 `dist/Axiom.app`
仍在后台。两者标识符、构建号相同。Xcode 的原始日志包含中间应用的
`RegisterWithLaunchServices` 操作，见[原始文件](Evidence/HostedWindow75/SourceObservations.zip)。

[Swift Build 的注册步骤](https://github.com/swiftlang/swift-build/blob/main/Sources/SWBTaskConstruction/TaskProducers/OtherTaskProducers/ProductPostprocessingTaskProducer.swift)
说明了构建产物登记的时机。[Apple 对 LSHandlerRank 的定义](https://developer.apple.com/library/archive/documentation/General/Reference/InfoPlistKeyReference/Articles/CoreFoundationKeys.html)
允许声明某份应用不参与自动打开。两种 Xcode 配置改用自动生成的
`Generated-Xcode-Info.plist`，保留可编辑文档类型及 UTI，两类文件的优先级均为 `None`。

`script/package_app.sh` 在签名前只对独立暂存副本恢复文档优先级。
`.axiom` 为 `Owner`，普通 JSON 为 `Alternate`。保留 Xcode 生成的图标和 SDK 字段。
不删除其他应用，不修改用户偏好，不指定测试文件的打开程序。
安装包和移动测试都检查实际声明。仍使用原来的 Finder 双击和进程身份断言。

[本地控制](Evidence/HostedWindow75/HandlerChecks.json)可通过
`python3 -O script/test_document_handlers.py` 重现。实际系统路由的证据来自新的 Finder UI 工作流。

## 早期检查范围与背景

对应原 `FILES-005` 的独立原生场景。产品已有“在 Finder 中显示”入口及 `.axiom` 类型声明；本工作复用这些入口，不重新实现文件菜单。新的 `AxiomFinderUITests` 是单独的 Xcode D 目标及 scheme；原 `AxiomStudentUITests` 两个方法、原 scheme、原 runner 和原断言保持不变。

候选从严格 Build 68 提交 `0b2982df582207385ac7de4a5a5e7892cd1fbda2` 接续。提交时没有执行 Xcode 编译或 Finder UI，没有启动额外 Mac。Linux 验证只能检查目标引用与证据验证器；成功不表示原生 Finder 验收完成。

## 实际原生场景

输入只来自同一源码、同一打包 App 的原学生 UI 流程已经保存的 `Documents/StudentWorkflow.axiom`。runner 读取原 XCTest attachment、原 UI receipt、真实原测试 summary 和原 CLI/MCP readback，核对源码、二进制与保存/重开摘要。统计方法的独立失败可以保留为失败而不隐藏第一个学生方法的已通过结果；第一个学生方法失败或来源不明时拒绝启动 Finder 场景。runner 和测试都不生成或改写数学文档。

1. 启动实际 App，通过真实 New 命令新增本场景的空白窗口。已有恢复窗口时也执行 Command-N，不把恢复窗口当成空白输入。按窗口数量增量及新增的唯一标题绑定该窗口，检查现有显示菜单确实禁用；只关闭该空白窗口。
2. 用系统 Open 面板打开上述原文件，明确记录为 setup-only。这一步不计为 Finder 打开。
3. 点击产品现有“在 Finder 中显示”菜单，等待 Finder 真正前台。对该阶段实际候选文件元素发送单击建立选择，再向 Finder 发送真实 Command-C，从系统剪贴板读取一个 `public.file-url` 项。要求 changeCount 更新，确切 URI、普通文件路径、设备/inode、内部文档 ID/revision 和原始字节全部匹配；确认前不截图或打开候选文件。
4. 关闭 Axiom 的已保存窗口，对即将双击的同一 Finder 元素再次单击并 Copy 确认，核对该元素的标识、名称和 frame 在确认期间保持一致，再向该元素发送 `doubleClick()`。不修改默认文件关联，不用 Open 面板代替这次打开。
5. 核对真正前台进程的 bundle 路径与可执行路径；从原生编辑器读取 `y=(x²−4)/2`、`y=x+2`，检查两条图形分量和可见交点 `(−2,0)`、`(4,6)`。
6. 再次从重开的当前 Axiom 文档执行显示菜单，重新读取 Finder Copy 的实际文件 URL，绑定当前文档 URL，而不只比较相同的表达式。核对文件身份与原字节仍一致。

保存文档的窗口绑定使用从原文件读取的两个原始块 ID，同一窗口中必须恰好包含这两个 ID。编辑器、交点、画布及关闭等待都查询该已绑定窗口；关闭时还核对总文档窗口数减少恰好一个。测试只截取自己的窗口或已核对的 Finder 窗口。若 teardown 仍有其他恢复窗口，则保留这些窗口与进程并记录实际数量，不终止包含未知文档的 App；只有已启动的进程中没有其他文档窗口时才终止该进程。

文件身份是在本 Finder 场景开始时独立读取的设备/inode，以及原学生文件自身的 ID/revision；不假定早先 Save 的 inode 永远不变。场景内若身份发生变化，保留实际失败进行诊断。

测试不清空或写入剪贴板。它只在 Finder 真正提供的 URL 已匹配合成文档后记录该 URL、截图与该 Finder 窗口的 AX 树；未知选择不会被替换为预期值，也不归档无关 Finder 窗口。没有 AppleScript、默认关联重置、TCC 修改或私人设备访问。

## 命令与统一原生批次

先按现有项目完整构建并执行原学生 UI 流程，再执行：

```bash
python3 script/test_native_finder_ui.py \
  --app dist/Axiom.app \
  --student-output artifacts/native-student-ui \
  --output artifacts/native-finder-ui
```

输出目录必须是新的独立目录。请让该步骤独立检查原学生输入，不以整个统计步骤 success 作为替代前置条件，也不修改原学生总体失败结论。缺少合格的 UI 保存输入时会如实失败并记录 `uiTestExecution:not-run`，不会制造替代文档。

runner 检查 Apple Silicon、macOS 27、Xcode/SDK 27、实际 App 签名结构、版本、源码和二进制身份；如果已有其他 Axiom 进程，则停止而不终止无关工作。它保留 build/test xcresult、全部原日志、明确测试身份和原字节附件；即使测试失败也尝试导出诊断。

需统一保留 `artifacts/native-finder-ui/`，尤其 `NativeFinderUIResults.json`、`FinderUIResults.json`、`InputBinding.json`、`Attachments/`、`Logs/` 与 `FinderUI.xcresult`。主线程负责把本步骤并入下一统一 Mac 工作流；本候选不修改共享 `verify.yml`。

## 证据合同

唯一 native XCTest 为 `FinderWorkflowUITests/testRevealUIWrittenDocumentAndReopenFromFinder()`。真正 xcresult 必须报告 1 个完成通过、0 failed / skipped / expected failure；同一真实 XCTest 下必须存在唯一 `AxiomFinderEvidence` 附件。附件保存原 JSON、PNG、AX 文本和 SHA256，禁止携带 `.axiom` 文档载荷。running/failed 记录按原状态导出，不能因运输成功被改成通过。

检查器要求未保存菜单禁用、三次真正 Copy 的文件 URL、单文件选择、时间顺序、原文件身份与字节、实际 App 安装路径、双击事件、两个源表达式和两个交点，以及每阶段原截图/AX 成员。附件存在不代表图像已人工审阅；physicalMacAcceptance 和 fullVisualReview 始终保留 pending。

## Linux 控制

```bash
python3 script/test_native_finder_ui.py --check-configuration
python3 script/test_native_finder_evidence.py --output artifacts/finder-evidence-controls/Results.json
python3 script/test_coverage_gate.py
```

37 个控制保留原 35 项并增加两个点击目标绑定控制；它们只使用内存诊断记录和临时 JSON envelope，检查拒绝错误 URI、同名不同目录、同字节不同 inode、旧源码/旧二进制、缺失或失败的原学生结果、过期剪贴板、测试写入、默认关联修改、错误 XCTest 身份、缺失原截图、改写原成员与文档载荷。它们不创建数学文档，不执行 Finder，不调用 App 或剪贴板，结果不会计为原生验收。

目标引用检查明确不冒充 Xcode parser 或 macOS 编译。所有真实 GUI 行为仍须统一原生批次运行；原 358 项范围与完整发布门禁不变。

## 公开原生 API

- [NSPasteboard.PasteboardType.fileURL](https://developer.apple.com/documentation/appkit/nspasteboard/pasteboardtype/fileurl)：读取系统提供的文件 URL。
- [NSPasteboard](https://developer.apple.com/documentation/appkit/nspasteboard)：读取真实 Copy 后的内容和 changeCount。
- [XCUIElement.doubleClick()](https://developer.apple.com/documentation/xcuiautomation/xcuielement/doubleclick())：向实际可见元素发送鼠标双击。

## 首轮 Linux 原始结果与针对性修正

原提交 `017cbf410c563220b83c424a5fe9a5bb8c8c9413` 的 [run 52973104922](https://github.com/airanluo-dot/Axiom/actions/runs/52973104922) 整体失败。配置检查报 `Finder must have its own actual UI-test product and source phase`。原日志核对显示，检查器的目标正则没有行首限定，先匹配到了 `TargetAttributes` 内的同名 D700 键；真正的 D700 `PBXNativeTarget` 已包含独立 D600 source phase 和 UI-test product type。修正只增加对象行首边界，不修改项目目标或降低检查要求。

该轮原 35 个 Python controls 全部通过，0 failure/error/skip；原 16 项 scope/status 检查也通过，实际发布仍被完整门禁阻止。配置步骤失败与这些独立通过分别保留；这不是 Xcode 编译失败，也不是 Finder 运行结果。完整原日志、原 stdout JSON 与元数据在 [FinderControls-017cbf](Evidence/FinderControls-017cbf/Metadata.json)。

同次只读审查确认原 Student teardown 会终止 App，而统计场景已有处理 restored point 的真实分支。Finder 旧候选的全 App workspace 查询因此存在恢复窗口误选风险。本次将新窗口创建、保存文档的块 ID、所有读取及关闭等待都绑定到本场景窗口。该原生行为仍待统一 Mac 执行；Linux 配置和证据 controls 无法证明它已通过。

## 第二轮实际 Linux 复核

稳定代码提交 `37b49bc02699a1c4b95d693e5811d14fd4e06ce7` 的 [run 52974171092](https://github.com/airanluo-dot/Axiom/actions/runs/52974171092) 已完成，实际结论 success；[job 164017189492](https://github.com/airanluo-dot/Axiom/actions/runs/52974171092/job/164017189492) 原日志与 stdout 记录已保存在 [FinderControls-37b49bc](Evidence/FinderControls-37b49bc/Metadata.json)。

- 配置检查通过，包括独立 D target、明确 App build、唯一串行 Finder 方法及原两个 Student 方法。
- 原 35 个 controls 全部通过，0 failure/error/skip；测试文件 SHA256 `ff5d6543461bd75f8cc9fbe0349757f419c15ef736afe0d355d93b8b06afce18` 与验证器 SHA256 `e7b463c1d40c22d51636d1c28ff52d8bc795eaeec59f09c61d72e24e81c5caa3` 均与第一轮相同。
- 原 16 项 scope/status gate 通过；实际发布仍阻止。
- 实际 checkout SHA 为上述 `37b49bc`，Sources tree 为 `1a4179900a44866544a92a886bcf6d79ff77a740`；本分支没有产品 Sources 改动。
- 原 artifact ID `18333367254`，API 大小 6,642 bytes，digest `7023e6aed2fb061ee0afea4c63fabcb98df4008866ebde73d3b523b99f692ac6`。当前归档的是完整原 job-log 与其中原 stdout JSON；未声称下载或解开这个 ZIP。

这轮没有执行 Xcode parser、Swift/macOS 编译或任何 Finder 动作。窗口绑定、原生菜单、系统 Copy、真正双击和原文件读回仍须上述统一原生命令实际执行；不能凭 Linux success 把 FILES-005 或实体机验收标为完成。

## 候选元素与实际 Copy 的绑定修正

后续只读审查发现：原候选按 Finder role/文件名搜索待点击元素，但此前 Copy 的已选路径不能证明新搜索出的元素属于同一个文件；跨 Finder 窗口出现相同文件名、不同 AX role 时可能发生错配。这是源码审查发现的事件归属风险，没有把它写成已发生的原生失败。

每个阶段现在先向即将截图或双击的同一候选元素发送真实单击，再执行原严格 Copy 检查。三个原阶段仍为 `revealed`、`before-double-click`、`reopened-document`。URI 不匹配时沿既有路径在读取候选文件内容前失败，不存储无关 URI，不截图或打开该文件。双击前再比较该实际元素和刚核对对象的标识、名称及 frame；原复制后的文件身份、字节、时间顺序和原 35 个检查要求均保留。

新增两个 Python 控制分别拒绝“正确 URI 配上另一窗口同名点击元素”和“先 Copy、后选择点击目标”的记录。这些是内存诊断验证器控制；真正单击、Copy 与双击的系统行为仍须统一 Mac 测试，不能凭新增字段存在宣称原生通过。

## 点击绑定修正后的实际 Linux 结果

最终代码 `3a32d82eea3cacac756150c7e1b5911eb3a7640e` 的 [run 52975186707](https://github.com/airanluo-dot/Axiom/actions/runs/52975186707) / [job 164020571901](https://github.com/airanluo-dot/Axiom/actions/runs/52975186707/job/164020571901) 已真实完成 success。原 35 个方法主体保留，新增 2 个点击归属控制，共 37/37 通过，0 failure/error/skip；配置及原 16 项 scope/status gate 通过，实际发布继续阻止。

本轮实际 sourceFingerprint 为 `f67ad7ace59c6bce3609ae0bdfeab836fca860d999c5db518aab230691bed93b`，Sources tree 仍为 `1a4179900a44866544a92a886bcf6d79ff77a740`。完整原日志、原 stdout JSON、配置结果与 checkout 身份记录在 [FinderControls-3a32d82](Evidence/FinderControls-3a32d82/Metadata.json)。原日志 28,717 UTF-8 bytes，SHA256 `2003670835d80bf173cb26d0e2f6d1e4663dfe0f9e8b328f5dfb1a7b70d621f8`。产物 API 元数据记录 artifact `18334271277` / 6,738 bytes / SHA256 `802f7fc2ceb7f25cc33b2026ad80027cd92542ef5fab76d18783cb12cc5991f5`；未声称下载该 ZIP。

这仍是 Linux Python/配置验证。没有运行 D target 的 Swift 编译、实际 Finder 选择/双击或实体触控板；FILES-005、physicalMacAcceptance 和 fullVisualReview 均不能据此完成验收。下一步由统一原生批次执行前述独立 Finder 命令并保留成功与失败原件。
