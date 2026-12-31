# Integration of concurrent radian-source repairs

The isolated branch first preserved four failing public-API regressions at
`576252829968315a3014ff36c85e4bec6ce769f0`, based on
`ceb1e0d21d454c42c8258e245cca245c59621ca6`. Run 52917907778
executed all four methods and recorded eight assertion failures. The raw log,
summary, original source identity and artifact digest are retained.

Our first implementation, `6f93de0c1ddeaf421770cfc5f58c721a0b36fb3e`,
was compiled by run 52919816061. Seventy-four of 75 targeted XCTest methods
passed. The native callback-count method failed with three assertions:
component planning performed an extra call before evaluation. Both helpers
passed the unchanged 32 list-control and 138 radian cases. This is a failed
overall result, not full mathematical or native acceptance.

Concurrent cloud commit `02008d53b6c35e49a18d64df8f3e91e9c5f39e12`
has parents `aa4305a717642c81d3d5b98f5d42832560b51459` and `5762528`.
It includes another actual-execution source carrier, the original four tests,
57 protocol cases, independent large-offset references and its own recorded
Linux evidence. The integration keeps that complete product implementation,
including its large-offset handling. It does not place a second RadianSource
type beside it.

The new integration checkpoint is a true merge of both histories. Product
Sources are taken unchanged from `02008d53`; our additional
regressions and raw evidence are retained. The first focused run on this
checkpoint is a baseline for remaining differences, not a verified repair.

Additional paired ordinary/component tests cover opaque outputs, delayed raw
rebinding, single execution of native conditions, percent arithmetic,
unsupported structural products, sequence reductions and derivative list
arguments. They retain correct expected outcomes. Existing assertions,
32 list-control cases, 138 original radian cases and the cloud 57 cases are
not removed or weakened.

Document definitions, ans, named actions, editing, saving and reopening still
need their own propagation implementation and evidence. Public MathValue and
document schemas have not been changed by this checkpoint. All original
product requirements and final acceptance remain pending.

## 并行实现 fc338518 与后续 74f65a51

独立分支在 6669c7c6 的真实双亲历史上整合 74f65a51（其第一父提交是 fc338518）。本次整个产品 Sources 直接来自 74f65a51；不发布针对 020 的旧实现草稿。fc338518 合并了 6f93 的返回值来源对，新增集合重排来源、百分号、序列累积、导数列表及禁止组件规划提前执行原生回调，同时保留 cloud 的大偏移处理。74f65a51 的离散分布改进完整保留。

6669c7c6 的独立 Ubuntu CI 已真实结束：[run 52921868938](https://github.com/airanluo-dot/Axiom/actions/runs/52921868938)。共 79 项 XCTest，74 通过、5 个方法的 13 条断言失败、0 意外失败。失败覆盖导数列表、百分号、延迟 raw 重绑、sum/product 及规划期间额外执行 gate。CLI 和 MCP 各自的 32 项列表控制、138 项圆函数、57 项来源参考全部通过。完整 job 日志、逐条失败和产物 SHA 见同目录 Evidence/RadianPropagation-Cloud020-6669c7c.*。这些是 020 产品源码的结果，不是 fc338518 的结果。

保留原 8 个回归方法的全部断言，追加的 4 个方法也不改期望；本次 focused Linux workflow 还纳入 cloud 的 RadianCollectionSourceTests。当前提交只完成源码整合和回归保存，新增运行结果尚未产生。没有执行 macOS 或原生 UI 验收，完整范围仍待验收。跨工作区定义、ans 和动作持久化的来源传播继续单独处理。

### Integrated verification of all twelve methods

The combined branch ran the original eight and the four added tests without
editing any assertion. The first run failed the one-term sequence product
in the component planner. It lowered the sequence to the collection builtin,
whose source propagation handled sums but omitted products. The source
reducer now starts a product with one and only retains a proved affine result.
A second occurrence of a nonzero π coefficient falls back to the actual
nonlinear numeric product. [Regression evidence](Evidence/Cloud-AngleProducts.json)
includes the initial failure, both aggregate styles and direct list products.
