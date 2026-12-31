# Build 67 原始运行核验记录

## 归档后补充

[完整 Mac 复核记录](Evidence/Cloud-Native-167527a.json)已核对三份 Mac 原始 ZIP 的长度与 SHA-256。
[保留的原件](Evidence/Cloud-Native-167527a.zip)含原生 XML、识别结果和学生 UI 附件。
XML 给出 1,410 项 XCTest 中 8 个方法失败，135 项 Swift Testing 均通过。三份 Linux 原件
已与 [原始压缩包](Evidence/Cloud-Portable-167527a.zip) 内的文件逐字节核对。
下文保留独立日志复核时的观察和当时尚未取得的资料。当前发布条件见
[Beta 1 试用标准](ReleaseValidation.md)，不以任何旧成绩认证新版本。

## 早期独立日志复核

本次运行 [52951897364](https://github.com/airanluo-dot/Axiom/actions/runs/52951897364) 已结束，整体 **failure**。Linux job [163943342659](https://github.com/airanluo-dot/Axiom/actions/runs/52951897364/job/163943342659) 为 success；Mac job [163943342003](https://github.com/airanluo-dot/Axiom/actions/runs/52951897364/job/163943342003) 为 failure。此前“Mac 仍在运行”的中途记录由本页更新，原始 API 快照保留。

## 源码与证据身份

- PR #1 head：`7eb6bee628b1bf4382f511b72743296cc3e4f353`，版本 0.1.0 Beta 1 / Build 67。
- 实际检出 PR merge：`167527a95b0ff98939e7d5c4b440c1e97d31e1d1`。
- 两者整棵 Git tree 均为 `23085132393f66832729efee08b3b72f9c79e4a5`，Sources tree 为 `cee5476ef13fdcf0c907822540fb4ae4b39269a2`。身份原件见 [SourceIdentity.json](Evidence/Build67-167527a/SourceIdentity.json)。
- 原 Linux 聚合回执的 sourceFingerprint 为 `f2b2b3e7f0f71b0a791c0d9545622d268e8f30559d60d92a74d9730e803bf94b`，worktreeChanges 为空。
- 当前运行不包含文件组织产品 `846bccc54b91521402d7b5e6a746bdad00cb0829`。其 37 项 XCTest、CLI/MCP 各 36 项请求来自另一已保存运行，不计入 Build 67。

## Linux：已核验原 XML 和聚合回执

[原始完整日志](Evidence/Build67-167527a/Linux/Job.log) 记录 Swift 6.2.4、x86_64、实际依赖缓存命中、固定原生数学依赖检查，以及 SwiftMath 1.8.1 的固定源文件/资源和两处可逆补丁核验。以下数量来自原 XML 的 testcase、failure、error、skipped 元素及唯一方法身份，与 suite header 逐项一致：

| 原件 | testcase / 唯一身份 | failure | error | skipped |
| --- | ---: | ---: | ---: | ---: |
| [portable-tests.xml](Evidence/Build67-167527a/Linux/portable-tests.xml) | 1371 / 1371 | 0 | 0 | 0 |
| [portable-tests-swift-testing.xml](Evidence/Build67-167527a/Linux/portable-tests-swift-testing.xml) | 75 / 75 | 0 | 0 | 0 |

[ReferenceSuiteResults.json](Evidence/Build67-167527a/Linux/protocol/ReferenceSuiteResults.json) 保存 64 个互不重复的实际参考脚本，全部 exitCode=0、passed=true。脚本名称及顺序与本次源码 `script/run_reference_checks.py` 完全一致；其中包含复数双曲/初等/四则、列表控制、圆弧、圆锥变换、几何测量/约束/线性投影、文档列举和学生贯通脚本。详见 [VerifiedSummary.json](Evidence/Build67-167527a/Linux/VerifiedSummary.json)。这里没有把 64 个脚本当作 64 项需求验收。

日志中对历史 UI 产物的回放明确标明未执行本次原生 UI；它及模拟传输校验均不算当前 Mac 的 UI 运行。

## Mac：保留全部实际失败，独立步骤继续执行

[完整 Mac 原日志](Evidence/Build67-167527a/Mac/Job.log) 为 2,108,995 UTF-8 bytes，SHA256 为 `80bf8f57af28af51fe3a22c894971965fb40bc98361547072a17366a58fd6a33`。Git blob 为 `98041524e1f323d3dca13f7d9be2daa16f5ad7ca`。[最终 job/step API](Evidence/Build67-167527a/Jobs.final.json) 中唯一失败步骤为 22「Mathematical and document correctness」。

完整日志明确包含 **8 个失败 Test Case、110 条断言失败**。这两个数字分别指测试方法与断言，不能互换。随后已从仓库保存的 Mac 证据集合独立读取两份原 XML：XCTest 为 1410 个唯一方法、8 个 failure 元素、0 error/skip；Swift Testing 为 135 个唯一方法、0 failure/error/skip，与所有 suite header 一致。原 XML 的 failure 元素只有通用 message，110 条断言来自原始日志。详见 [Mac 原件核验补充](Verification-Build67-167527a-Mac.md)。

| 失败范围 | 失败方法 | 断言失败 |
| --- | ---: | ---: |
| NativePointReadoutTests | 2 | 99 |
| DocumentListingTests | 5 | 9 |
| DocumentListScopeTests | 1 | 2 |

两项点坐标测试为 `testHostedPointReadoutHasNativeAXLabelValueAndSelectableCoordinates` 与 `testHostedPointReadoutPreservesUpdatedNamesSignedZeroAndFullPrecision`。32 次原始 `AXIOM_NATIVE_POINT_READOUT_AX` 记录均为 `readouts=[]`、`visited=1`。第 16 行失败一次，第 23/24/25 和 58/59/60 行各失败 16 次；第 33 行原生选择复制返回 false，第 34 行剪贴板文本为 nil。不能据此声称 AX 标签、值或更新后的读出已通过。此前只观察末尾片段所得的较窄摘要由完整日志纠正，原失败未删减。

五项 DocumentListingTests 分别涉及非递归、递归、隐藏项、文件符号链接、正在写入而不解码的普通文档；DocumentListScopeTests 的 `testOnlyUsableAliasesAreReturnedAndDepthIsExplicit` 也失败。日志中路径差异为实际 `/private/var/...` 与期望 `/var/...`。完整方法名、原日志行号和断言分组见 [FinalLogSummary.json](Evidence/Build67-167527a/Mac/FinalLogSummary.json) 与 [LogObservations.json](Evidence/Build67-167527a/Mac/LogObservations.json)。该差异需要按路径契约处理，不能仅替换字符串或放宽断言。

同一 Mac 运行的其余独立步骤没有被该失败阻断：

- 调试应用构建/启动、ARM64 分发构建、只读挂载 DMG 并检查实际 ZIP/app/helpers 的步骤结论均为 success。
- 隔离原生笔转换/栅格化步骤为 success；原日志明确记录栅格方向测试通过。识别负向控制中预期的 missing-file/model 失败诊断不能另算为进程崩溃或验收失败。
- 64 个真实 CLI/MCP 参考脚本在 Mac 原日志和现已读取的聚合 JSON 中全部 exit 0，名称及顺序与本次注册一致。逐项复数回执确认双曲函数原生 98/98（另有 11/11 控制）、CLI/MCP 各 94/94；初等函数原生与两个接口各 140/140（原生另有 11/11 控制）；四则运算两个接口各 36/36。没有套用旧 run 的案例数量。
- 原生 PNG/PDF 双向交换在日志中报告 12/12，sourceCommit 明确为本次 merge，nativeRenderingExecuted=true。
- 移动后辅助程序检查通过；校准后的断网 relocation 与 formula recognition 运行均报告 passed=true、networkPolicyCalibrated=true、commandExecuted=true。
- 打包公式识别和校准断网识别的原回执均已读取：6 个图像样本经两个接口共 12/12 识别检查、20/20 数学检查；1 份原始笔画经两个接口共 2/2 drawing 识别及 4/4 数学检查。默认共享笔画路径也有 2/2 识别、4/4 数学和 2/2 显式程序化纠错检查。共享路径候选来源为 coreml-formula-drawing；PencilKitWholeTextReturned=false、CoreMLSupplementUsed=true。不是 12 张图片，也不构成手写或通用 OCR 整体验收。
- 手写隔离诊断记录 11 个命令完成、failures=[]，同时明确写出 `fullRecognitionAcceptance: not-established`。
- 原始学生输入、保存、重开及只读 CLI/MCP 的原 UI/读回回执现已读取并核对源码身份：1 个 XCUITest 通过；两条表达式、交点 (-2,0)/(4,6)、保存重开后的文档 SHA 和画布 PNG SHA 一致。只读回执的 documentMutationOperations=[]、跨接口结果相等。环境为 VirtualMac2,1，physicalMacAcceptance 与 fullVisualReview 仍 pending；原生自动化通过不等于真实实机验收。
- 被跳过的步骤仅是两个依赖/公式源缓存保存步骤；该信息不等同于 XML 的测试 skipped 统计。

## 原产物身份与读取方式

以下为原运行 API 提供的四个产物，最终元数据见 [Artifacts.final.json](Evidence/Build67-167527a/Artifacts.final.json)：

| Artifact ID | bytes | SHA256 |
| --- | ---: | --- |
| 18324827190（Linux） | 3424721 | `e1e032eab4d962801a46762beeb8d240f3e2f0c2ded3a51d472c65f2fe19d7db` |
| 18327076082（native evidence） | 20089599 | `91c522e616e3c45a17401c2fc4ba5aa8b3a7655a0e44f992df7b3f43098ea9f6` |
| 18327240804（native format） | 7474556 | `3de9e3dd43eededc0f02111ee5d429fc4577c5f51806a0507a86e4f838ba70ab` |
| 18326536982（native xcresults） | 18526245 | `e97c27b7367be7caa9e46f97487759101b3bf116206f02e8a02beec4ebb3b65a` |

Linux 的 [仓库原 ZIP](https://github.com/airanluo-dot/Axiom/blob/6f5ea70c63a34dd51fd46c1065042375c881d0fa/Docs/Evidence/Cloud-Portable-167527a.zip)（blob `ae641d7de0a2b2a2d4f7f2e32a49677b67a048cb`）通过 GitHub 文件工具按 base64 读取。在内存中独立计算得到完全相同的字节数和 SHA256，随后从 320 个成员中只解出上述两份 XML 和一份参考 JSON。成员长度和原 ZIP CRC32 全部一致；保存的原内容没有重排或清除失败。

只读解压使用官方 [pako 2.1.0 固定提交](https://github.com/nodeca/pako/tree/3c06216518c259b569a5168dee867e6dabbe5160) 的未修改 `inflateRaw` 与 CRC32；SHA256 使用官方 [js-sha256 0.11.0 固定提交](https://github.com/emn178/js-sha256/tree/dbb7a10027ee30304116a9ff8d8b810e0d1e6c7f)。固定源文件、Git blob、源码 SHA256、许可证及实际控制结果保存在 [EvidenceReadback.json](Evidence/Build67-167527a/EvidenceReadback.json)。这些库只用于本次内存读证据，没有引入产品依赖、网络运行时或自制 DEFLATE 实现。

此前仅一次 [Ubuntu 只读运输运行 52958162708](https://github.com/airanluo-dot/Axiom/actions/runs/52958162708) 的实际结论为 cancelled，没有产物；日志工具返回 Transport closed，取消原因未知。详见 [ReaderOutcome.json](Evidence/Build67-167527a/ReaderOutcome.json)。它没有完成原件运输，之后没有再启动 reader、产品测试或 Mac。随后发现仓库已保存 [Cloud-Native-167527a.zip](https://github.com/airanluo-dot/Axiom/blob/8342ae7196e85473b8ede6614d98e3c2328395ce/Docs/Evidence/Cloud-Native-167527a.zip)。该集合为 15,440,700 bytes、SHA256 c8663f4de9f671e3fa7da1b4da685173046203aa6101fb8543935daa5d13e4ad，含 505 个成员，和原 GitHub native artifact 的 20,089,599 bytes 不同。使用同一固定 pako 路径，按官方文件工具支持的 base64 行范围读取并核验所选原 XML/日志/JSON 的长度、CRC32、SHA256 与源码身份；不将重打包集合冒充原 artifact 的同字节下载。完整 xcresult 及所有图像/PDF 二进制未在本次读证据中重新解析。

## 接续边界

后续云端 `829ca2c6d487a34510810de74d649a7f116d7e5d` 已改变列举契约：先按解析后的目录验证作用域，再以用户选择的目录名返回条目；`DirectoryListingRoot` 同时服务文档与目录列举。该产品更改及新增别名控制应保留，不能以旧的 realpath fixture 方案覆盖。本页只保存 Build 67 原失败，不声称新契约已通过 Darwin。

本次保留原始失败和相应核验材料。[独立 Mac 复核](Verification-Build67-167527a-Mac.md)记录相同来源的文件摘要。发布要求请以[当前试用标准](ReleaseValidation.md)为准。
