# a69 原生学生与统计工作流：完整原件回读

## 对应源码与环境

本记录仅对应 [run 52971447946](https://github.com/airanluo-dot/Axiom/actions/runs/52971447946) / [job 164008168893](https://github.com/airanluo-dot/Axiom/actions/runs/52971447946/job/164008168893) 的已完成原生执行。实际源码为 `a69bcfdc99dcaf49ec16880004b7a2e6daa4f4a3`，源码指纹 `68cade03f302efd115a49a379a32b1e2ba73f1253ad02ef01f855c5744a7377c`，工作区改动为空。应用与两个 helpers 均为 **0.1.0 Beta 1 Build 68**。

运行环境是 Apple Silicon **VirtualMac2,1**、macOS 27.0.1、Xcode 27.1（27A9275）、SDK 27.0。它提供授权虚拟 Mac 的原生执行证据；实体 Mac、实体触控板、全部 358 项最终验收和完整视觉审查仍然待验。本记录不代表之后 Build 69 或严格整合分支已重新执行。

## 原件如何取得

读取作业最终完整日志，恢复原工具导出的 11 份 BEGIN/DATA/END 分块文件。逐份要求首尾元数据相等、chunk 索引连续且唯一、原字节数和 SHA-256 完全相同；完整 400,302 字节 XCTest 日志与 1,014 字节 xcresult 摘要也按同一方式恢复。所有原文件逐字保存在 [证据目录](Evidence/NativeStatisticalUI-a69bcfd/Readback.json)。

[LogRestoredEvidence.zip](Evidence/NativeStatisticalUI-a69bcfd/LogRestoredEvidence.zip) 是本次把原日志、11 份恢复文件、5 份原文档快照及核验回执封装的档案，**不是 GitHub 官方 artifact ZIP**。官方 artifact 的 ID、字节数、digest 与源码关系在回执中另存；本次未下载官方整包或重新执行 PNG 解码。PNG 身份和原 Mac 的像素断言保留在原 receipt 中，不把本次文本回读说成一次新的像素或 UI 测试。

本次只读回收没有启动 CI、Mac 或产品程序，也没有修改产品、测试、版本、覆盖表或发布门槛。

## 两条真实 XCTest

原 XCTest 日志与 xcresult 摘要一致：**2 条执行、2 条通过、0 失败、0 跳过、0 预期失败**，精确身份为：

- `StudentWorkflowUITests/testTypedCurvesIntersectionsSaveAndReopen()`：524.921 秒。
- `StudentWorkflowUITests/testTypedStatisticalPlotsSaveAndReopen()`：936.592 秒。

原用户指定曲线、交点、多窗口、点追踪/拖动、键盘移动、Undo/Redo、系统保存重开以及 CLI/MCP 读回继续保留。真实坐标复制记录鼠标选取后 Cmd+C，剪贴板 changeCount 从 0 到 1，读出 `(1, 2)`；测试未写入期待坐标。自动保存仍记录首次系统保存后 Toggle false、等待磁盘变化、Cmd+Z、等待恢复及重开；没有在两次自动写回之间发送手动保存。

## 默认统计场景

三条输入由可见编辑器输入，原始数据和期望未改：

- `histogram([-7,-7,-7,-6,-6,-5],1/2)`
- `dotplot([0,0,1,1,1,2],1/2)`
- `boxplot([7/2,4,4,4,5,5,5,6,6,13/2,19/2])`

默认阶段保存前、重开后分别完成三组检查器读取和 **41 个原生 Canvas 正/负像素探针**，合计 **82 个**，全部通过。每个实际探针的 ID、世界坐标、期待颜色均与原固定参考逐项相同；本次未执行新的图像检测。

检查器 `binCount` 的真实值仍为 **5**，现在具备原生名称“分组数”、value“5”、enabled/hittable，旧 15dd 缺失 label 的原失败继续保存在上一证据目录。默认文件 1,395 字节，保存、重开和后续设置流程完成后 SHA-256 都为 `71dd8ee53fb7e7b72aa228a375152ea7bcde6bde0a217f6eb3753249544aeb9a`。

## 可见设置、Undo/Redo 与独立保存

设置阶段真实执行 8 个控件动作：

- 直方图左边界对齐、纵轴改为概率密度。
- 点图左边界对齐、横坐标改为分组中心。
- 箱线图关闭离群值单列，输入位置 -3、高度 2，并点击“应用位置与高度”。

保留系统“存储为”创建配置副本的过程、各动作前后值和单调时间。应用、Undo、Redo、重开四个阶段各完成 41 个独立探针，共 **164 个**，均通过。Undo 实际把箱线图位置/高度恢复到 1/1，仍保留已更改的离群值设置；Redo 恢复 -3/2。没有以逆浮点运算或编辑器内部撤销代替文档撤销。

五份原文件快照分别为 save-as-default、applied、undo、redo、reopened。配置后的文件为 2,038 字节，应用保存、Redo 保存及重开都为 `58a12db95fd410e69e11d66cc32294885f039dccdf5516f789f76b97e21c68b9`。Undo 文件是单独的 2,037 字节状态；原默认文件未改变。回执中的每份 base64 原字节均独立核对大小、hash、文档身份、原输入和持久设置。

## CLI/MCP 回读与范围

CLI 和 MCP 只读取这些真实 UI 保存的文件，原记录 `documentMutationOperations=[]`。每个接口对默认三图与配置三图都核对完整世界几何、原始样本及独立 Fraction 参考；两组接口结果相等，所有 verificationIssues 为空。配置后的密度柱高为 1、2/3、1/3，点堆横坐标为 1/4、5/4、9/4，箱体纵向范围为 [-4,-2]，上须延伸到 19/2；这是实际共享引擎返回的完整记录，不是测试写回的答案。

本次不声称 Finder 已验收，原 receipt 明确 `finderSelectionVerification=not-run`。本记录保留 358 项作为功能参考，Beta 1 遵循[试用标准](ReleaseValidation.md)，实体使用体验另行记录。

## 后续原始截图补核

并行归档提交 `07d169a8f49057e110d89b4586ef40f71326b92d` 已保存三幅原 PNG。本次直接读取三幅原字节，均同时匹配该归档报告和前述 UI 附件 ledger 的 SHA-256；另实际查看重开曲线与已配置统计窗口两幅图。可见曲线交点、密度柱、六个堆叠点和移至下方的箱线图与对应 receipt 一致。逐图身份见 [补充回执](Evidence/NativeStatisticalUI-a69bcfd/SelectedScreensReadback.json)。这补齐所选三幅原图的字节读取，未重新运行 246 个像素断言，也未下载完整官方 ZIP；完整视觉与实体体验仍 pending。
