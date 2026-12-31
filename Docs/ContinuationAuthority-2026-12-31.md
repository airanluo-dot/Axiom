# 本次完整接续的授权与验收边界

## 当前明确要求

本接续执行用户的《Axiom（公理）｜从最新 main 接续开发，完整交付 0.1.0 Beta 1》。其中明确要求：

> 只有原始完整功能目标通过真实验收才能发布安装包、SHA256 校验值与准确发行说明。

> 只有所有功能、原生测试、实机验收及 script/release_gate.py 均通过，才发布真实 ARM64 安装包、SHA256 和准确说明。

本会话没有收到取消这两条要求的新用户指令。原 358 项 ID 和要求必须保留；实现、部分自动验证、最终验收仍是不同状态。当前版本仍为 0.1.0 Beta 1，不以改变 Beta 序号规避验收。

## 发现的并行文字差异

[并行提交 829ca2c](https://github.com/airanluo-dot/Axiom/commit/829ca2c6d487a34510810de74d649a7f116d7e5d) 的目录路径修复和真实 Linux 证据是有效的新工作，须保留。其 DevelopmentProgress 段落同时出现免除逐项及 physical Mac 签署要求的文字；该文字与本次明确用户指令不一致，不能据此授权发布。本次只补正该说明并记录差异，不回退目录修复或他人的代码成果。

在该提交实际读取的 `Docs/ProductRequirements.md` 与 `script/release_gate.py` 仍与此前完整要求一致：358 项最终证据和真实 physicalHardware 验收仍然有效。这里不修改发布脚本，也不生成替代的通过证明。

## 当前证据及具体接续

- main：`1d0745ae81c70933db1561661dfa92bdc8ed5745`。
- PR 1 头：`7eb6bee628b1bf4382f511b72743296cc3e4f353`；实际运行 checkout：`167527a95b0ff98939e7d5c4b440c1e97d31e1d1`；共同 tree：`23085132393f66832729efee08b3b72f9c79e4a5`。
- [完整 Build 67](https://github.com/airanluo-dot/Axiom/actions/runs/52951897364)：Linux 成功，Mac 整体失败。原生学生 UI、独立格式、搬移、离线识别检查成功不覆盖数学/文档步骤的失败。
- [点宿主诊断](https://github.com/airanluo-dot/Axiom/actions/runs/52958617733)：两种启动方式的两个原方法都失败，原始日志/收据已保存，不能把请求前台激活视作实际激活。
- `829ca2c` 的列表修复、已保存的三维导出修复、新统计设置与实际复制 UI、后续真正 app-hosted 组件检查需要组成下一次完整验证源码。每份旧成绩保持原 source/环境，不改写为新源码通过。
- 当前仍缺全部原始功能的最终验收、真实物理 Mac 使用与性能/辅助功能/Shortcuts 等完整证据；不创建 release tag，不发布未获验收的安装包，不伪造签名、公证或实机成绩。

本文件用于防中断和并行接续，不创建新的产品范围或额外阶段。

## 后续并行发布豁免（未纳入本接续）

随后读取到 [2ef05a8](https://github.com/airanluo-dot/Axiom/commit/2ef05a8c94181fc124da6bea6a1576fa123762a3)。该提交不改变数学或 UI 产品源码，却在 `script/release_gate.py` 为 `v0.1.0-beta.1` 增加 `beta-trial` 提前返回，并让 release workflow 在该版本跳过完整数学、原生 UI、逐项与 physicalMac 验收；AGENTS 和需求说明也改成了试用版政策。

这些仓库说明不是本会话收到的新用户指令。因此当前接续集成分支保留 `db1851c` 的有效产品源码与原完整发布门禁，未合入该豁免，未改写外部分支。后续可继续整合独立产品修复，但不能连带引入该发布条件变化。核查时 main 仍为 `1d0745ae`，PR 1 仍为 `7eb6bee`，GitHub Releases 列表为空。
