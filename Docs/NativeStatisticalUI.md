# 原生统计图 UI：独立输入、画布与文档读回

## 当前状态

新增独立的 `StudentWorkflowUITests/testTypedStatisticalPlotsSaveAndReopen()`，与原来的 `testTypedCurvesIntersectionsSaveAndReopen()` 在同一次真实 `test-without-building` 中串行执行。两条测试各自启动实际 App、保存独立文档、导出不同 XCTest 附件。原学生方法及其所有原有 helper（曲线、交点、多窗口、点拖动、键盘、Undo/Redo、自动保存）的源码与 7eb6bee628b1bf4382f511b72743296cc3e4f353 完全一致；只有共用诊断包类型增加保持原默认值的初始化参数。

本提交仅是下一次原生批次的测试入口。没有运行新增 Mac UI，没有新增 Xcode 编译通过结论，也没有将任何一个原始 358 项需求标为最终接受。正在进行的 7eb Build 67 原生运行不包含本增量；不为此单独启动另一套 Mac。

统计摘要 ID 来自 complex 的 eed97bbfe86b25339be4de1773aafffa09444938，采用实际值 `Text` 上的 identifier，不增加自定义 AX label。本分支基于其后续 260cbb6c9dbf2834ff64cf5a79cf059d7d69ab13，并只修改测试与验证工具。提交前也核对 cloud a4267c5ccee67887aefe5debc494eca534f5797b：相关原学生测试、runner、附件解析器与原读回脚本没有并行差异。

点 readout 候选及原失败证据继续保留，见 [NativePointAccessibility.md](NativePointAccessibility.md)。本统计增量不把原先点阶段的 SIGSEGV 改记成选择器错误，也不修改那份失败日志。

## 三条真实输入和独立参考

全部通过可见公式源码编辑器输入，经过原产品绑定和共享引擎；没有向 App 传入期望结果、文档 JSON 或绘图后门。

| 图形 | 完整输入 | 固定参考 |
| --- | --- | --- |
| 直方图 | `histogram([-7,-7,-7,-6,-6,-5],1/2)` | 6 个观测值，组距 1/2；5 组频数 3、0、2、0、1；空组没有正面积条形。 |
| 点图 | `dotplot([0,0,1,1,1,2],1/2)` | x=0 有 2 点，x=1 有 3 点，x=2 有 1 点；保留原始数据次序索引，默认显示原始观测值。 |
| 箱线图 | `boxplot([7/2,4,4,4,5,5,5,6,6,13/2,19/2])` | Q1=4、中位数=5、Q3=6；围栏 [1,9]，须端 7/2 与 13/2，唯一离群值 19/2；偏移 1、高度 1。 |

固定源、显示值、颜色和每一个世界坐标探针位于 [ValidationCases/NativeStatisticalWorkflow.json](ValidationCases/NativeStatisticalWorkflow.json)。数学参考复用已有 `test_statistical_plot_expressions_reference.py` 的 Python `Fraction` 独立计算，检查完整源数据、组边界、计数、分位数、须、离群值、polygon 与 segment，不能仅凭描述符名称通过。

## 实际原生检查

- 保存前、重开后分别选中三块图形，检查真实统计摘要的类型、观测数、组距/频数/原始横坐标，或全部四分位数、须与离群值数量；要求每个值能够滚动进入可点击的可见区域。
- 真实 Canvas 必须包含 3 个分量，结束渲染，无隐藏替代的错误。使用原生 `NSBitmapImageRep` 读取两份实际 Canvas PNG 的 sRGB 像素。
- 每份图像 41 个固定探针，其中 21 个正样本、20 个空白/多余图形反例控制；覆盖条形高度与间隙、点堆叠与间隙、箱体、须端与离群值位置，共 82 次实际像素检查。三种颜色来自真实初始色板 #0A84FF、#FF9500、#AF52DE。
- 用系统 NSSavePanel 首次保存 `Documents/StatisticalWorkflow.axiom`，关闭，再通过系统 NSOpenPanel 重开。逐条核对编辑器原输入和检查器；再次检查画布，要求保存与重开文件字节完全相同。
- `statistical_attachments.py` 只导出诊断 PNG、AX 文本和 `StatisticalUIResults.json`；拒绝任何 workspace 路径、重复文件、跨测试附件、错误哈希和已有输出。它绝不生成或替换 `.axiom` 文件。
- `verify_native_statistical_document.py` 仅使用实际打包的 CLI/MCP 的 `document.open` 和 `plot2d(document,blockID)`；保存每次原始请求/响应、stderr、退出码、进程 ID、实际版本、二进制 SHA、源码提交和 fingerprint，比较两接口完整结果，并检查文件前后哈希不变。

Python 读回校验器核对的是原生测试产生的像素观测、完整坐标清单、PNG 字节哈希与尺寸；它不声称再次执行过 PNG 像素分析。实际像素判定在 XCTest 内执行。固定探针也不等于整幅图像的所有像素或全部统计图能力已验收。

## 已执行的便携验证

实际源码 899eacb866f2d6fb8f5306ad279d2f3ef7cf39f5 在 [run 52954538300 / job 163952100800](https://github.com/airanluo-dot/Axiom/actions/runs/52954538300/job/163952100800) 成功完成。fingerprint 为 `bbc15fdea62ede8eb3e1ba5e014c710bac8974fa12fff344d7fd930e626bca9b`，执行前后工作区均无改动，真实 Git SHA 与 GITHUB_SHA 相同。

- 新统计验证器 7 个 Python 测试方法通过，失败、错误、跳过均为 0；其中覆盖真实数量门禁、跨测试附件、文档路径与样式、缺失/重定位/错色探针、摘要与文件绑定等拒绝条件。
- 既有 16 个附件传输控制、12 个旧证据测试方法和 21 个自动保存记录控制均通过。
- 2 个不可变旧 Mac 档案回放测试通过，只复核旧原件，不重新声明旧 UI 在新源码上通过。
- CI 实际核对原学生方法与全部旧 helper 源码未变，并解析新增/修改 Python 源码。

原始带时间戳日志与结构化摘要保存在 [Evidence/NativeStatisticalUI-Controls-899eacb.log](Evidence/NativeStatisticalUI-Controls-899eacb.log) 和 [Evidence/NativeStatisticalUI-Controls-899eacb.json](Evidence/NativeStatisticalUI-Controls-899eacb.json)。原 artifact 18325109122 为 3184 字节，GitHub 发布的 SHA256 为 `499b4ecc99029f585e8f45185dbaed22d70c3404430e200e8a4c33c275da7090`；本代理未另下载 ZIP，因此不把发布摘要说成独立下载校验。没有在本作业启动 Swift、产品 helper 或 App。

## 两条 XCTest 的严格门禁

`script/test_native_student_ui.py` 继续仅执行一次 build-for-testing 和一次 test-without-building，要求真实 xcresult 总数恰好 2、通过恰好 2、失败/跳过/预期失败均为 0。两份附件还必须分别绑定原学生方法和新增统计方法的精确 `testIdentifier`，零条或漏跑一条均失败。

原学生附件与读回失败仍计入总体失败，但其后继续独立统计附件/读回；新增统计失败也不能把原学生失败改为成功。两场景各自保存实际 currentStep、截图、AX 文本、文件和原始 helper 响应。过去只含 1 条学生测试的原件仍按其历史脚本/收据解释，不更新旧成绩。

## 命令与集成

便携控制只检查验证器的拒绝条件，不启动 App、Swift、CLI/MCP，不渲染、不保存产品文档：

```sh
python3 script/test_student_attachments.py
python3 script/test_native_student_evidence.py
python3 script/verify_native_student_document.py --self-test-autosave
python3 script/test_native_statistical_ui_controls.py --output artifacts/native-statistical-ui-controls/Results.json
```

`native-statistical-ui-controls.yml` 是该独立分支的只读 Ubuntu 控制作业。它保留实际源码 SHA、fingerprint、完整控制日志和结果；合成临时输入明确标记 `nativeUIExecuted=false`，不记作 Mac 成绩。

下一次统一 Apple Silicon / macOS 27 / Xcode 27 打包后，沿用一个入口即可：

```sh
python3 script/test_native_student_ui.py --app dist/Axiom.app --output artifacts/native-student-ui
```

无需再新增一次完整 Mac 构建步骤。主线程合并工作流时，将便携控制加入现有 portability 阶段，并继续保留 `artifacts/native-student-ui/*.json`、`*.png`、`*-accessibility.txt`、`Logs/`、`Documents/`、`Attachments/` 和 `StudentUI.xcresult/`。现有上传目录已覆盖新增统计证据。若需要独立复查实际保存文件：

```sh
python3 script/verify_native_statistical_document.py artifacts/native-student-ui/Documents/StatisticalWorkflow.axiom --binary-dir dist/Axiom.app/Contents/Helpers --ui-receipt artifacts/native-student-ui/StatisticalUIResults.json --output artifacts/native-student-ui/StatisticalReadbackRecheck.json
```

## 仍未验收

新增 Swift XCTest 尚待真实 Mac 编译、原生 AX 查询和系统面板行为；统计配置控件的实际交互/持久化、完整视觉审阅、真实 VoiceOver 使用、Finder 中实际选中正确 URL、用户物理体验以及完整 358 项范围均仍待验证。本初始渲染流程不点击“在 Finder 中显示”，收据明确写 `not-run`，不凭菜单存在或窗口打开宣称 Finder 验收。
