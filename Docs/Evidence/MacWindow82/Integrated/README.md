# Build 82 · Mac 工作区验证

[PR 7](https://github.com/airanluo-dot/Axiom/pull/7) 对应原提交 `34d13b0`、临时合并 `e504850`
和 [main 上的 321c309](https://github.com/airanluo-dot/Axiom/commit/321c309bc895759cabbdd3b633520c6f2760d5fe)。
三者的 Git 文件树均为 `03f11cc6a07414fb175982d533df81d812cbab76`。
公开的 [Beta 1](../../Release-0.1.0-beta.1/README.md) 仍是 Build 79。

## 合并后独立复验

[主分支作业](https://github.com/airanluo-dot/Axiom/actions/runs/53042135230)已成功结束。
初次没有获得 Mac 运行器，未执行产品。[补跑](https://github.com/airanluo-dot/Axiom/actions/runs/53042135230/job/164250242490)
使用相同的 `321c309`。下表的每一项均在 PR 和 main 两次实际运行中取得一致结果。

[main 结果](Main/Outcome.json) · [原件索引](Main/SourceIndex.json) ·
[布局和 Finder](Main/HostedUI.json) · [文件重算](Main/FileReadback.json) ·
[原始文档及截图](Main/NativeUISelection.zip) · [独立选择记录](Main/VerifiedSelection.json)

两次原生运行各有 1,675 项 XCTest、137 项 Swift Testing。两次共享环境各有
1,628 项 XCTest、75 项 Swift Testing。无失败、错误或跳过。
两次 macOS 作业都验证了 DMG 和 ZIP、真实启动、78 套接口检查，以及
移动后在断网条件下 CLI 和 MCP 各 560 项数学参考。
[第二次只读回读](https://github.com/airanluo-dot/Axiom/actions/runs/53052977825)
核对第二份大于 32 MiB 的原始文件和三份 XCTest 载荷，再对 144 份选中文件逐个复查。

## 关键结果

[实际运行](https://github.com/airanluo-dot/Axiom/actions/runs/53033503537)
完整通过，未改变学生、统计、像素或 Finder 断言。
[结果摘要](PR7/Outcome.json)、
[实际窗口和应用路径](PR7/HostedUI.json)与
[运行产物索引](PR7/SourceIndex.json)对应同一提交。

| 项目 | 原生结果 |
| --- | --- |
| 学生文档 | 保留两条原式和两个交点，画布 532 × 367，57 处采样通过 |
| 统计图 | 画布 532 × 393，246 处采样通过，设置、另存、撤销、重做和重开结果一致 |
| 检查器 | 12 次完整落在可见区域内，未移动测试窗口，未更改屏幕设置 |
| Finder | 双击真实保存的文档后，前台应用为工作流打包的 Axiom，文件和系统关联未改写 |
| 文档互读 | 合并后源码的 Linux CLI 和 MCP 各读 5 份原始 Mac 文件，各重算 10 项，内容与 Mac helper 结果完全一致 |

## 原始证据

[原始 CI 文件](https://github.com/airanluo-dot/Axiom/actions/runs/53033503537/artifacts/18360293670)
超过直接传输上限。采用[只读回读流程](https://github.com/airanluo-dot/Axiom/actions/runs/53042354826)
核对 GitHub 原始 SHA256、长度、CRC、源码与三份 XCTest 附件，再按文件名选择界面原件。
[逐文件校验](PR7/SelectedMembers.json)和[二次复核](PR7/VerifiedSelection.json)记录原包与选取文件的不同摘要。
[存档](PR7/NativeUISelection.zip)保留原文档、回执和主要截图。
[实际文件重算](PR7/FileReadback.json)与[两端原始回复](PR7/FileReadback.zip)可独立对照。

![统计图设置重开后，检查器显示概率密度和左边界对齐](PR7/ConfiguredStatistics.png)

![重新打开学生文档后，图形与两个交点同时可见](PR7/StudentReopened.png)
