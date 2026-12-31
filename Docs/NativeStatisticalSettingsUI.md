# 原生统计设置 UI 验证

本增量接在 [5afa2f0](https://github.com/airanluo-dot/Axiom/commit/5afa2f0395a3f8f5a31dd3eb2d22696527f91e1d) 的默认统计流程之后，继续使用同一个独立统计 XCTest。目标仍为 **2**：原学生贯通流程与统计流程。默认三图完整输入、82 个原画布探针和原 `StatisticalPlotPersistence.json` 的 17 个协议案例不变。原学生全部断言保留，另按主线程授权加入一次真实坐标复制。

## 设置操作与真实文件

默认阶段完整保存及系统重开后，新增阶段通过实际 File 菜单 `saveDocumentAs:` 或等价原生快捷键，在真实 NSSavePanel 创建 `Documents/ConfiguredStatisticalWorkflow.axiom`。首次副本须与原 `StatisticalWorkflow.axiom` 字节一致，随后只在副本操作设置。测试不调用产品 snapshot/写入 API、CLI/MCP mutation，也不复制或生成产品文件。

| 图形 | 原始 source | 实际可见配置 |
| --- | --- | --- |
| 直方图 | `histogram([-7,-7,-7,-6,-6,-5],1/2)` | Picker：左边界对齐、概率密度 |
| 点图 | `dotplot([0,0,1,1,1,2],1/2)` | Picker：左边界对齐、分组中心 |
| 箱线图 | `boxplot([7/2,4,4,4,5,5,5,6,6,13/2,19/2])` | Toggle 关闭单列离群值，TextField 位置 -3 / 高度 2，然后按 Apply |

全部操作针对 `workspace.statistics.alignment/scale/position/outliers/offset/height/apply` 的真实控件，记录实际 AX 值、标识与操作时间。Apply 后点击空白 Canvas 交还文档焦点，再执行 Cmd-Z / Cmd-Shift-Z。Undo 只恢复箱线图位置/高度 1/1，其余配置保留；每个状态通过实际 Cmd-S 保存。最后关闭并从系统面板重开配置副本，逐图检查源、控件值、检查器和图像。

`StatisticalSettingsUIResults.json` 保存 Save As 初始副本及 applied、undo、redo、reopened 共 5 份实际字节观测，含原始 base64、SHA256、字节数、修改时间、观测时间、文档身份和 revision。Undo/Redo 允许恢复原 revision，不要求人为递增或唯一。原默认文件在每阶段保持原字节。

附件仍来自该统计 XCTest 的真实 `AxiomStatisticalEvidence`。白名单只导出 JSON 诊断、PNG 与 AX 文本；诊断内的 base64 不会写回 `.axiom`。父结果绑定设置 JSON 的 SHA256，子结果绑定两个现存产品文件及四张 Canvas PNG。缺失步骤或失败保持失败，保留已经产生的原件。

## 独立参考

[NativeStatisticalSettingsWorkflow.json](ValidationCases/NativeStatisticalSettingsWorkflow.json) 仅用于断言，不提供给产品作为计算或绘图输入。共享读回复用已有 Fraction 独立参考，并核对全部 polygons、boundary segments、原始精确数据与组距。

直方图五组频数为 3、0、2、0、1，对应概率密度 1、0、2/3、0、1/3。点图显示横坐标为 1/4、5/4、9/4，仍保留每条原观测及 sourceIndex。箱线图四分位数仍为 4、5、6；关闭单列离群值后须线覆盖 7/2 到 19/2、独立离群标记为空，而 identifiedOutlierCount 仍为 1。位置与高度只改变图像坐标。

applied、undo、redo、reopened 各有 41 个固定世界坐标探针，共 **164 个新增探针**。默认阶段两张 Canvas 的 **82 个原探针**保持原样。新阶段要求 Canvas 至少 480×300 points，使点图 1/4 单位位移与既有标记及固定探针半径可区分。XCTest 实际解码 NSBitmapImageRep 检查颜色；Python 只核对原 PNG 哈希/尺寸和完整原生观测，不声称重新解码像素。

## 真实坐标复制补充

原学生第三文档的 `(1,2)` 已通过原 pointReadout label/value 检查之后、原鼠标拖动之前，新增一次实际点击可选坐标字段、在字段内鼠标拖选，再 Cmd-C。测试不写入或清空粘贴板，也不向未经证实焦点的控件发送 Cmd-A。读取真实 `NSPasteboard.general.changeCount` 前后值，要求发生变化且实际字符串为 `(1, 2)`。

`PointCoordinateCopy.json` 独立保存实际字符串/字节数/SHA256、可见字段身份和矩形、选择坐标、操作时间，以及真实选区截图/AX 哈希；pointInteraction 绑定该 JSON 的哈希。后续原 Canvas 拖动、键盘移动、Undo/Redo、自动保存和所有数学期望不改。此步骤不能替代主线程维护的原生 point readout 组件测试。

## 执行入口

下一次主线程合并后的统一 Mac 继续调用：

```sh
python3 script/test_native_student_ui.py --app dist/Axiom.app --output artifacts/native-student-ui
```

runner 仍只执行一次 build-for-testing 和 test-without-building，严格要求 2/2 实际 XCTest、零失败/跳过/expected failure，以及两个精确测试身份。统计默认文件与配置副本分别通过 CLI/MCP 的 `document.open` 和 `plot2d(document, blockID)` 只读回验；原学生继续原读回并要求坐标复制证据。缺失文件时明确失败，helpers 不创建文件。原学生失败不会抑制独立统计诊断。

单独复核已经存在的实际统计原件：

```sh
python3 script/verify_native_statistical_document.py \
  artifacts/native-student-ui/Documents/StatisticalWorkflow.axiom \
  --binary-dir dist/Axiom.app/Contents/Helpers --source-root . \
  --ui-receipt artifacts/native-student-ui/StatisticalUIResults.json \
  --require-settings \
  --settings-document artifacts/native-student-ui/Documents/ConfiguredStatisticalWorkflow.axiom \
  --settings-receipt artifacts/native-student-ui/StatisticalSettingsUIResults.json \
  --output artifacts/native-student-ui/StatisticalReadbackResults.json
```

输出须为新路径，不能覆盖已有证据。现有 native-student-ui artifact 范围已包含这些 JSON、PNG、AX、两个 Documents 文件和 xcresult，无须新增 Mac 工作流或重复数学构建。`script/run_reference_checks.py` 不登记这个依赖真实 UI 先保存文件的入口。

便携校验器控制：

```sh
python3 script/test_native_statistical_ui_controls.py --output artifacts/native-statistical-ui-controls/Results.json
python3 script/test_native_statistical_settings_controls.py --output artifacts/native-statistical-ui-controls/SettingsResults.json
```

这些控制只在临时目录构造合成 JSON/PNG header，不启动 App、helpers 或 Swift，不算原生 UI/保存/渲染通过。新控制针对缺失/换序字节状态、摘要/哈希/路径错误、无效设置、跳过真实控件、缺少 Apply、虚假 Undo/Redo、少图像探针及粘贴板未变化等拒绝条件。独立 Linux 工作流同时保存实际 sourceCommit/指纹及原学生断言、默认 Canvas 函数、默认 fixture、原 17 案例未变的校验。

## 当前状态

代码提交为 `1024dd27f8c92ecbbb8854c396f28c6f045436fc`。新增设置/复制的 Mac 编译或行为验证尚未执行。Picker 层级、Save As 在当前 DocumentGroup 中的实际行为、焦点与 Undo 分组、画布颜色/位置、原生选择复制及系统重开时序，均待主线程下一次统一 Mac。实际便携控制已在 [run 52959481986](https://github.com/airanluo-dot/Axiom/actions/runs/52959481986/job/163968532945) 的 Ubuntu 26.04.1 完成：新增设置/复制校验器 10 方法、默认统计 7 方法、旧附件 16 控制与 12 方法、自动保存 21 控制、历史归档 2 方法全部通过。实际 sourceCommit 为上述代码提交，工作区干净，指纹 `33efb17df6460b1a53c30e97ad278c1d907dcc4df9c2c44b00cceb57ef966f95`。原始带时间戳日志和结构摘要保存在 [NativeStatisticalSettingsUI-Controls-1024dd2.log](Evidence/NativeStatisticalSettingsUI-Controls-1024dd2.log) 与 [NativeStatisticalSettingsUI-Controls-1024dd2.json](Evidence/NativeStatisticalSettingsUI-Controls-1024dd2.json)。这次任务没有运行 Swift、App 或 helpers，不能据此标原生能力通过。

Build 67 的原生 point readout 组件测试已有真实失败，主线程正在专门诊断；原学生实际 UI 测试结果与组件失败分开记录。本增量不删改组件断言。Finder 实际选中 URL 仍 not-run；全部 358 项最终验收及用户物理体验仍 pending。

原 Save As / Picker 路径依据来自 Build 66 `0b8c184` 的真实 AX 附件，原件见 [NativePointAccessibility.md](NativePointAccessibility.md)。Apple [NSDocument.saveAs(_:)](https://developer.apple.com/documentation/appkit/nsdocument/saveas(_:)) 仅支持系统面板与文档位置接口选择，不能替代这次实际 UI 执行。

## 数值名称与实际结果

[15dd39b 的原生结果](Evidence/Cloud-Native-15dd39b.json)显示，长公式已经完整输入，
实际直方图绘制了三个非空组，两个空组也计入总数。该次检查从标签查询字符“5”，
截图与辅助功能树中的值是 5，标签为空，节点显示为禁用。原失败保留在
[原始记录归档](Evidence/Cloud-Native-15dd39b.zip) 中。

检查器现在采用可选取的只读文本。每个字段将数量名称放在辅助功能标签中，
将实际格式化结果放在辅助功能值中，例如“分组数”和“5”。默认、配置后和重开后的
检查都验证标识、名称、数值、启用状态和可操作性。交换名称和值、缺少任一项、
将数字直接当作标签或禁用文本均不能通过。原始曲线、画布探针、计算期望和精度不变。
