# Build 67 原始运行接续记录

运行：[52951897364](https://github.com/airanluo-dot/Axiom/actions/runs/52951897364)，PR #1，head `7eb6bee628b1bf4382f511b72743296cc3e4f353`，版本 0.1.0 Beta 1 / Build 67。

实际检出 PR merge `167527a95b0ff98939e7d5c4b440c1e97d31e1d1`。该 merge 和 head 的整棵 Git tree 均为 `23085132393f66832729efee08b3b72f9c79e4a5`；本次证据没有混用不同源码。

## 已产生的事实

- Linux job 163943342659 已完成，结论 success。原日志已经保存到 `Evidence/Build67-167527a/Linux/Job.log`。
- Linux 日志记录 Swift Testing 75 项通过，XCTest 计数到 1371；原 XML 尚待本次原件读取任务解析，暂不把日志计数当作最终 XML 核验。
- Linux 日志中的 64 个参考脚本顺序与当前源码注册顺序一致，退出码全部为 0。原聚合 JSON 尚待原件读取。
- Linux 日志中的旧 UI 产物回放明确写着未执行本次原生 UI，不计入当前 Mac 验收。
- Mac job 163943342003 已完成调试应用构建与启动、真实分发构建及 DMG/ZIP 检查步骤。
- Mac 的 Mathematical and document correctness 步骤于 2026-12-31T11:23:32Z 结束，结论 failure。此时原生任务继续独立诊断，尚未结束。
- 当时的完整 jobs API 原件保存在 `Evidence/Build67-167527a/Mac/JobSteps-at-first-failure.json`。具体失败测试、错误文本、XCTest/Swift Testing 数量及跳过情况仍待原日志和 XML，不能据此推断根因。

## 证据范围

当前 head 7eb6bee 不包含文件组织产品提交 `846bccc54b91521402d7b5e6a746bdad00cb0829`。文件组织的 37 项 XCTest 和 CLI/MCP 各 36 项请求来自另一个已保存的针对性运行，不记到此处。

此文档目前是可恢复的中途证据。下一步在当前 Mac 结束后，只运行一次 Ubuntu 原件读取任务，核验原 ZIP 的 API 摘要、字节数和 SHA256，读取原 XML、64 项参考回执、两项 AppKit 点坐标读出测试、手写/Core ML、复数、分发和原生学生保存重开证据。该读取任务不构建、不运行产品测试。最终仍需记录失败和未执行项，不能据此发布 Beta。
