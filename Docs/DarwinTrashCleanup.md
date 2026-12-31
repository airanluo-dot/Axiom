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

这些控制实际读写 CI 自己的临时目录，使用平台分支替身检查 Python 逻辑，不调用 macOS Trash、NSFileCoordinator、CLI/MCP 或 Swift App。收据固定写 `nativeTrashExecuted:false`，不能当作原生 Trash 验收。候选提交时尚未执行 Python；专用 Ubuntu workflow 只运行该控制和原 `python3 script/test_coverage_gate.py`，保存实际源码、结果和日志，不触发额外 Mac 或产品构建。后续文档提交将附实际运行结果。

原 36 项 helper 脚本、真实 Trash 恢复、注册 NSFilePresenter 的移动通知、原 stderr 条件仍须由下一统一 Mac 批次验证。完整 358 项与实体 Mac 发布门禁保持原状。
