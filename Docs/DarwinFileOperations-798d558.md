# Darwin 文件组织原始失败：798d558

[运行 52961519887](https://github.com/airanluo-dot/Axiom/actions/runs/52961519887)，Mac job [163975243256](https://github.com/airanluo-dot/Axiom/actions/runs/52961519887/job/163975243256)，实际源码 `798d558a7d150c069d8f28fb519886bc4e921160`，已结束且结论 failure。

原 `test_document_file_reference.py` 的 36 项请求全部保留。原 job 日志报告 CLI/MCP 各 29 项通过，passed=false、nativeTrashExecuted=false，另有 CLI 两条和 MCP 两条 “wrote diagnostics to stderr”。现阶段尚未读取原 `artifacts/native-list/FileResults.json`，不能把这些聚合数量直接归因于路径别名，也不能假定 Trash 实际未执行。必须取得对应请求、原输出和 stderr 后分类。

独立原生文件/列表步骤的实际 gate 记录 28 个方法，XML 摘要 `27f0f6732a815bde26fdcfc8b027afdac26c91562b523155a06d0cb2a0fccb39`；原 14 项文档列举脚本两接口均通过，selected aliases 步骤成功。这些控制不替代失败的文件组织脚本。

现有实现和契约已读取：copy/move 返回协调器实际 URL，源链接按既有规则解析到目标；目录列举保留 selected 路径的精确语义。测试源码、严格集成 `a50ff4eb43bde1a8863a969299beaee299ea9113` 和观察到的 cloud `4235344d2a7ce72bc4e7b17ddfd63cfcfacda278` 三个归属文件的 Git blob 完全相同。后续 cloud `46670831` 的增量没有修改这三文件。

[SourceIdentity.json](Evidence/DarwinFileOperations-798d558/SourceIdentity.json) 保存文件与 fixture 身份，[原始完整 Job.log](Evidence/DarwinFileOperations-798d558/Job.log) 保留本次失败及其余独立步骤。原 artifact 18329402003 为 16,630,428 bytes，SHA256 `fd613aa1880262d587f3a77676b2a2db1da0c348971cba8b897e4d52df52a88f`；本记录没有声称已读取其中的逐项 JSON。

本次提交只保存真实基线，尚未修改产品或检查器，没有重跑 CI/Mac，也没有改变版本、范围或发布门禁。下一步先读取原 FileResults，再确定最小修复；目录列举的 selected 路径完整相等断言保持有效。
