# Build 68 独立分支的证据汇总

本页保留并行分支在整合时复核的原始记录。[试用标准](ReleaseValidation.md)以
当前版本配置为准。所有历史失败、来源和要求清单均保留。没有取消正在运行的 Mac 作业。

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

原件日志导出使用三个明确 profile：portable、mathematical、student-ui。完整原 XML、JSON 和指定命令日志按原字节导出，缺失和解析错误明确保留。本地会逐一比对导出文件与原始字节，在 CI 中另行保存执行证据。App-host JSON、日志、42 份观察和 xcresult 分别保留。

## 合并后的校验

[Build 68 合并树的 Linux 作业](https://github.com/airanluo-dot/Axiom/actions/runs/52969460666/job/164001574937)
已通过，见[原始归档](Evidence/Cloud-Portable-dfcf04b.zip)。该次运行早于统计字段标题和数值分离。
新一轮仍需单独验证，不能套用旧结果。
