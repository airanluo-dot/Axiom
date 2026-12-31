# 原生统计窗口与 Finder 失败原件

这些文件是既有原生执行的原件回收，不是新的产品或 UI 测试成绩。

- Build 69：checkout `6804f15a51350796324e3038c6eebcad0b6dd9a5`，[run 52976879480](https://github.com/airanluo-dot/Axiom/actions/runs/52976879480)。两项学生 UI 中一项失败，失败点为重开统计文档后的 `binCount` 可交互性检查。原图为 1024×768；原 AX 的窗口宽 1178、检查器横向范围 898…1178，而输入时原窗口宽 1024。右侧数值被屏幕边缘裁掉，纵向滚动未解决此横向问题。布局转变的代码根因仍待定位，原可见性断言保留。
- Build 70：checkout `cde98ecb453e29a3ab4c62e6c4ac1a24d56a7ce8`，[run 52980778444](https://github.com/airanluo-dot/Axiom/actions/runs/52980778444)。原学生/统计 UI 两项均通过；独立 Finder 测试仍在真实双击后未激活所指定 Axiom 而失败。测试已经绑定原学生文件的 SHA256、inode、UUID、两行 ID 和 Finder 复制得到的文件 URL。没有修改默认关联。原件没有记录双击后的前台应用或 LaunchServices 默认目标，不能据此认定根因。

## 原件身份

原官方 Build 69 native evidence ZIP 为 24,991,488 字节，SHA256 `276ee90f44ce397125da4548f7b55fa02f8ae9ac3725b0ea057fc1c44f694d27`；原 Build 70 Finder ZIP 为 1,119,288 字节，SHA256 `5dd55124e2727bfffd1f4cfe6640d6940ac5386e9a1c90ebf5a7a4c944447d7d`。只读 [reader 52991996328](https://github.com/airanluo-dot/Axiom/actions/runs/52991996328) 下载并核对两个完整 ZIP，再选择 39 份原件。根线程恢复 148 个连续分片并核对所选 ZIP 3,634,587 字节及 SHA256 `39600f0c4aae9aaaf75509957eb4d88a7095efa1f5741edcef91cc9e044f5984`，随后独立解压，逐份复核 39 个原成员的字节数与 SHA256。失败截图和 AX 另与原 XCTest attachment ledger 核对。

`SelectedOriginals.zip` 是选定原件加 reader 元数据，不是原官方 ZIP。根目录另列常用原文和三张未编辑的原截图。更多原日志、配置和 attachment envelope 保留在此 ZIP。此前 reader `7e1dc0d` 完成原件校验但没有在日志中发出最终 ZIP 分片；`4c7db1f` 仅恢复原字节输出器，没有运行产品。

两个源提交的结果分别保存，不以 Build 70 的通过改写 Build 69 的失败，不以托管虚拟 Mac 结果声称完成实体机验收。所有 358 项完整最终要求和发布门槛保持不变。
