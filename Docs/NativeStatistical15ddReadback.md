# 15dd 原生统计失败与 dfcf Linux 原件读回

本记录只读取现有 GitHub 归档。没有启动新的 CI、Mac 或产品测试，也没有修改计算结果、UI 断言、覆盖清单或发布门槛。原始完整 358 项和物理验收仍待完成。

## 15dd：原生两项实际执行，一项通过、一项失败

原运行：[52966194388](https://github.com/airanluo-dot/Axiom/actions/runs/52966194388)，job 163990760288；源码 `15dd39baeabaf5cbe8fde2f2eae1f951bbecc84a`，指纹 `a0d06149f64d2fb350318773ad6d9f09224887e3bb31746698dd422c7f80ce01`。真实环境为 ARM64、macOS 27.0.1、Xcode 27.1、SDK 27.0。

原 xcresult summary 为 2 个方法实际执行、1 通过、1 失败、0 跳过、0 expected failure。原学生曲线、多窗口、点交互、自动保存、真实复制与只读 CLI/MCP 路径通过；这不能代替尚未通过的统计场景。

`StatisticalUIResults.json` 原样记录 `currentStep=input-1`，错误为 `The visible statistical summary differs at binCount`。输入为：

```text
histogram([-7,-7,-7,-6,-6,-5],1/2)
```

原 `stat99-final-ui-state-accessibility.txt` 和 `stat-failure-accessibility.txt` 都暴露了 `workspace.analysis.statistical.binCount`，其 **value 为 5，无 label，并带 Disabled**。相邻真实节点分别为类型 `直方图 / Histogram`、观测值 6、组距 0.5、纵轴 `频数`，也以 value 暴露。原 stat99 PNG 可见完整输入和实际直方图。这里证明了原测试读取的 AX 字段与真实暴露形式不同；不把缺失的名称语义、未继续的统计设置、保存重开和图像检查记为通过。

manifest 唯一绑定 `StudentWorkflowUITests/testTypedStatisticalPlotsSaveAndReopen()` 的原 envelope 为 `96356AE4-6C9E-4780-BF88-C1F97E533F49.json`，851,298 字节，SHA256 `8ad3f80acce3a02b24735f703a19cbda94e76b37dbff4b4cc4bbdc77dde481f5`。全部 7 个内嵌文件均重新解码并逐 SHA256 核对。两份完整失败/最终 AX 文本和截图另存 `Decoded/`，与原 envelope 字节一致。其余原始 JSON、完整 test-without-building 日志、xcresult summary 和 manifest 均在 [证据目录](Evidence/NativeStatisticalUI-15dd39b/)。

### UI 归档的来源边界

官方 artifact 18331607342 为 16,567,341 字节，官方 SHA256 `2e7cd22378aac5a413039d908fa4be4eaa9bccee8bcce8442b1e92dc30fa00c8`。本次未重新下载这个完整 ZIP。

本次读取并核验的是外部提交 `a69bcfdc99dcaf49ec16880004b7a2e6daa4f4a3` 已保存、在 `95e092cd962ea1777644065ae6b757585a9f93f7` 读取的原件子集：5,584,837 字节、SHA256 `ea42467d2f64656338e5d17c3a8bfc4ad255b03bebee986658a0f43ec68e9f25`。保留的 `OriginalSubset.zip` 复用完全相同 Git blob `2f0ae3be8df2ef69f192fb06d6486c063ad1382d`。所选原成员哈希均与其来源清单一致；不能据此宣称本线程重新核验了完整 UI 官方 ZIP。子集中不存在 `StatisticalSettingsUIResults.json`，原 runner 也明确报告统计及设置流程未完成。

## dfcf：GitHub Linux 原始 XML 和接口回执

原运行：[52969460666](https://github.com/airanluo-dot/Axiom/actions/runs/52969460666)，Linux job 164001574937。PR head 为 `861d4dd51c7971f2a048a3c1a595f844d291171a`，实际 checkout 和原接口回执源码为 `dfcf04b3da8732e7de907b6d02b6f6e48f7bea7c`。两者树相同，源码指纹为 `88fecb0ded791ed14a20bf71fd86a11d695aecfce5a265d3669670dfc78fe6e7`，原回执 `worktreeChanges=[]`。

这里的 `OriginalCoreArtifact.zip` 是完整官方 artifact 18332511202 的原字节。独立核验结果为 3,759,473 字节、SHA256 `1cdc6dd5cb39e0a0b1325033b65c500bb9c999fc6ef46cd2840ff7f59003a1ae`，与实际 GitHub metadata 完全一致。原归档复用 blob `aa4bdd55109196f7ae9672429c9671086910e138`。

原始 XML 用严格 XML parser 逐元素读取：

| 原始文件 | 实际 testcase / 唯一身份 | failure / error / skipped |
| --- | ---: | ---: |
| portable-tests.xml | 1478 / 1478 | 0 / 0 / 0 |
| portable-tests-swift-testing.xml | 75 / 75 | 0 / 0 / 0 |

每条 case 均有有限非负 time，声明计数与实际元素计数相符。原 `ReferenceSuiteResults.json` 含 69 个不同脚本，全部 exitCode=0。原 XML 与接口汇总在 [证据目录](Evidence/PortableCore-dfcf04b/)。

同一原运行的 native job 164001574598 经 GitHub API 确认为 completed/cancelled，steps=null；没有因此产生新原生结果。这些记录属于 dfcf/861，不能当作严格整合 `0b2982df582207385ac7de4a5a5e7892cd1fbda2` 的重新运行。Linux 结果仅适用于对应的可移植源码。Beta 1 使用[试用发布规则](ReleaseValidation.md)，保留原生运行情况，逐项签署和实体 Mac 体验作为后续验证记录。

## 读取与复核方式

全部解析在工具 V8 中完成，使用已发布 MIT fflate 0.8.2 解压、js-sha256 0.11.1 计算既有校验值、sax-js 1.4.1 严格读取 XML。临时调用只移除了 fflate 的模块导出声明，没有更改解压算法；这些库不是产品新依赖。固定来源 URL、源文本 SHA256、每个原件的字节数和哈希、原 API metadata、实际来源与所有边界见 [Readback.json](Evidence/NativeStatisticalUI-15dd39b/Readback.json)。

统计名称修复由主线程另行整合和验收；本提交只保存旧失败证据。没有新增或放宽数学期望，也没有把未运行步骤计入成功。
