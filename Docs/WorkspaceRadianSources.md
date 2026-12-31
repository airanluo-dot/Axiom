# 工作区数学来源与数值的分别保持

## 当前独立基准

新增回归基于并行分支 1f31929598a095a81a9f67bbf07326430d7232d2。它已经完整包含 435f2138 的历史和未放宽的 12 个回归，并包含 d7e7d2b 对组件集合 product 来源的修复。本次只增加既有公开工作区/动作 API 的测试，不修改产品 Sources、版本、覆盖清单或 UI。

之前针对 74f65a51 产品树的独立 CI [52923218622](https://github.com/airanluo-dot/Axiom/actions/runs/52923218622) 已真实完成：82 个 XCTest 方法中 81 通过，唯一失败为组件 sequence product 的 1 条断言；旧 32、138、57 项 CLI/MCP 参考各自全通过。完整日志和 artifact SHA 见 Evidence/RadianPropagation-CloudFc3-435f213.*。d7e7d2b 的新 product 改动保留，不另写第二实现。

## 本次需要真实验证的边界

工作区定义及别名、函数参数、上一结果 ans、命名动作参数、列表局部替换，以及保存重开后的数学来源，应同普通/组件求值保持一致。裸 binary64 值即使位模式等于 Double.pi，也不得被视为数学 π。角度模式和用户覆盖继续按既有派发。

新增成对测试特意区分数值和来源。表达式 (pi+10000000000000000)-10000000000000000 的既有数值是 4，而用于圆函数的来源是 π；动作保存必须同时保留两者，不能把数值改成 Double.pi，也不能把来源扔掉。可持久化表示应由本次已经执行的常量/算术值构成，不得重新执行回调、随机源、条件或未选分支。

当前这 8 个新增方法尚未实际运行；不声称工作区来源问题已复现或修复。后续实现采用现有 EvaluatedMathValue/RadianSource，不改变公开 MathValue 序列化格式。源表示超过有限预算应抛错并保持动作原子性，表格和滑块仍是明确的 binary64 控件边界。完整 358 项需求和原生最终验收仍未完成。

## 合并后的验证和保存语义

在 f49593a 的产品源码上加入 d53ae33 后，8 个工作区测试中 6 个失败，共 27 条断言。先修复依赖图、组件选择和上一结果的来源传递，剩下 9 条动作断言。原始终端输出和双向文件实验保存在[证据归档](Evidence/Cloud-WorkspaceAngles.zip)。

工作区保存每次实际执行返回的值和来源。数值相同不代表数学来源一致。普通数值绑定、调用参数和积分坐标只覆盖作用域内的对应项。调用方整体写回公开的 `constants` 字典时，所有项按原始数值处理。只替换一个变量时应调用 `setVariable(name:value:)`。高精度模式中纯标量的 `ans` 继续采用显示的十进制结果。

执行命名动作时，条件、参数和选中分支只按原有顺序求值。表示角度的可编辑表达式只由内建常量、已返回的数值、四则运算和有明确定义的汇总运算组成。历史公式不带入随机调用、用户函数、未选分支或可变全局变量。若紧凑的 qπ+r 与原投影逐位一致，就保存紧凑表示。若有消减误差则保留实际运算顺序。写入前分别在原上下文和完成全部赋值后的文档中核对类型、数值和来源。

列表按成员保留来源，局部替换保留未写入的成员。矩阵、表格及滑块遵循它们各自的数值存储规则。每次构造闭合表达式限制为 96 层、100000 项及现有的一百万字节上限。若无法在预算内等价表示，整个动作返回错误，文件和事件序号不动。该机制没有修改文档 schema 或公开 MathValue 编码。

在编译两个助手后运行 `python3 script/test_workspace_radians.py`。脚本在工作区内的临时目录由一个助手真实创建、执行动作并保存，再由另一个助手重开、求值和验证拒绝的动作没有改变文件。两个方向都核对原始字节、修订号、块身份、动作序号和数学结果。测试输入和真实响应见[结果索引](Evidence/Cloud-WorkspaceAngles.json)。原生编辑和实机验收单独记录。

## 独立 CI 原始失败与整合验证

已从 [run 52924588241 / job 163852524555](https://github.com/airanluo-dot/Axiom/actions/runs/52924588241/job/163852524555) 获取 d53ae33 的原始完整日志。123 个 XCTest 中 117 通过，6 个方法的 27 条断言失败，0 意外失败。失败覆盖工作区定义/别名、ans、动作参数、列表局部更新，以及数值 4 的圆函数来源和保存重开。旧 32、138、57 项参考经 CLI/MCP 各自全部通过。原始日志不改写；元数据与 artifact 18313421682 的 SHA 见 Evidence/WorkspaceRadianSources-Before-d53ae33.json。

后续独立分支直接保留 cc0ff3d9 的完整产品实现（包括 e53f40 的 RadianReplay 和包内 EvaluatedMathValue），没有重新发布第二套来源表示。focused workflow 增加 WorkspaceRadianActionTests 和真实保存/重开脚本，并对脚本结束时的源码、二进制、相邻资源及固定参考再次核验。此提交时新增 CI 结果尚未产生；并行 Cloud-WorkspaceAngles 收据与本次 GitHub Actions 结果分别记录。

完整参考调度已在 script/run_reference_checks.py 的 SUITES 中注册 test_workspace_radians.py。独立命令：

```sh
python3 script/test_workspace_radians.py --binary-dir .build/debug --output artifacts/workspace-radians/ReferenceResults.json
```

脚本不调用 Swift 构建。固定 14 项数学读取，在 CLI 写/MCP 读和 MCP 写/CLI 读两个方向分别执行，共 28 项读取；另保留真实 document.create/evaluate/action/open、保存字节、revision、event index 和失败动作原子检查。没有将这些局部检查称为原生 UI 或完整功能验收。


## 独立 GitHub CI 已完成（87dabc8）

[run 52930146803](https://github.com/airanluo-dot/Axiom/actions/runs/52930146803)，源码 `87dabc875bd1a61e1f1dc311029a35db7ddf02df`，实际 Ubuntu 24.04 / Swift 6.2 容器。原生依赖校验、SwiftMath 校验和版本生成均成功；选中的 131 项 XCTest 全部通过。原 32 项列表控制、138 项大弧度、57 项传播参考分别通过真实 CLI 和 MCP，参考未减少、容差未放宽。实际写入再换接口重开的两个方向各 14/14 数学读取通过，同时检查文档修订、块身份、事件序号、原始字节和拒绝动作的原子性。

本次只采用已经整合的 e53f40a 工作区来源实现，没有新增另一套来源系统。原始 d53ae33 的 6 个失败方法、27 条断言继续保留。新 [收据](Evidence/WorkspaceRadianSources-87dabc8.json) 和 [完整 job 日志](Evidence/WorkspaceRadianSources-87dabc8.log) 对应上述唯一源码；artifact 18315996247 的 SHA256 为 `b90f894d28aa3fa8c301522ea014be064c64070fc3eff5637201c90e8821c86a`。Linux 结果不代替 macOS UI、实机或完整 Beta 验收。
