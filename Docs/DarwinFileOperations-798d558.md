# Darwin 文件组织与输入原始失败：798d558

[运行 52961519887](https://github.com/airanluo-dot/Axiom/actions/runs/52961519887)，Mac job [163975243256](https://github.com/airanluo-dot/Axiom/actions/runs/52961519887/job/163975243256)，实际源码 `798d558a7d150c069d8f28fb519886bc4e921160`，结论 failure。环境为 Apple Silicon VirtualMac2,1、macOS 27.0.1、Xcode 27.1；不代替实体 Mac 验收。

## 文件操作：保留原 36 项失败

原 [FileResults.json](Evidence/DarwinFileOperations-798d558/FileResults.json) 已逐字节恢复，915,099 bytes、SHA256 `6292035177930e637118c1ba540144937e022eb6b225e8adea154fd7fce5b6e4`。CLI/MCP 各 29/36 通过。每个接口的六项失败涉及返回 `/var/...` 与请求 `/private/var/...` 的完整路径比较；其中两个移动请求还产生真实 `NSFileSandboxingRequestRelatedItemExtension` stderr。第七项缺少父目录错误返回 `operation_error`，本地化措辞未满足既有 `exist` 断言。原请求、响应、stderr 和失败分类见 [BaselineObserved.json](Evidence/DarwinFileOperations-798d558/BaselineObserved.json)。

系统 Trash 响应实际返回 `trashed:true` 和系统结果 URL，但原检查器在源路径断言失败后还未验证 Trash 文件字节，且没有登记恢复，两接口 `trashCleanup` 均为空。因此原 `nativeTrashExecuted:false` 仅是未完成检查的标志，不能改写成系统 Trash 没有运行，也不能把未经字节验证的响应当作验收成功。后续只恢复明确核对为本轮临时文档的返回文件，不扫描或删除其他废纸篓内容。

独立原生文件/列表测试 [file-tests.xml](Evidence/DarwinFileOperations-798d558/file-tests.xml) 的 28 个方法通过；原 14 项文档列举两接口通过，selected aliases 步骤成功。这些成功不覆盖文件组织脚本的失败。

并行 `fb5791f995577e034ca9b532e136e4cf5e90255e` 已补等价父目录下的请求路径回报、稳定缺父目录诊断，以及 sandbox entitlement 条件下的 `willMoveTo`；真实协调 I/O 和 `didMoveTo` 保留。它新增真实 NSFilePresenter 方法，仍需下一统一 Mac 批次验证通知与 stderr。Apple 官方说明 [willMoveTo](https://developer.apple.com/documentation/foundation/nsfilecoordinator/item(at:willmoveto:)) 用于 App Sandbox；[didMoveTo](https://developer.apple.com/documentation/foundation/nsfilecoordinator/item(at:didmoveto:)) 用于协调移动后通知 presenters。此处官方合同核对与新代码实际 Darwin 通过是两件独立事实。目录列举 selected 路径精确断言不变。

## 学生流程及统计输入

一次 Ubuntu 只读 [reader 52966244987](https://github.com/airanluo-dot/Axiom/actions/runs/52966244987) 已验证原 artifact 18329402003 的 16,630,428 bytes 和 SHA256 `fd613aa1880262d587f3a77676b2a2db1da0c348971cba8b897e4d52df52a88f`，恢复 19 份原始成员；未执行产品测试。原 [Readback.json](Evidence/DarwinFileOperations-798d558/UIReadback/Readback.json) 记录所有分帧、长度和摘要。

学生第一个贯通流程通过，实际 Command-C 复制 `(1, 2)` 成功，测试没有写入剪贴板。整体 UI 的第二个统计方法在首条 `histogram([-7,-7,-7,-6,-6,-5],1/2)` 的键盘合成事件超时，并未执行后续 dotplot/boxplot 或统计设置验收。完整原测试日志及 JSON 均保留。

额外从仓库已有 `Cloud-Native-798d558.zip` 子集恢复原 [stat99 AX](Evidence/DarwinFileOperations-798d558/UIReadback/native-student-ui/Attachments/stat99-final-ui-state-accessibility.txt)、[stat99 PNG](Evidence/DarwinFileOperations-798d558/UIReadback/native-student-ui/Attachments/stat99-final-ui-state.png) 和包含两者的 [原 JSON envelope](Evidence/DarwinFileOperations-798d558/UIReadback/native-student-ui/Attachments/768BFD9D-0859-4C6D-9A96-8AA9BDD9B7F0.json)。子集为 11,020,949 bytes、SHA256 `336509574333999eddab295524277a2710695ae656af8a9a7ec20b6460c94f33`，不与原 artifact ZIP 混同；成员与原 ledger 摘要一致，见 [AdditionalReadback.json](Evidence/DarwinFileOperations-798d558/AdditionalReadback.json)。本次提取没有新 reader。

截图可见源输入停在 `histogram([-7,-7,-7,-6,-6,-5]`，光标在 `]` 后，尚无 `,1/2)`；诊断为 `Expected ) after function arguments (bytes 29..<29)`，图像为 0 分量。AX 的 `formula.source.input` 有 Keyboard Focused，debugDescription 将值截短为 `histogram([-7,-7,-...`，没有完整 selection 范围；不能从这些材料单独归因于计算内核、键盘合成或重绘。未找到 `stat-failure-accessibility.txt`。真实 UI 修复由统一后续批次验证。

这次原 readout XML 为 3 个方法、2 个失败；两个失败日志包含 `NSArray element failed to match the Swift Array Element type`，预期 `NSAccessibilityElement`、实际 `NSAccessibilityReparentingCellProxy`，复制方法通过。原证据与后续不同宿主的空 AX 子树结果分开记录。

本提交只保存原始证据与分类，不改产品、检查器、版本、358 项范围或发布门禁，不新增 Mac 或产品执行。原 [Job.log](Evidence/DarwinFileOperations-798d558/Job.log) 和 [SourceIdentity.json](Evidence/DarwinFileOperations-798d558/SourceIdentity.json) 保持原件。
