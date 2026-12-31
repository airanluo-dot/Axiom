# 真正 App 宿主中的原生点坐标组件测试

初始宿主提交 `1da3cf9` 以 `db1851c0ef4a4b7776a695a1b85d880fada6e07c` 为基准，增加 Xcode 宿主接入和验证工具。后续针对真实失败的改动分别记录在下文：产品、三条方法主体与全部断言、学生 UI、Package.swift、版本、358 项覆盖、发布门禁和 SwiftPM 原测试入口均保留；只对探针中的冗余有序 AX 数组遍历做精确修正。

## 原始失败与接续边界

Build 67 原 [run 52951897364 / job 163943342003](https://github.com/airanluo-dot/Axiom/actions/runs/52951897364/job/163943342003) 的两个点坐标方法实际失败，共 99 个断言失败，32 次 AX 遍历只有 host、没有 readout。原生学生 App 的独立 AX 流程通过，不能替代这两项组件要求。

[99153d6 的独立比较](https://github.com/airanluo-dot/Axiom/actions/runs/52958617733/job/163965676133) 中，原 SwiftPM probe 与公开 finishLaunching/activate/event pump 两个阶段都实际执行 2 方法、都失败。该结果只证明这种比较没有修好组件；不是正常 App 宿主测试的结果。原日志、XML 摘要和类型诊断见 [NativePointHostDiagnostics.md](NativePointHostDiagnostics.md)。

`db1851c` 当前产品已明确声明 native coordinate 字段的 staticText/element/enabled；测试增加 role/enabled 断言、通过 window/host 的真实 accessibility children/navigation children 遍历，并按实际 NSTextView writable types 请求复制，仍严格要求相同 `.string` 和 NSString-object 内容。此处保留这套最新契约；不声称 writer 参数与旧失败版本逐字相同，也不把将来的宿主结果当作单独根因证明。

## Xcode 接入

新 `AxiomNativeComponentTests` 是 `com.apple.product-type.bundle.unit-test`，直接引用同一 `Tests/AxiomAppTests/NativePointReadoutTests.swift`，不复制实现或测试。依赖实际 `AxiomMac` target，Debug 的 `@testable import AxiomMac` 与真实应用源码连接；SwiftPM 继续使用该文件的 `AxiomApp` 导入。

`TEST_HOST` 为 `$(BUILT_PRODUCTS_DIR)/Axiom.app/Contents/MacOS/Axiom`，`BUNDLE_LOADER=$(TEST_HOST)`。独立 shared scheme 只选此 bundle，Debug、串行、没有 skipped/selected test 子集。仅独立测试构建覆盖为本地 ad-hoc 签名，真实签名检查和二进制哈希被保留；不是发行签名或公证。

该配置依据 Apple [Test Host / Bundle Loader build settings](https://developer.apple.com/documentation/xcode/build-settings-reference) 及 [Running Tests and Viewing Results](https://developer.apple.com/library/archive/documentation/DeveloperTools/Conceptual/testing_with_xcode/chapters/05-running_tests.html) 的 application-hosted 生命周期。Apple 的 [Application Unit Tests 设置说明](https://developer.apple.com/library/archive/documentation/DeveloperTools/Conceptual/UnitTesting/02-Setting_Up_Unit_Tests_in_a_Project/setting_up.html) 也给出 Mac `.app/Contents/MacOS/` 的宿主路径与 target dependency。

三条实际方法全部执行：

- `testHostedPointReadoutHasNativeAXLabelValueAndSelectableCoordinates`
- `testHostedPointReadoutCopiesAdvertisedNativeSelectionTypes`
- `testHostedPointReadoutPreservesUpdatedNamesSignedZeroAndFullPrecision`

不设置旧 `AXIOM_POINT_PROBE_COMPLETE_APP_LAUNCH`。只有诊断目录 `AXIOM_POINT_PROBE_LOG_DIRECTORY` 加入 Xcode 实际生成的 xctestrun 环境；不改 TestHostPath、TestBundlePath 或测试身份，不代替启动流程。每一条实际 probe record 都含 processID/processName、Bundle.main 的 identifier/path/executablePath，校验器将其与本次实际构建的 Axiom.app 和二进制绑定。

## 运行和严格结果

在已有授权的 Apple Silicon/macOS 27/Xcode 27 环境：

```sh
python3 script/version.py
python3 script/test_native_component_host.py --output artifacts/native-component-host
```

runner 先检查真实平台、版本、源码提交、已有依赖收据和 SwiftMath；然后调用一次 Xcode build-for-testing 和一次 test-without-building。它使用独立 DerivedData，不写共享 `.native-math`。如有已运行 Axiom 进程就失败，不终止未知用户工作。

实际构建设置必须确认 app module、TEST_HOST、BUNDLE_LOADER 与 ENABLE_TESTABILITY；生成 xctestrun 必须是 app-hosted、非 UI-test、无测试过滤。实际 App/test bundle 必须是 ARM64，bundle 标识和 build 与对应源码一致。保留 `codesign --verify`、`otool -L`、二进制与依赖收据 SHA256。

验收必须同时满足：xcodebuild 实际成功；xcresult summary 是 3/3、零失败/跳过/expected failure；实际 test tree 恰好包含这三条方法；32 次完整 AX 遍历及 3 个 probe window 都由真实 App 进程产生；初始、更新、120 位文本、负零、标签与原生复制符合当前断言。缺原件、零测试、错误身份、旧 launch 标志或未收敛/失败结果均保留为失败。

完整 Build.xcresult、Tests.xcresult、生成与执行的 xctestrun、实际 build settings、stdout/stderr、每个 probe JSON 及结果表由独立 workflow 上传。即使组件失败，原始 per-process JSON 仍保存。结果 summary 的结构如果因 Xcode SDK 变化无法解析，也须保持失败并保留原文件，不猜测试通过。

## 便携控制及状态

```sh
python3 script/test_native_component_host.py --check-configuration
python3 script/test_native_component_host.py --self-test
```

这两个入口只检查 project/scheme/source 及合成 xctestrun/result/probe 控制；不执行 App、Swift 或原生组件。独立分支 `codex/native-component-host-20261231` 的 Ubuntu gate 还核对当前 db185 的产品、原测试、学生 UI 和 Package.swift 未变，通过后才触发同一 workflow 的一个专用 Mac job。

提交时尚未获得本新宿主的实际 Xcode 编译或运行结果，后续单独保存真实 CI 源码身份、完整日志、通过与失败。原 SwiftPM 组件门禁仍在；新的宿主测试不授权删除它、不代替学生 UI / VoiceOver / 物理体验或全部 358 项最终验收。未发布，不能据此创建 Beta tag、安装包或放宽 release gate。

## 已取得的便携门禁原件

源码 `1da3cf909747611912a78050d5c009908da65801` 在 [run 52961802044 / Ubuntu job 163976184439](https://github.com/airanluo-dot/Axiom/actions/runs/52961802044/job/163976184439) 实际通过 5 项门禁控制，零失败、错误和跳过；当前 db185 产品/三方法/学生 UI/Package 原字节核对也通过。实际 sourceFingerprint 为 `a0092e33d55b277ef891b360c52021be17c51cce1e52be7f333ef51660bf5850`，工作区干净。

完整带时间戳日志及结构摘要分别为 [NativeComponentHost-Gates-1da3cf9.log](Evidence/NativeComponentHost-Gates-1da3cf9.log) 与 [NativeComponentHost-Gates-1da3cf9.json](Evidence/NativeComponentHost-Gates-1da3cf9.json)。摘要保留实际 artifact 元数据，未声称单独下载校验 zip。

保存该检查点时，专用 [Mac job 163976328908](https://github.com/airanluo-dot/Axiom/actions/runs/52961802044/job/163976328908) 仍 queued，没有 App 构建或三条测试执行结果。此文档提交不触发第二次 Mac，原任务继续使用固定代码 SHA；其实际后续结果须另记。


## 首次实际 Mac：构建成功，测试尚未启动

同一 [Mac job 163976328908](https://github.com/airanluo-dot/Axiom/actions/runs/52961802044/job/163976328908) 后来实际完成并失败。源码仍为 `1da3cf9`，源码指纹和干净工作区与上述 Ubuntu 记录一致；实际环境为 Apple Silicon、macOS 27.0.1、Xcode 27.1（27A9275）、SDK 27.0。

现有原生依赖检查、SwiftMath 校验和 `plutil` 均退出 0。`xcodebuild build-for-testing` 实际退出 0，耗时 249.28 秒，说明本次工程和当前三方法源已完成这一步编译。其后 runner 调用 `xcodebuild -showBuildSettings -json` 退出 64，先于 `test-without-building`；因此三条组件测试实际执行 **0 次**，`nativeExecution` 为 `not-run`，没有 ProbeObservations。不能把此结果记录为三条组件失败、通过或原 AX 问题的根因。

完整未过滤 job 日志为 [NativeComponentHost-Mac-1da3cf9.log](Evidence/NativeComponentHost-Mac-1da3cf9.log)，含日志中实际 Results 对象的结构摘要为 [NativeComponentHost-Mac-1da3cf9.json](Evidence/NativeComponentHost-Mac-1da3cf9.json)。[原生 artifact 18328893173](https://github.com/airanluo-dot/Axiom/actions/runs/52961802044/artifacts/18328893173) 为 172375 字节，GitHub 发布的 SHA256 为 `9caa06b4163ff538f98e976720118ff1e996868619913ebaea32f96a13329a57`。保存此检查点时尚未独立解包核验 ZIP；原失败 stderr 保存在其中，下一步先取回该原件，再做明确的 runner 修复。没有重跑同一失败命令，也没有再执行完整产品 Mac 批次。


### 原归档已独立核验，阻塞精确到设置查询

只读 Ubuntu [run 52963843828 / job 163982977478](https://github.com/airanluo-dot/Axiom/actions/runs/52963843828/job/163982977478) 以 reader 源码 `443504ca3f48099d7cd78b5f52643758e0db4356` 实际下载原 ZIP，并核对其 172375 字节及上述 SHA256 完全一致。归档已永久保存为 [NativeComponentHost-Mac-1da3cf9.zip](Evidence/NativeComponentHost-Mac-1da3cf9.zip)，逐文件原字节清单见 [NativeComponentHost-ArtifactReadback-1da3cf9.json](Evidence/NativeComponentHost-ArtifactReadback-1da3cf9.json)，完整 reader 日志为 [NativeComponentHost-ArtifactReadback-1da3cf9.log](Evidence/NativeComponentHost-ArtifactReadback-1da3cf9.log)。该读取没有运行 App 或任何测试。

原 [actual-build-settings.stderr.log](Evidence/NativeComponentHost-SettingsFailure-1da3cf9.log) 为 491 字节、SHA256 `969795b679de93dc2f2244a713cbbe9e10380e598a659006d7a17d10be3911f0`，与原 Results 记录一致。它报告当前 scheme 的 buildables supported platforms 为空，并且 show-build-settings 请求找不到 `{ platform:macOS, arch:arm64 }`。同 destination 的明确 `build-for-testing` 已成功；此测试专用 scheme 只有 `buildForTesting=YES`、`buildForRunning=NO`。下一修复应令查询明确选择测试构建动作，不能据此修改原点坐标组件或降低平台要求。


### 针对首次真实阻塞的 runner 候选

设置查询改为显式 `build-for-testing -showBuildSettings -json`，保留相同 scheme、Debug、独立 DerivedData、Mac ARM64 destination 和原严格设置核对。该测试专用 scheme、当前产品和三条组件方法不变；首次编译成功也不能代替后续三方法执行。

构建成功即复制原生成的 xctestrun，避免后续设置诊断失败时丢失这一原件。每个非零命令在原 stdout/stderr 文件不变的同时，将各自最后最多 65536 字节按完整原文件字节数/SHA256、明确起止字节和 4096 字符 Base64 分帧写入实际 CI 日志，并另外打印转义后的可读文本。小日志完整保留，超限时明确标为后缀，`required` 的失败检查和非零返回不变。新增一个便携控制方法实际检查空日志、非法 UTF-8 和超限后缀的无损帧还原；此前五个门禁保持原样。保存候选时该新增控制和修复后的真实 App 执行仍待下一次同源 CI，不能写成已通过。


### 第二次实际 Mac：设置命令已成功，严格宿主设置校验仍阻塞

源码 `8bbbd78e5ab37efe64cc16b3f6ae1f2eb71777c8` 的 [Ubuntu job 163985153732](https://github.com/airanluo-dot/Axiom/actions/runs/52964497114/job/163985153732) 实际通过原五项加新增日志控制，共 6 方法、零失败/错误/跳过；产品、三方法测试、学生 UI 和 Package 字节核对通过。原件为 [NativeComponentHost-Gates-8bbbd78.log](Evidence/NativeComponentHost-Gates-8bbbd78.log) 和 [结构摘要](Evidence/NativeComponentHost-Gates-8bbbd78.json)。源码指纹为 `b4b246ad81f47fad4db6abec4576377df1818387ac5e061d28474698e055b5c4`，工作区干净。

同一 [Mac job 163985254019](https://github.com/airanluo-dot/Axiom/actions/runs/52964497114/job/163985254019) 构建实际退出 0（164.07 秒），设置查询也退出 0（5.39 秒），因此首次 destination 阻塞已被实际修复。下一检查仍失败：`Actual build settings omit or duplicate the app/test target`。三条组件方法仍实际执行 **0 次**，不关联同一时期其他 SwiftPM 进程的崩溃或断言结果。

[只读 reader 52965217576 / job 163987533334](https://github.com/airanluo-dot/Axiom/actions/runs/52965217576/job/163987533334) 已核验原 ZIP 的 189886 字节及 SHA256 `63b928b236a3e22ce16b2eb33394371c20a1dbf648632c89fc5878c7bc2e3223`。完整原件为 [NativeComponentHost-Mac-8bbbd78.zip](Evidence/NativeComponentHost-Mac-8bbbd78.zip)、[Mac 原日志](Evidence/NativeComponentHost-Mac-8bbbd78.log)、[结构摘要](Evidence/NativeComponentHost-Mac-8bbbd78.json)、[reader 原日志](Evidence/NativeComponentHost-ArtifactReadback-8bbbd78.log) 和 [逐文件字节清单](Evidence/NativeComponentHost-ArtifactReadback-8bbbd78.json)。

实际 `BuildSettings.json` 只有 `AxiomNativeComponentTests` 一项。其 `TEST_HOST` 和 `BUNDLE_LOADER` 都指向本次 DerivedData 内真实 `Axiom.app/Contents/MacOS/Axiom`。提前保存的原 `Generated.xctestrun` 明确为 `IsAppHostedTestBundle=true`，`TestHostPath=__TESTROOT__/Debug/Axiom.app`，测试 bundle 位于该 App 的 `Contents/PlugIns`，没有方法过滤。原完整 JSON 和 plist 都在 ZIP；摘要中的关键字段摘录不代替这些原件。

下一候选在测试专用 scheme 的 BuildAction 显式列入现有 AxiomMac 宿主，并保持 app 和 bundle 都仅 `buildForTesting=YES`、`buildForRunning=NO`。这使设置查询可以列出两项实际 target，不删除或放宽严格身份核对，也不修改三条原测试。


### 第三次专项候选：声明现有宿主，并修正已实际触发的 AX 探针桥接

scheme 的 BuildAction 现在明确包含现有 AxiomMac 和 AxiomNativeComponentTests，两项均为测试构建，原 App 依赖、TEST_HOST/BUNDLE_LOADER、Debug、ARM64 和三条 Testable 身份不变。设置校验仍要求恰好一项宿主和一项测试 target，错误信息保留实际返回的 target 名；新增一个便携控制覆盖缺少任意 target、重复 target、错误模块和错误 loader。加上原六项，共七项控制，提交时尚未获得本候选实际运行结果。

另一个现有 [SwiftPM native run 52961519887 / job 163975243256](https://github.com/airanluo-dot/Axiom/actions/runs/52961519887/job/163975243256) 的源码 `798d558`，使用与 db185 字节完全相同的 NativePointReadoutTests 文件。原日志两处实际报告 NSArray 元素类型不匹配，预期 NSAccessibilityElement、实际 NSAccessibilityReparentingCellProxy，分别发生于两个 AX 方法；这是另一个实际失败来源，不能记作前两次尚未执行方法的 App-host 结果。保留带时间戳的 [原始截取](Evidence/NativeComponentHost-AXProbe-798d558-excerpt.log) 与 [准确范围及来源](Evidence/NativeComponentHost-AXProbe-798d558.json)，明确该截取不是完整 job 日志。

Apple 的 [accessibilityChildren](https://developer.apple.com/documentation/appkit/nsaccessibilityprotocol/accessibilitychildren%28%29) 返回公开的异构 `[Any]` 子节点；[navigation-order 文档](https://developer.apple.com/documentation/appkit/nsaccessibility-c.protocol/accessibilitychildreninnavigationorder?language=objc) 说明有序数组应为同一组孩子的重排。本探针既有的真实 `accessibilityChildren()` 遍历已覆盖该子树；候选只移除随后重复加入的 typed navigation 数组。仍从真实 window 和 host 出发，读取所有原 identifier/label/title/value/role、保留 4096 节点预算、16 次初始及 16 次更新观察，以及原三方法、复制、负零和 120 位坐标断言。没有使用 NSView 树替代 AX 结果，也没有删除 readout 或预期值。

独立 Ubuntu 源保护对整个测试文件作精确比较：只允许 db185 的这三行有序遍历替换为说明注释，其余字节完全不变。原产品、学生 UI、Package 仍与基准逐字节核对。runner 还在命令本身退出 0、后续数据校验失败时，按同样的完整原 SHA/字节范围规则打印最后命令原 stdout/stderr；原 required 与结果失败语义不变。是否能在真正 App 宿主中完成全部三方法、以及是否还存在其他生命周期或 AX 问题，必须由下一次真实结果判定，不能据此提前迁移或移除 SwiftPM 门禁。


### 第三次实际 Mac：三个方法进入真实 App，但 AX 子树要求仍失败

源码 `be268eed08f0fd230670f5ff0f08ca8164519e47` 的 [Ubuntu 控制](https://github.com/airanluo-dot/Axiom/actions/runs/52966177405/job/163990702810) 实际通过 7/7 方法，零失败、错误、跳过。它只验证控制工具、配置及原源码保护，不替代 Mac。

同次 [Mac job 163990819475](https://github.com/airanluo-dot/Axiom/actions/runs/52966177405/job/163990819475) 已成功构建 App 和测试 bundle（196.90 秒）、查询两个实际 target（9.51 秒）、核对 ARM64 与真实宿主/签名，再实际执行三条原方法（命令 19.21 秒、exit 65）。复制方法通过；初始坐标与更新坐标两个 AX 方法失败。原 XCTest 输出为 3 方法、96 条断言失败、0 unexpected，整体明确失败，不迁移或移除 SwiftPM 门禁。

42 份实际观察均来自 PID 7557、`io.github.airanluo-dot.Axiom`、本次 DerivedData 的真实 Debug `Axiom.app`。应用 `isRunning` 与 `isActive`、窗口 `isKeyWindow` 与 `isVisible` 都为 true；窗口 occlusion 的 visible 标志为 false。32 次初始/更新 AX 遍历均访问 6 个对象并返回空 readouts，实际宿主 children 数为 0、window children 数为 5。字段本体属性和真实选区复制已成功，但这些事实不能代替失败的 AX 树断言，也不能证明只需换 App 生命周期即可修复。

保留 [完整原 Mac job 日志](Evidence/NativeComponentHost-Mac-be268ee.log)、[实际 Results](Evidence/NativeComponentHost-Results-be268ee.json)、[42 份原观察 ledger](Evidence/NativeComponentHost-Probes-be268ee.json)、[来源与结构摘要](Evidence/NativeComponentHost-Mac-be268ee.json)、[Ubuntu 原日志](Evidence/NativeComponentHost-Gates-be268ee.log) 和 [控制结果](Evidence/NativeComponentHost-Gates-be268ee.json)。Results 与 ledger 从实际 CI 分隔符内原输出恢复，保留每个原观察文件的 bytes/SHA；没有把重建 JSON 当成原 `.xcresult`。

原 [artifact 18330433558](https://github.com/airanluo-dot/Axiom/actions/runs/52966177405/artifacts/18330433558) 的发布元数据为 115196636 字节、SHA256 `2e22a81c078bc97d15d0fb0e0ab760fbd33a7ea26edbc6628acefbbb77416c02`；截至本记录尚未独立下载或复核 ZIP。新的 AX 查询候选必须另获同源原生结果，不能借本轮通过的复制方法或更早学生 UI 结果宣布通过。


### 后续最小候选：沿用公开 AX getter 与实际屏幕命中入口

并行 `ab1f004c76f3dc3dc6ee1de7f998fcb53c9fc061` 提供了探针修正。这里只选择其 `NativePointReadoutProbe` 增量；不合并该分支的发布政策、scheme、runner 容错、版本或公共覆盖文件。当前严格宿主、两个 target 的必需身份核对和 be268 的三方法结果门禁保留。三个 XCTest 方法、全部期待、16 次初始和 16 次更新循环与 db185/be268 逐字相同，Ubuntu 预检明确比较整个测试类前缀。

AX getter 经公开 `responds(to:)` / `perform` 获取对象返回值，`NSArray` 逐元素读取，避免将真实代理数组强制桥接成具体 AX 类型。新增查询使用字段真实可见屏幕中心调用 `NSHostingView.accessibilityHitTest`，并读取字段真实 `accessibilityParent()`；只把这些公开 API 返回的对象作为入口，仍读取其实际 identifier/label/value 和 children。字段的 NSView 只提供位置和可见性，不能直接作为 AX 查询结果，也不添加期待字符串或伪造节点。遍历继续保留 4096 对象预算、重复对象去重、真实查询位置记录和原失败检查。

Apple 一手接口依据：[NSHostingView.accessibilityHitTest](https://developer.apple.com/documentation/swiftui/nshostingview/accessibilityhittest%28_%3A%29)、[屏幕坐标命中规则](https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/Accessibility/cocoaAXUItesting/cocoaAXUItesting.html)、[NSObjectProtocol.perform](https://developer.apple.com/documentation/objectivec/nsobjectprotocol/perform%28_%3A%29)。静态审查没有证明本候选会通过；此前宿主真实失败保持不变。同期间外部候选 [run 52967414218](https://github.com/airanluo-dot/Axiom/actions/runs/52967414218) 已排队，保存本严格候选时未重复启动 Mac。


### 已有并行 Mac 的真实结果：ab1 三方法与 32 次公开 AX 遍历通过

已有 [run 52967414218 / Mac job 163994917289](https://github.com/airanluo-dot/Axiom/actions/runs/52967414218/job/163994917289) 实际完成，源码 `ab1f004c76f3dc3dc6ee1de7f998fcb53c9fc061`、指纹 `3380b56aba236220e8e42e29acebe218b7f6390d5db510003f60f3f0504cba7e`、工作区干净。环境为 ARM64 macOS 27.0.1、Xcode 27.1、SDK 27.0。实际构建 191.94 秒、两 target 设置核对 10.98 秒、执行三方法 12.98 秒；原 `.xcresult` 的三条准确方法身份全部 Passed，零失败、跳过、expected failure，`verificationIssues=[]`。同源 Ubuntu 7/7 控制也通过。

真实 PID 6954、Bundle `io.github.airanluo-dot.Axiom` 和本次 Debug `Axiom.app` 产生 42 份记录：16 次初始遍历均返回一条真实坐标，16 次更新遍历均返回两条真实坐标，并保留中文标签、120 位小数、负零、小非零分量及旧值消失断言。原生 field editor 的真实选区复制写入成功，标准字符串和 NSString 对象读回均为 `(1, 2)`。应用生命周期和窗口焦点为真；原 `hostAXChildren=0`、`windowAXChildren=5`、occlusion visible=false 仍未变化。

原 screenQueries 显示命中返回的是 `NSHostingView<AnyView>`，公开 AX parent 是 `HostingScrollView`；随后沿真实 parent 子树读到了字段。这个记录支持新增公开入口解决了探针的可发现性，但不应改写成原 hosting-view children 已发布、可见性发生变化、或只换宿主即消除问题。此前 be268 的 96 条断言失败及 798 数组桥接崩溃均继续保留。

证据：[完整原 Mac 日志](Evidence/NativeComponentHost-Mac-ab1f004.log)、[原 Results 文本](Evidence/NativeComponentHost-Results-ab1f004.json)、[42 观察 ledger](Evidence/NativeComponentHost-Probes-ab1f004.json)、[来源与范围摘要](Evidence/NativeComponentHost-Mac-ab1f004.json)、[Ubuntu 原日志](Evidence/NativeComponentHost-Gates-ab1f004.log) 和 [控制回执](Evidence/NativeComponentHost-Gates-ab1f004.json)。Results/ledger 来自实际 CI 原分隔输出，未重新构造通过结果。

并行提交 `060bce45c82bbb895c2b0dd64c36d2f49f9ad389` 已保存原 [351402 字节 ZIP](Evidence/Cloud-AppHost-ab1f004.zip) 和 [读取回执](Evidence/Cloud-AppHost-ab1f004.json)，其原 artifact 为 `18331552304`，发布 SHA256 为 `4740c2e288fc8b0f18886adc3b3d6d26eb5c5637cfc8679c74a5cf1eee76d2ae`。此处复用同一 Git blob `4a0091851accb8ca7533921243ba64fb30e4b661`；本线程核对从 GitHub 实际日志独立取得的结果、仓库 Base64 内容长度及来源，没有重复触发 Ubuntu reader，也没有声称再次独立计算该 ZIP 的 SHA256。

严格候选 `d34a1a86bf88fabc0b30913a3029b14193e53d0e` 使用字节相同的三方法与探针，仍须在后续完整整合源码中验证其整体上下文，不能借用 ab1 的结果作为 Build68 成绩。本工作没有删除 SwiftPM 方法、降低原断言、获得物理 VoiceOver 验收或完成全部 358 需求；发布继续阻塞。

## 当前统一候选的宿主配置整合

在原严格实现和原三条 XCTest 断言全部保留的基础上，选择已用于并行原生运行的显式 AxiomMac 启动目标。两个构建目标均参与 testing/running，LaunchAction 只指向真正的 Axiom.app；它没有启动 XCTest bundle 代替应用。先保存并核对 Xcode 生成的 xctestrun 和可执行文件，再独立读取 build-for-testing 的实际 build settings。设置读取失败仍记录 verificationIssues、actualBuildSettingsVerified=false，并使最终结果失败；其余已核对身份的独立原生诊断可继续。原严格 build-settings 控制方法和并行新增的设置控制方法一起保留。此次组合尚须完整 CI 执行，既有 ab1f/a69 结果不归给此新源码。
