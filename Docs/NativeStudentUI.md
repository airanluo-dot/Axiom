# 原生学生贯通 UI 验证

## 已通过的原生键入流程

[Apple 测试原始记录](Evidence/Cloud-Student-cea46e9.json)对应
`cea46e9ae39b9e5369bbc7612ece83d8583f817b`，Build 64 开发配置，Apple Silicon
虚拟 Mac、macOS 27.0.1、Xcode 27.1。测试用可见输入框键入两式，查看两条曲线和已证明的交点
(−2,0)、(4,6)，经系统保存、关闭和打开面板重开，复查编辑器、交点和图像，最后再保存。
前后画布均为 532×354，像素探针各 19 项，PNG 哈希相同，提示区位于画布之外。
两套打包助手读回原件并独立验算，文档哈希保持不变。
[重开截图](Evidence/NativeStudent-cea46e9-Reopen.png)、
[原始记录与文档](Evidence/Cloud-Student-cea46e9.zip)、
[原始 xcresult 包](Evidence/Cloud-Student-cea46e9.xcresults.zip)均已保留。

运行 `python3 script/test_student_canvas_archive.py -v` 可以在本地核对原始包的
SHA256、XCTest 附件、两份画布、文档及原生助手的数学输出。
回放不重新执行 UI。原始执行只覆盖该提交的自动化键入场景。
图像识别、笔画识别、人工编辑体验和后续合并版本另行验证。

## 系统面板与原始附件的实测状态

[5cc1db4 的 Mac 执行](https://github.com/airanluo-dot/Axiom/actions/runs/52925381794)通过真实系统面板保存、关闭和重开。两次均有两条原始公式、两个精确交点及 19 项颜色与空白探针。内置的两个助手独立读回和复算通过。画布宽度由 490 变为 487，严格尺寸断言失败，后续显式保存检查还没有执行。保留该失败，不把辅助程序的通过结果作为界面验收。

当前路径将诊断放入内存并由 XCTest 附件传出，只有应用可经保存面板创建文档。当前打包器核对应用路径、保存路径、附件清单、包名、截图哈希及实际文件哈希。Xcode 会装饰附件文件名，两种历史编码都要求唯一匹配的测试身份及合法的序号和 UUID。旧版带文档的附件解码仅用于核对历史输出。当前路径的诊断白名单拒绝任何文档。小型证据包保留原始 JSON 附件，完整 xcresult 单独归档。

运行 `python3 script/test_student_attachments.py`、`python3 script/test_native_student_evidence.py` 和 `python3 script/test_native_student_artifact_replay.py --output <新目录>` 可检查 16 项当前格式控制、12 个历史格式测试及原始失败包。前两者是合成输入，第三项只能证明历史字节读回。原生工作流中 `student-ui-validation.yml` 测试开发配置，`student-ui-distribution.yml` 保留原分发配置专项，PR 的 `verify.yml` 还会实际执行原生分发验证。

## 历史记录及两种附件编码

Build 64 的真实 XCUITest已执行一项，应用前台启动后，在写入首份 `UIResults.json` 时出现 NSCocoaErrorDomain 513 / EPERM；尚未到公式输入、系统保存和重开。参见[原始结果](Evidence/Build64-StudentUIOriginal.json)及[实际日志](Evidence/Build64-StudentUITestOriginal.log)。下文最初接入和 Build 60 的自测描述均为历史记录。

Build 65 先把测试自身文件改到 `FileManager.default.temporaryDirectory` 的唯一子目录。teardown 通过公开的 `XCTAttachment(data:uniformTypeIdentifier:)` 保留原始 JSON、截图、辅助功能树及实际 UI 保存的文档。附件名为 `AxiomStudentUIEvidence`，使用 `public.json`。它只运输既有测试输出；文件路径、SHA256 和字节保持原样，不注入文档或期望答案。Python 导出与只读绑定已整合；导出目录包含原始 `Attachments/manifest.json`、证据附件和字节一致的文件副本。读回校验器重新解析原始附件，并检查 receipt、文档和 Canvas PNG 的真实字节绑定。本次改动尚未声称新原生执行通过。

应用和测试的权限配置不因此修改。原图形、交点、像素、系统面板、保存重开以及文件一致性检查均保留。完整 358 项目标和人工实机验收仍待完成。

公开 API 依据：[XCTAttachment 数据附件](https://developer.apple.com/documentation/xctest/xctattachment/init(data:uniformtypeidentifier:))、[标准临时目录](https://developer.apple.com/documentation/foundation/url/temporarydirectory)。实际行为须由新的 Mac 运行验证。

本接入验证一个真实用户流程：在可见公式编辑器录入
`y=(x²−4)/2` 和 `y=x+2`，查看同一 Canvas 中的两条曲线和检查器自动列出的
交点 `(-2, 0)`、`(4, 6)`，通过系统面板保存、关闭、重开，再由打包的 CLI/MCP
只读打开该文件。它不代替完整 358 项需求、识别、编辑器全功能、辅助功能、性能或
人工实机验收，也不构成发布许可。

## 当前事实

- 接续基础为已推送的 Build 58 / `1d0745ae81c70933db1561661dfa92bdc8ed5745`。
  原工程只有 `AxiomMac` 应用 target，原共享 scheme 的 `Testables` 为空。
- 新增 `AxiomStudentUITests` 原生 Xcode UI 测试 target 和独立共享 scheme。
  测试源码位于 `Tests/AxiomStudentUITests/`，进入原有源码指纹范围；没有将它登记
  为 SwiftPM 单元测试，也没有更改生成的版本配置。
- `DocumentGroup`、`NativeWorkspaceDocument`、公式编辑器、Canvas 和检查器保持
  原有产品路径。产品改动只有实际控件的 accessibility identifiers，以及将已有
  交点行/绘图诊断明确分组为可访问元素；没有测试启动后门、文件注入、替代渲染器或
  期望答案输入。
- 本次接入是在 Linux x86_64 环境准备的。**尚未编译、运行 Xcode UI target；
  没有原生截图、xcresult 或 UI 通过记录。** 下述共享 verifier 自测不改变这一事实。

## 已执行的共享校验器自测

`verify_native_student_document.py` 的真实 helper 自测使用一份明确标记的合成文件，
只用于检查校验器，不冒充 UI 保存结果。实际执行的是现有 **Build 60** 两个 helpers，
不是此 worktree 的 Build 58，也不是当时 root 正在准备的 Build 61。

- 二进制路径：主工作区 `.build/debug/{axiom,axiom-mcp}`，原始 SHA256、`--version`
  与每次进程的请求、响应、stderr、退出码保存在原始记录中。
- 对应只读源码 worktree：`Axiom-build60-source`，HEAD
  `0489f74e88410fa521866412c67fd53e39fbc659`；与 root 实际测试源码 `d82c75e`
  同树，源码指纹为
  `ee2411cc2437a2fbdc9421588ad637ae8e7ee1e28c79a1efed4686cbc0c61364`。
- 修正后每个协议完成 `document.open`、`analyze`、两次 `plot2d`，合计 8 次真实
  只读操作。每协议两条曲线各 65 个点逐点作独立有理数代回；两个交点作精确代回；
  CLI/MCP 原始结构一致；输入文件 SHA256 前后不变；`verificationIssues=[]`。
- 首轮校验器误把采样器固定的连续性范围说明当作失败。原始失败保留；修正只允许
  并保留这一条固定说明，任何额外绘图诊断仍失败。产品数学结果没有因此修改。
- 原始记录：
  [NativeStudentUIReadbackSelfCheck-Build60.json.gz](Evidence/NativeStudentUIReadbackSelfCheck-Build60.json.gz)。
  该包的 `nativeUIExecuted` 为 `false`，没有 UI 截图或伪造的 UIResults。

## 真正执行的界面操作

`StudentWorkflowUITests.testTypedCurvesIntersectionsSaveAndReopen` 在独立测试进程中
使用 `XCUIApplication(url:)` 启动指定的已打包应用，测试 target 不导入 Axiom 数学或
文档模块，也不直接调用计算引擎。

1. 使用真实“新建”命令创建文档；从工具栏“插入 → 二维图像”新增两个内容块。
2. 在标题字段录入“学生抛物线”和“学生直线”；打开现有“源表达式”按钮，向实际
   `NSTextView` 键入两条 Unicode 表达式。没有设置模型对象或把字符串写入文档文件。
3. 选择抛物线，等待原有检查器 `analyze` 结束。检查精确交点与“已证明”标记，并通过
   滚动将两行实际带入视野。检查器计算错误、报告缺失、交点缺失或不完整都会失败。
4. 检查实际 Canvas 有两个渲染分量，保存真实 PNG。另按两个独立方程投影到截图坐标，
   对抛物线 8 个位置、直线 7 个位置和 4 个背景对照位置逐点检查蓝色抛物线、橙色直线及背景，验证没有错用另一条曲线的颜色。
   坐标不是提供给产品的输入。默认视口/颜色之后还须从保存文件只读核对。
5. 调用系统 Save 面板，通过“Go to Folder”定位本次空的输出目录，保存新文件；
   关闭文档，再通过系统 Open 面板选中同一文件重开。
6. 再次逐一选择两块并读取可见源编辑器，核对原始 Unicode；再次检查交点、绘图诊断
   与 19 个像素位置，保存第二张 Canvas PNG。读回编辑器不得重写文档字节。

原有绘图提示明确说明有限采样不能证明连续性。测试保留并核对两个带内容块标题的
原文说明；它不会删除提示，也不会忽略额外错误。像素位置避开底部提示覆层；所需
可见 Canvas 至少为 180 × 350 点。前后 PNG 哈希是否相同也会记录，但 hover 标记、
窗口栅格化等差异不等于数学图像改变，因此不把 PNG 字节相等当作唯一判据。19 个
位置不覆盖每个像素，完整视觉复核始终单列为 `pending`，需要查看真实截图。

## 在已有授权 Mac 上运行

要求 Apple Silicon、macOS 27、Xcode/SDK 27 和已登录、可交互的图形会话。使用
已有授权测试账户/CI GUI 会话；首轮 Xcode UI 自动化权限若尚未授权，应按系统提示
完成授权并保留失败记录，不修改 TCC 数据库或绕过系统控制。本 runner 不连接外部
机器，不申请新资源，不终止用户其他 Axiom 进程；检测到已有同名进程会直接失败。
请在独立 GUI 会话运行，保留足够窗口空间，并避免同时操作桌面。

先按仓库既有说明准备原生依赖、字体、真实模型和打包应用。`package_app.sh` 会按
唯一版本源生成配置；UI runner 自身不会更改版本。打包步骤不能被“UI 只输入文字”
当作理由跳过，否则实际包及资源状态失真。

```sh
python3 script/build_native_math.py --check
python3 script/verify_swiftmath.py
./script/package_app.sh debug
# 此时不要先以 build_and_run.sh 启动一个会与 UI runner 冲突的 Axiom 进程。
python3 script/test_native_student_ui.py \
  --app dist/Axiom.app \
  --output artifacts/native-student-ui
```

输出目录必须不存在。复跑使用新目录，保留首轮结果。runner 使用本轮输出目录下的
独立 DerivedData 构建测试 bundle；不会把测试产物写入 `.native-math`。它对生成的
真实 `.xctestrun` 只登记本次 app/输出路径，并显式绑定打包 app；测试输入仍来自
可见编辑器。测试 runner 使用 ad-hoc 签名，不声明 Developer ID 或公证。

```sh
# 可在 Linux 执行；它只检查若干工程/scheme 引用，不代表 Xcode 解析或编译。
python3 script/test_native_student_ui.py --check-configuration

# 单独重做已由真实 UI 保存的文件的只读检查；不创建/改写该文件。
python3 script/verify_native_student_document.py \
  artifacts/native-student-ui/Documents/StudentWorkflow.axiom \
  --binary-dir dist/Axiom.app/Contents/Helpers \
  --source-root . \
  --ui-receipt artifacts/native-student-ui/UIResults.json \
  --output artifacts/native-student-ui/ReadbackResults-rerun.json
```

`--source-root` 必须指向 helpers 对应的实际源码，不能拿当前已前进的工作区版本
解释旧二进制。两个脚本对 Git 使用逐命令 `-c safe.directory=<实际ROOT>`；不会
修改用户全局 Git 配置。

## 证据与失败行为

- `NativeStudentUIResults.json`：真实源码 SHA/指纹、版本、app/CLI/MCP 哈希、OS、
  Xcode/SDK、硬件型号/内存、命令退出码、原始日志路径和整体结论。
- `UIResults.json`：仅由实际执行的 XCTest 写入；完成步骤、前后文件哈希、实际交点
  标签、前后 Canvas 像素检查与图片哈希。测试没有运行时，不会伪造这份文件。
- `Build.xcresult`、`StudentUI.xcresult`、`Attachments/`：实际构建/测试产物，
  XCTest 截图/辅助功能树附件一律 `keepAlways`。
- 编号 PNG 与 `*-accessibility.txt`：真实编辑、系统保存/打开面板、重开、Canvas
  与失败时状态。失败截图只在真实应用已启动时产生。
- `ReadbackResults.json`：每次真实 CLI/MCP 进程的原始请求与响应、独立数学复核、
  采样曲线完整数据、保存文件的前后哈希。只允许 `document.open`、`analyze`、
  `plot2d`，没有文档写操作。

原生测试失败后，只要系统文档写入器已经产生文件，runner 仍继续独立只读诊断，
但整体保持失败。没有文件时，CLI/MCP 不得补建；没有实际 UI receipt 或 xcresult
时，不能以 `xcodebuild` 零测试退出成功冒充贯通通过。非 Mac 上正常运行会返回
失败并明确 `uiTestExecution=not-run`，只有 `--check-configuration` 是静态检查。

## 仍待真实 Mac 验证的具体风险

- 新 UI target、ad-hoc XCTest runner 与所选 Xcode 27 SDK 的真实编译和签名行为。
- macOS 27 的系统面板可访问名称/角色，尤其 Save As 字段和 Go 按钮，以及中文
  文档界面下的英语系统面板参数是否按预期生效。
- SwiftUI toolbar picker、原生源编辑器、检查器滚动与诊断覆层的实际 AX 层级。
- Unicode 合成键盘输入、窗口布局/Retina 缩放和真实 Canvas 截图像素位置。
- 上述测试真实执行后的截图人工复核；语音、触控板、IME、识别和其他全部验收范围。

这些是待运行事项，不是测试豁免；失败应修复/复跑并保留原始产物。

## 使用的 Apple 公开接口依据

- [XCUIApplication](https://developer.apple.com/documentation/xcuiautomation/xcuiapplication)：
  创建指定文件 URL 的应用代理、启动和监测真实应用。
- [typeKey(_:modifierFlags:)](https://developer.apple.com/documentation/xcuiautomation/xcuielement/typekey(_:modifierflags:)-9ubn)：
  实际键盘组合键。
- [XCUIScreenshot](https://developer.apple.com/documentation/xcuiautomation/xcuiscreenshot)
  与 [XCTAttachment](https://developer.apple.com/documentation/xctest/xctattachment)：
  实际 UI 截图和保留附件。
- [NSBitmapImageRep.getPixel](https://developer.apple.com/documentation/appkit/nsbitmapimagerep/getpixel(_:atx:y:))：
  位图像素坐标原点在左上，供截图的独立坐标检查使用。
- [TN2339](https://developer.apple.com/library/archive/technotes/tn2339/)：
  `build-for-testing`、`test-without-building` 的命令行流程。
- [Xcode 16.3 Release Notes](https://developer.apple.com/documentation/xcode-release-notes/xcode-16_3-release-notes)：
  `xcresulttool get test-results summary`、`export attachments` 等公开命令。

已核对公开接口文档不等于已核对本机 Mac SDK；本次 Linux 环境没有 Xcode SDK。

## 云端分支的两条曲线颜色和文件验证

新文档为前两个二维图形分别分配 `#0A84FF` 和 `#FF9500`。测试仍检查原来的
全部 19 个位置，每处分别断言蓝色和橙色描边是否存在。两条曲线必须分别显示
正确颜色，背景处两种描边均须缺失。只读脚本还核对文档中的颜色、每个采样
位置、曲线类型和文档内容，并由实际 CLI 与 MCP 分别比较按内容块自动发现的
交点和显式指定的交点。上方 Build 60 的历史自测使用旧版本的默认样式。

## 附件传输的独立控制

`python3 script/test_native_student_evidence.py` 执行十二个方法及其子例，验证原始字节保留、失败/未保存情况、路径越界、重复项、损坏的 base64/长度/哈希、已有文件保护，以及原始附件与读回副本的绑定。这些是明确标注的合成运输控制，不执行产品或 UI。真正的 XCUITest 仍必须恰好执行一项、无跳过、无预期失败，并完整通过原有数学和保存重开断言。

专用 `.github/workflows/student-ui-distribution.yml` 在同一源码上分别运行 Linux 传输控制和已有 xcode-27 Runner 的真实 ARM64 打包与 UI 流程。只有诊断和测试结果上传；安装包不在验收前发布。

## Build 65 原始失败与附件命名

`820f5017` 的实际 XCUITest 因 Unicode 输入重排失败，证据附件已生成。Xcode 将显示名增加 `_0_<UUID>.json`，旧导出器未识别。`python3 script/test_native_student_artifact_replay.py` 读取仓库原始 ZIP，核对 SHA256，保留失败 receipt/截图原字节，确认未制造文档。该命令仅回放历史证据，不运行或通过 UI。下一次原生验证仍须检查真实输入、两交点、19 个像素位置和保存重开。
