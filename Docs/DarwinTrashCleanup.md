# Trash 测试文件的失败清理

## 已证实的原失败

源码 `798d558a7d150c069d8f28fb519886bc4e921160` 的真实 Darwin [运行 52961519887](https://github.com/airanluo-dot/Axiom/actions/runs/52961519887) 中，原 36 项文件组织请求 CLI/MCP 各 29 项通过。原 Trash 响应已经返回成功及系统目标 URL，但检查器先比较源路径 `/private/var` 与 `/var`，失败后没有登记恢复。两接口原 `trashCleanup` 都是空数组。原响应和错误没有改写，见 [原始 FileResults.json](Evidence/DarwinFileOperations-798d558/FileResults.json) 及 [完整说明](DarwinFileOperations-798d558.md)。

并行 `fb5791f995577e034ca9b532e136e4cf5e90255e` 的路径、缺父目录诊断与协调器通知修复已由严格集成 `f126b0a0944ac5890d1b0664be2aa16ff6b10b69` 保留。本修复从该严格提交接续，仅处理检查器中独立存在的恢复登记顺序；不重写产品的文件路径、权限或通知合同。

## 修复行为

`script/test_document_file_reference.py` 在原路径已不存在时，读取系统实际返回的绝对目标，要求它是普通文件且字节与本轮临时文档完全一致，再保存设备、inode、长度和 SHA256。登记完成后，原源路径与完整文档身份断言仍然执行；任何失败仍然记为失败，不因恢复成功改判。

最后的清理阶段只处理明确登记的目标。恢复前重新读取同一普通文件，核对设备/inode、原始字节和摘要，并要求原路径尚未被占用，包括悬空符号链接。目标已被替换、修改或变为符号链接时拒绝恢复并记录失败。每个登记项独立处理，不让一个失败阻止另一个已核实的临时文件恢复。它不枚举废纸篓，不猜测系统目标名称，不永久删除文件。

原 `Tests/Fixtures/document-file-reference.json` 的 36 项请求和预期保持逐字节不变，目录列举 selected 路径的精确比较不变，Linux 不支持系统 Trash 的显式失败与文件保留语义不变。原 Mac 记录不是这次修复后的验证结果，也没有访问或声称清理已结束运行的旧 Mac。

## 验证与边界

独立控制命令：

`python3 script/test_document_file_cleanup.py --output artifacts/document-file-cleanup/Results.json`

该脚本有 17 个临时目录控制，覆盖正常恢复、路径/文档断言失败后的登记、不同字节及多余字节、相对目标、目录、符号链接、恢复前源路径被占用、相同字节但不同 inode 的替换、目标修改、独立恢复，以及原 Linux unsupported 与 Darwin revision-rejection 分支。

这些控制实际读写 CI 自己的临时目录，使用平台分支替身检查 Python 逻辑，不调用 macOS Trash、NSFileCoordinator、CLI/MCP 或 Swift App。收据固定写 `nativeTrashExecuted:false`，不能当作原生 Trash 验收。候选提交之后的专用 Ubuntu workflow 已真实执行；该环境不能代替 Mac 验收。

保留 36 项原始用例、系统废纸篓恢复、NSFilePresenter 的移动通知与标准错误输出检查。首次试用按[当前发布标准](ReleaseValidation.md)评估。

## 已执行的候选验证

[运行 52968748774](https://github.com/airanluo-dot/Axiom/actions/runs/52968748774)、job 163999255231 已完成且 success，实际 HEAD 与 GITHUB_SHA 均为 `30ced2f9126457afc46cc83564306078190e785d`。Ubuntu、Python 3.12.3 的 17 个临时目录控制全部通过，0 failure / error / skip；原静态 scope/status 控制 16 项通过，日志仍明确实际发布被阻止。

原 36 项 fixture SHA256 仍为 `71776a1c54bd896fcd3c3ae9ab73d79b00cf50ca62161ae84a090e5bafc7d887`。Sources tree `c3e141e57d44542787def29a780a3ab2e6f99be5` 与 Tests tree `6908d43912657a464fa667a015bdbef929712e2e` 和严格父提交完全相同。检查器 SHA256 `ee62ceb8e0ab7aa03c74934b0c33913bcabf85d88f48b0b667f24ca564315ccf`，控制脚本 SHA256 `d266d1e6858223215f6e7ba07d7d0b85e111d0ea258ee500961f179949649c2d`。

[完整 Job.log](Evidence/DarwinTrashCleanup-30ced2f/Job.log)、[实际完整 stdout JSON](Evidence/DarwinTrashCleanup-30ced2f/Results.stdout.json) 和 [Observed.json](Evidence/DarwinTrashCleanup-30ced2f/Observed.json) 均保存到仓库。stdout JSON 是实际日志中的完整一行，不冒充缩进格式的 artifact 成员原 bytes。artifact 18331506431 为 5,663 bytes，API 与上传日志摘要均为 `914ae5185204598c4865fe45e117f4ea560e0d3867d7237e911fd02d1bb394ac`；本记录没有额外下载 ZIP，也未重新运输或重跑产品。

只读交叉审查未发现新 helper 的确定阻断；该审查未执行代码。[15dd39b 的独立 Mac 记录](Evidence/Cloud-Early-15dd39b.json)已验证实际移动通知和系统废纸篓往返，两套助手均从 29/36 恢复到 36/36。该机上运行早于这次清理改动，后续需用相同输入重新核对。
