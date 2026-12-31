# 历史记录 · 完整发布政策恢复与接续

> 下文记录 Build 75 当时的操作。项目所有者更新了首次试用要求，
> 当前以[发布条件变更](ContinuationAuthority-2026-12-31.md)为准。
> 发布作业 52995052748 的两次尝试均已确认取消。

本次明确用户要求：全部原 358 项、真实原生和实体机验收，以及严格 release_gate 都通过后才发布。没有本会话授权的 trial 例外。

并行线程把 Build 74 合并到 main `a500c36399d3317f949e3eb70e35623646c2ba52`，原 PR #1 已关闭；本线程后续更新该旧分支没有启动 Build 75 CI。新 main 的 release_gate 对 Beta 1 提前跳过完整验收，release workflow 据此跳过九处完整检查。该提交的 358 项 acceptance 全部 pending，且没有 AcceptanceEvidence.json。

随后发现 [发布 run 52995052748](https://github.com/airanluo-dot/Axiom/actions/runs/52995052748) 在此源码被手动触发。取消专用 [run 52997148961](https://github.com/airanluo-dot/Axiom/actions/runs/52997148961) 先核对精确源码、workflow、触发类型与原 358 项 digest，再仅向这一个运行请求取消；GitHub 返回 HTTP 202。原回执在本目录的 Evidence/PublicationGuard-52995052748。取消终态仍须读取实际 run，不把请求接受写成已终止。这个保护工作流没有源码、标签或 Release 写权限，没有修改其他任务。

为恢复明确交付合同，本次以最新 main 为第一父提交、严格 `b0679261` 为另一父提交，正常合并严格 Build 75 树。已保留并行的有效 Parser、RREF、圆锥曲线比例与窗口处理；保留本线程已有的带符号零来源和 ComponentPlanner 修复。成对恢复严格 release_gate、release workflow 和 16 项门槛控制，原文档也恢复完整范围。有效发布诊断和缓存增量正在单独审查后保留，不接受任何跳过最终验收的分支。

这不是完整验收或发布。新的同源 CI 必须实际执行，根执行器不可用，原生候选仍未在这份组合上验证。版本仍为 0.1.0 Beta 1，Build 75；全部原 358 项最终状态 pending。没有创建或覆盖 tag、Release 或安装包。后续真实状态将以另外的证据保存点记录。
