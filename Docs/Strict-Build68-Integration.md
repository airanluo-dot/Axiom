# Build 68 严格接续与验证边界

## 源码与并行历史

本检查点从严格分支 `f126b0a0944ac5890d1b0664be2aa16ff6b10b69` 接续，合入部分分式最终证据 `a59a85d91e4823e55dedf9f62fbec29587c3c9f8`、临时 Trash 恢复修复及证据 `cac0978791e1907080cbf38cb76c727479b4f733`、原生 AX 实际通过证据 `c9a4c96f9f7eb8d080501e3c9e8efc900b8f2d94`。PR #1 的并行新头 `861d4dd51c7971f2a048a3c1a595f844d291171a` 作为合并父提交保留历史；没有强推或回退 main。

逐文件核对表明，861 相比 f126 的产品变化仅为三个部分分式文件和 Version.json 的 Build 68；这些变更均已选择。原固定 fixture、两个新增测试及 cleanup 三文件与独立修复提交相同。并行的 `2ef05a8`、`8f2961b` 发布放宽与“首个公开试用版”说明没有采用。358 项 ID、原要求、最终验收 pending 和严格 scopePolicy 保留；AGENTS、产品目标、Acceptance、release_gate、coverage gate、distribution 控制、发布工作流及发布说明合同以严格分支为准。

唯一版本源仍是 `Sources/AxiomVersion/Resources/Version.json`，现为 0.1.0 Beta 1、Build 68，与并行候选相同。未手写任何生成配置；实际构建继续先运行 `python3 script/version.py` 生成被忽略的 xcconfig/Info.plist。没有新标签、Release 或安装包发布。

## 独立修复的真实结果

| 来源 | 实际结果 | 当前集成边界 |
| --- | --- | --- |
| `e37e012`，[52967515673](https://github.com/airanluo-dot/Axiom/actions/runs/52967515673) | 41 项 XCTest 全部通过；20 个部分分式数学用例 CLI/MCP 各 20/20，各 303 次实际操作；旧 21/22/32 例保持；原 9 份固定文件哈希不变 | Linux 实际执行，不等于集成源码的 Mac 或完整 CAS 验收 |
| `30ced2f`，[52968748774](https://github.com/airanluo-dot/Axiom/actions/runs/52968748774) | 17 项临时目录控制和原 16 项 scope/status 控制通过 | 未调用产品或 Mac，收据明确 nativeTrashExecuted=false |
| `ab1f004`，[52967414218](https://github.com/airanluo-dot/Axiom/actions/runs/52967414218) | 真 App-host 三方法全过、32 次真实 AX 遍历、42 份原观察，保留 120 位小数、负零、极小分量及真实选区复制 | 真实 macOS runner；不是物理 VoiceOver，也不是此检查点的完整运行 |
| `15dd39b`，[52966194388](https://github.com/airanluo-dot/Axiom/actions/runs/52966194388) 早期产物 | 31 项文件方法、6 项音频/排版方法、7 项编辑器/外观方法；两接口各 36 项文件操作和 14 项 listing 通过，真实 Trash 两次及恢复、stderr 为空 | 该原生运行的早期原件；不含后来完整统计窗口结果 |

完整原件与 sourceCommit/sourceFingerprint 在相应 Docs/Evidence 摘要中。原 `bb17c35` 的积分失败、`798d558` 的 29/36 文件结果及键盘事件超时、`be268ee` 的 96 条 AX 断言失败全部保留。

部分分式采用已链接 FLINT 因式分解和现有精确 RREF，必须逐系数验证重构恒等式。仅支持完整一次/二次因子分解，不猜测高次不可约因子的闭式积分。原式定义域、约去零点、用户函数、取消和资源限制保留。

Trash 修复只登记并恢复本轮已核实的测试文件，后续路径或文档断言失败仍按失败记录；不扫描或删除用户废纸篓内容。真实 Mac 的原 36 项检查继续执行。

AX 修复通过真实 parent 子树找到字段。原宿主直接 children 仍为 0，窗口 occlusion 仍为 false，不能改写原因。原三项方法、全部断言与 SwiftPM 入口都在。

## 完整工作流的修改

完整参考清单由原 68 个脚本增加到 69 个，仅追加已冻结的部分分式参考。原 32 项 CLI/MCP 惰性分支语义及其他参考均保留。

Linux 增加真实宿主配置与七项验证器控制、17 项临时目录清理控制。Mac 增加独立 App-host 步骤，放在任何 Axiom debug/UI 进程启动之前。它不替代 SwiftPM 全量测试，失败仍使作业失败，且不阻止其他独立诊断。原手写、模型、bundle、离线、导出及学生/统计流程继续执行。

原件日志导出使用三个明确 profile：portable、mathematical、student-ui。完整原 XML、JSON 和指定命令日志按原字节导出，缺失和解析错误明确保留。新 profile 尚无实际 Python 执行结果，后续统一 CI 才能提供证据。App-host JSON、日志、42 份观察和 xcresult 分别保留。

新工作流为后续 native 作业增加按 ref 的并发组。它不会追溯取消旧工作流中没有并发组的 Mac 作业，不能因此声称旧任务已取消。

## 当前完整运行与接续

另一个窗口已在 861 候选触发 [完整运行 52969460666](https://github.com/airanluo-dot/Axiom/actions/runs/52969460666)。PR 临时合并提交 `dfcf04b3da8732e7de907b6d02b6f6e48f7bea7c` 与 861 的 Git tree 相同；实际 checkout SHA 仍须从运行原件核对。该运行保持自己的源码身份。没有将它的队列状态或局部成功记录为此严格检查点的完整通过。

由于旧 native 作业没有并发取消规则，本次先保存严格分支，不另外触发重复的整套 Mac。后续完整候选在具体新增修复或真实 Finder 场景准备后统一更新 PR #1。届时必须记录新实际 SHA、指纹、全部通过/失败与工件，不能沿用旧成绩。

仍待完成：完整集成双平台结果、真实统计输入/设置/保存重开、Finder 显示与双击重开场景、矩阵和其余范围的具体缺口核对、全部原 358 项最终验收，以及实体 Apple Silicon Mac 的 VoiceOver、触控板和原生使用验收。当前完整发布门禁仍应阻止发布。
