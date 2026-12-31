# Build 67 Mac 原 XML 与逐项回执核验

本页补齐 [Build 67 总记录](Verification-Build67-167527a.md) 中此前未取得的 Mac XML 和主要逐项回执。目标运行仍是 [52951897364 / Mac job 163943342003](https://github.com/airanluo-dot/Axiom/actions/runs/52951897364/job/163943342003)，实际 sourceCommit 为 `167527a95b0ff98939e7d5c4b440c1e97d31e1d1`，sourceFingerprint 为 `f2b2b3e7f0f71b0a791c0d9545622d268e8f30559d60d92a74d9730e803bf94b`。没有执行新测试、重跑 CI 或启动 Mac。

## 读取来源及其边界

仓库文件 `Docs/Evidence/Cloud-Native-167527a.zip` 固定在提交 `8342ae7196e85473b8ede6614d98e3c2328395ce`，Git blob 为 `8863ab9002450d7064c50543ff659fcb89a61c4f`。实际读取 15,440,700 bytes，SHA256 为 `c8663f4de9f671e3fa7da1b4da685173046203aa6101fb8543935daa5d13e4ad`，含 505 个成员。

它是仓库保存的重打包证据集合，不能与原 GitHub artifact 18327076082 的 20,089,599 bytes / `91c522e616e3c45a17401c2fc4ba5aa8b3a7655a0e44f992df7b3f43098ea9f6` 混为同一 ZIP。同行 JSON 记录了四份原下载产物的摘要与重新下载校验结果；本次没有独立重新下载这四份原 ZIP，而是对仓库集合及其选定成员进行了读取核验。原 API 元数据、完整 job 日志以及成员中独立记录的 commit/fingerprint 构成对应关系，记录中没有声称重新打包改变了数学成绩。

整个 base64 读取两次返回 Transport closed。随后使用 GitHub 文件工具正式支持的 start_line/end_line，按固定 blob 分六段读取 343127 行，重组后核对字节数并计算 SHA256；没有使用越权外域或新运输 CI。解压仍采用已固定来源的 pako 2.1.0，验证成员长度与 CRC32，再对原字节计算 SHA256。20 个选定原件的摘要、大小及库版本记录在 [MemberIdentities.json](Evidence/Build67-167527a/Mac/MemberIdentities.json)。

## 原生测试：失败原样保留

| 原件 | bytes | testcase / 唯一身份 | failure | error | skipped |
| --- | ---: | ---: | ---: | ---: | ---: |
| [native-tests.xml](Evidence/Build67-167527a/Mac/native-tests.xml) | 226740 | 1410 / 1410 | 8 | 0 | 0 |
| [native-tests-swift-testing.xml](Evidence/Build67-167527a/Mac/native-tests-swift-testing.xml) | 19683 | 135 / 135 | 0 | 0 | 0 |

两份 XML 的实际元素数量与其所有 testsuite header 一致。135 个 Swift Testing testcase 来自合并文件中实际的 54、1、80 及零测试 suite，不是把多次日志摘要盲目相加。

8 个 failure 元素分别属于原来 2 个 NativePointReadoutTests、5 个 DocumentListingTests 和 1 个 DocumentListScopeTests；方法名与完整 job 日志一致。XML 中的 failure 只有通用 message，不能从它们反推断言细节。[原 native-swift-tests.log](Evidence/Build67-167527a/Mac/native-swift-tests.log) 保存全部 **110 条断言失败**：点坐标 99、文档列举 9、作用域列举 2。移除完整 job 日志每行自带的 GitHub UTC 时间戳后，110 条断言文本及顺序完全一致；两份原日志内容均未修改。

32 次点坐标 AX 记录仍全部 `visited=1`、`readouts=[]`。原生 host 回执明确 `identifiedHostActuallyUsed=true`、9 个实际 host 进程、`swiftTestExitCode=1`、`exitCode=1`。不能因为 host 被成功识别而把测试失败改为通过。

检查的 505 个成员中没有 NativeMethods.json；本次不补造该文件，也不声称具体方法/SVG gate 已成功执行。详见 [VerifiedSummary.json](Evidence/Build67-167527a/Mac/VerifiedSummary.json)，其中保留全部原断言文本。

## 64 项参考脚本及复数

[原 Mac 聚合回执](Evidence/Build67-167527a/Mac/protocol/ReferenceSuiteResults.json) 记录 64 个唯一脚本全部 exitCode=0，名称与顺序匹配对应源码注册，worktreeChanges=[]，commit/fingerprint 均为本次运行。

| 逐项复数回执 | 原生参考 | 原生控制 | CLI | MCP |
| --- | ---: | ---: | ---: | ---: |
| [双曲函数](Evidence/Build67-167527a/Mac/complex/ComplexHyperbolicResults.json) | 98/98 | 11/11 | 94/94 | 94/94 |
| [初等函数](Evidence/Build67-167527a/Mac/complex/ComplexElementaryResults.json) | 140/140 | 11/11 | 140/140 | 140/140 |
| [四则运算](Evidence/Build67-167527a/Mac/complex/ComplexArithmeticResults.json) | 本回执无该分组 | 本回执无该分组 | 36/36 | 36/36 |

这些是当前原件中的数量，不沿用 Build 55 的 75/77 或 72/74。完整固定输入、响应、引用值及二进制身份保留在原 JSON 中。

## 识别与原始笔画

[打包识别](Evidence/Build67-167527a/Mac/formula-recognition-bundle/Results.json) 与 [校准断网识别](Evidence/Build67-167527a/Mac/native-offline/recognition/Results.json) 分别记录同一组以下检查，均 passed：

- 六个图像样本经 CLI/MCP 两接口共 12 项识别；四个单公式样本的结构/求值共 20 项检查。
- 一份原始笔画经两个接口共 2 项 drawing 识别、4 项数学检查。
- 默认共享笔画路径经两个接口共 2 项识别、4 项数学检查、2 项显式程序化纠错检查。
- 两接口各一次有界 incomplete 请求，共 2 项检查。

共享笔画候选的实际来源为 `coreml-formula-drawing`；两接口都记录 `pencilKitWholeTextReturned=false`、`coreMLSupplementUsed=true`。程序化纠错保留原候选，回执明确 referenceWasRecognitionInput=false。这些不是 12 张不同图片，也不等于 PencilKit 完整文本成功、真实用户手写准确率或手写 UI 验收；原回执中的 handwritingAcceptance、generalRecognitionAccuracy、physicalAcceptance 均为 not-established。

[独立手写诊断](Evidence/Build67-167527a/Mac/handwriting-diagnostics/Results.json) 是 11 个实际命令完成、failures=[]，仍明确 fullRecognitionAcceptance=not-established。

## 学生原生贯通与分发

[NativeStudentUIResults.json](Evidence/Build67-167527a/Mac/native-student-ui/NativeStudentUIResults.json)、[UIResults.json](Evidence/Build67-167527a/Mac/native-student-ui/UIResults.json) 与 [ReadbackResults.json](Evidence/Build67-167527a/Mac/native-student-ui/ReadbackResults.json) 指向同一源码。原 xcresult 摘要为 1 个 XCUITest 通过、0 失败/跳过。原 UI 回执保留输入 `y=(x²−4)/2`、`y=x+2`，保存前与重开后的交点均为 (-2,0)、(4,6)，canvasPNGHashesEqual=true；保存重开后的文档 SHA256 同为 `6e75dfd915c98293ac6f8386d33151929a2d65115842da2ed2b01318301d1f37`。

只读 CLI/MCP 回执的 documentMutationOperations=[]、文档前后摘要一致、两个接口结果一致。点拖动/键盘移动/撤销重做及自动保存也保留其原回执；自动保存回执的 SHA256 与 UI 所引用摘要一致。这不抵消另两项 NativePointReadout AppKit 测试的实际失败。

环境实际为 **Darwin arm64、macOS 27.0.1、Xcode 27.1、VirtualMac2,1**，physicalMacAcceptance 与 fullVisualReview 仍 pending。不能将虚拟 Mac 上的自动化视为真实物理 Mac 的验收。

[BuildManifest.json](Evidence/Build67-167527a/Mac/distribution/BuildManifest.json)、[Inspection.json](Evidence/Build67-167527a/Mac/distribution/Inspection.json) 和原 SHA256SUMS 已保存。检查回执指向实际 ARM64 原 app、DMG、ZIP，并记录三者应用树摘要相同；其 manifest/checksums SHA256 与本次读取的原字节一致。签名为 **ad-hoc**，notarized=false，physicalMacAcceptance=pending。本次没有取得或发布安装包，也不把构建校验等同于可发布结论。

## 仍未成立的结论

[StageReceiptSummary.json](Evidence/Build67-167527a/Mac/StageReceiptSummary.json) 汇总逐项原回执，但不新增任何验收通过。完整 xcresult 二进制、所有截图和大型原生格式输出没有在本次内存读取中重新作视觉/内容检查；这些限制与“没有实际运行过该步骤”不同。

原运行整体仍 failure；八个失败方法、后续产品更改的 Darwin 回归、完整 358 项范围和真实物理 Mac 验收仍需按原任务标准推进。该证据补充只修改 Docs，不引入任何 Beta 范围或 physical Mac 豁免，也不触发新 CI。
