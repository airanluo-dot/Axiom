# Axiom development continuation

## 当前保存点：Build 76 整合 Student t 区间与面积 MCP 契约修复

基准为 strict 分支 `17686b24054d3799d23a1d11daf8c0e919aa5bb0`。新增代码和证据选取 `fc8cf9b8`、`66220f18`，仍沿用 main `8b6f4095` 的完整历史和 Build 76 canonical 版本。此次组合尚未运行，不能把下列模块结果归于该组合。根执行器仍不可用；真实编译、Python、Swift、CLI/MCP 与 ABI 执行均来自具名 GitHub Actions，根线程只做原件回读、哈希核验和整合。完整清单见 [StudentAreaIntegration.json](Evidence/StrictBuild76/StudentAreaIntegration.json)。

Student t：四个产品文件新增有限区间路径，使用已固定 FLINT/Arb 的不完全 beta 函数，完整保留仿射端点与球区间后才投影到 binary64。原失败源 `d4baacc8` 的 21 个 XCTest 中 4 个失败；78 个请求每接口只过 19，其中 58 个数值错误和 1 个夹具错误码不符分开记录。实际修复源 `c6b647da` 的 [run 52999959451](https://github.com/airanluo-dot/Axiom/actions/runs/52999959451) 通过 21/21 XCTest、CLI/MCP 各 78 项新区间、104 项原推断、35 项原正态区间。该整轮仍为 failure：ABI 脚本读错 receipt 文件名，未编译或执行 ABI；原失败不改写。产品源码树相同的 `e73f3897` 在 [run 53001132112](https://github.com/airanluo-dot/Axiom/actions/runs/53001132112) 单独通过 36 个数值、17 个边界/环境、36 个并发 ABI 检查，没有重跑 Swift/CLI/MCP。根线程核验原 ZIP 所有成员及原结果行，MPFR 环境前后一致。实际旧 helpers 的版本仍为 Build 72，不冒称 Build 76 成绩。

面积：仅为既有 `stored-document-measure` 恢复 `numericScalar: true`，并新增两项验证器控制，计算源码和数学容差未动。原 Build 75 Debug/Release 都是 CLI 38/38、MCP 37/38，原数值相同；旧夹具把合法 scalar wrapper 当作数值造成三个错误。源 `9b4b14db` 的 [run 53001396428](https://github.com/airanluo-dot/Axiom/actions/runs/53001396428) 真实 Debug helpers 各 38/38，44 项独立控制通过；原 Debug/Release 字节在旧契约重现失败，在恢复契约后各 38/38。Release 回放不是重新构建的 Release 执行。原失败、原请求回复和原验证器均保留。

完整参考登记由 77 增为 78；新增 Student t ABI 的 Linux/Darwin 独立步骤、优化 helper 检查，以及移动/离线打包 helper 的 78 项检查，两平台收集原始产物。Student 参考收据额外输出由实际 `protocols.*.passedCases` 导出的 `cliPassed/mcpPassed`，适配既有打包收据合同；详细协议状态、原始结果、数学判断和 `passed` 条件未更改。这两个兼容字段仍须由组合 CI 实际验证。

最近一次读取 main Build 75 run 52997986447：共享 job 已完成 failure，唯一参考失败为上述面积脚本；Mac 已完成真实 distribution，正在执行 CLI/MCP interoperability，Finder 和当前原生界面结果尚未完成。保留该运行以取得真实诊断，不用旧成绩替代。358 个原始 ID/要求摘要仍为 `781f662944d43901a613b226b0fd7031283da763b501fbdda01a01a9d0326bb1`，全部最终验收仍 pending，严格发布及实体机门槛没有放宽。

下一步：取得 Build 75 后续原始 Mac/Finder 证据；在重新核对 main 后整合此保存点，运行完整 78 套参考、原生数学/识别/学生贯通/Finder/移动离线验证；继续复数特征值、一般圆锥曲线交点和均匀分布的已隔离专项。上述未完成工作仍属于同一个 0.1.0 Beta 1 目标。

## 以下为保留的早先接续记录

## 原生接续文档已按原件补正

RecognitionVerification、HandwritingFormulaSupplement 和 ArcIntersections 的旧“尚无原生执行”描述已更新：逐字核对 Build 72 原 XML，确认原手写分数等 4 个具名识别方法与 27 个圆弧方法实际通过。手写源测试 blob 与 Build 75 相同；只覆盖一个 3 笔/27 点样本及测试内显式纠错，不代表通用 OCR、物理输入体验或新 Build 76 验收。完整方法名、原 XML 位置和原整轮失败状态保留于 `Docs/Evidence/NativeBuild72-a9ec8d0/ModuleMethodReadback.json`。本记录没有重跑产品，也未升级任何最终验收。

## 已保存：严格发布改进与 Build 75 原始失败

严格门槛改进选用 `7279dc31`（实际测试源 `ef953096`）：保留新版发布工作流的缓存、源码 SHA、真实安装包检查、离线检查和失败取证，`--policy` 对 Beta 1 及所有版本仅返回 full-acceptance；原 16 项范围控制原样保留，加 3 项 Beta 必须完整验收的拒绝控制。真实 Python 运行普通/优化模式各 19 项范围控制、19 项分发控制、16 项历史控制、9 项离线文档控制通过；在真实未完成仓库运行 release_gate 仍返回 1。原先两项要求 trial 豁免的失败、原文件及后续严格拒绝修正全部保存。该结果不代表当前 Build 76 已运行。

Build 75 共享 job 已完成 failure。原件确认 1,572 个 XCTest、75 个 Swift Testing 无失败/跳过，75 套参考仅面积脚本失败。Debug 与 Release 均 CLI 38/38、MCP 37/38；唯一原失败为 `stored-document-measure`。两接口原始数值同为 6.283185307179586，MCP 依既有合同包装为 `structuredContent: {result: ...}`。并行 38-case 夹具丢了此前 `numericScalar: true` 的解析元数据，导致验证器把包装对象当作数值。正恢复该声明并保留全部严格 wrapper 控制，不改计算答案或容差。完整官方原 ZIP 校验、原 JSON、首次回收器的元数据错误及独立纠正观察见 [Build 75 原件](Evidence/PortableBuild75-8b6f409/RootReadback.json)。

旧回收器 report 的 failures 数组曾错误使用不存在的扁平键列出全部行；原产品 JSON 使用嵌套 CLI/MCP。独立逐行回读已确认只有上述一项失败，原件不改写。Mac Build 75 仍在真实原生流程内，其结果未继承 Linux 或旧构建结论。

## 当前独立保存点：Build 76，复数向量空间与椭圆周长

基准为正常提交到 main 的 `8b6f40954c2ed392ef7839be9ec05658e3d81823`（严格 Build 75）。本次在 `codex/full-scope-continuation-20261231` 保存可恢复代码，不中断正在执行的 [Build 75 / 52997986447](https://github.com/airanluo-dot/Axiom/actions/runs/52997986447)。本提交本地无法运行；组合源码和原生结果尚未产生。版本仅改 canonical Version.json 为 Build 76，生成字段仍由实际 CI 执行 `python3 script/version.py`。详情和明确范围见 [Strict-Build76-Integration.md](Strict-Build76-Integration.md)。

- 复数矩阵 rank、columnspace、rowspace、nullspace、leftnullspace 复用已验证的 exact QQ(i) RREF。源 `2db91f66` 的真实 Linux 78 个 XCTest、CLI/MCP 各 48 固定用例通过，原 RREF/逆矩阵/行列式及 C ABI 控制保留。原“非实 rank 不支持”用例仅把同一输入的预期升级为精确秩 1，原件永久保留，未删除旧方法。
- 椭圆及有界圆锥曲线周长使用已固定 FLINT 的椭圆积分，在球运算内保留精确轴不变量后仅最终投影。源 `93ffc816` 的真实 Linux 41 个 XCTest、两接口各 34 例、23 个实际 C ABI 和 29 个独立参考控制通过。该分支的旧 36 项面积成绩不作为当前 38 项组合成绩。保留 main 的精确比例 GeometryDocument 和新增 rounded-coefficient 控制。
- 完整参考登记由 75 增为 77；新增周长原生 ABI、两个优化后 helper 检查与移动/离线实际 helper 检查。旧 suite、原始失败、容差、原 358 项 ID/要求均保留，最终验收仍 358 项 pending。

### 已更新的真实运行状态

Build 72 的 [native job 164057117809](https://github.com/airanluo-dot/Axiom/actions/runs/52986161482/job/164057117809) 已完成 failure。实际干净 checkout `a9ec8d0` 的 1,578 个 XCTest、137 个 Swift Testing、两个学生 UI 方法和读回/自动保存通过；CLI/MCP interoperability 与 Finder 实际双击步骤失败。原14个结果/日志分片及完整 job 日志已逐一核对字节数和 SHA256，保存为 [NativeBuild72 原件与回读](Evidence/NativeBuild72-a9ec8d0/Readback.json)。这是历史源的结果，不是 Build 75 或 76 的成绩。

旧 main `a500c363` 提前发布 run `52995052748` 曾被他方重试到 attempt 2。第二次精确取消 [guard 52998550239](https://github.com/airanluo-dot/Axiom/actions/runs/52998550239) 已成功，run API 已确认 **completed/cancelled**，当时 Release 列表为空；原请求、终态和完整日志保留于 `Docs/Evidence/PublicationGuard-52995052748/`。严格发布规则已在 `8b6f409` 恢复。不存在本次用户授权的 Beta trial 或实体机豁免。

当前 Build 75 的共享接口步骤实际 failure，优化 helper 和独立 Mac 诊断仍在运行；原 job 日志尚不可读，未臆测失败原因。下一步先回读这次原始失败，修复定位到的首处问题，再将本保存点与严格发布工作流的最小改进合并并进行对应完整验证。并行 Student t 窄区间已在原源码实际复现，原失败正先保存再修复。实体机、Finder、完整 358 项最终验收和 release_gate 仍阻止发布，未打 tag 或发布安装包。

## 此前保存点（以下状态均以各自当时源码为准）

## 历史保存点：main 接续与完整发布门槛恢复

检测到原 PR #1 已合并、main 前进至 `a500c363`（Build 74）。该源码带有与本次用户命令冲突的 Beta trial 发布例外，并启动了未完成验收的发布 run。精确取消请求已被 GitHub 以 202 接受，终态待核；没有把请求当作取消完成。详见 [PublicationPolicyRestoration.md](PublicationPolicyRestoration.md)。

此保存点把最新 main 历史与严格 `b0679261` 合并，保留有效产品代码并恢复完整 358 项和实体机发布要求，Build 75 的实际完整 CI 将从 main 的新正常快进启动。此前关闭 PR 的分支更新没有触发新 CI；下面的源提交记录均按当时状态保留，不将它们冒充当前运行结果。

## 历史保存点：Build 75 刚完成组合，尚未启动验证

最新 main 已再次核对为 `1d0745ae`；并行 `689b6c5a` 为 Build 74。此保存点从 `2806df84` 整合已验证的 Parser、复数 RREF、圆锥曲线面积与比例保真增量，原生窗口与 Finder 诊断候选。保留原 358 项要求、已验证带符号零来源、ComponentPlanner 及严格发布政策。仅 canonical Version.json 的构建号递增为 75；实际生成和验证由工作流完成。

完整来源、每项真实成绩和当前尚未执行的边界见 [Strict-Build75-Integration.md](Strict-Build75-Integration.md)。组合源码不得使用各分支的旧成绩标记为通过。PR #1 在此提交前仍是 `fe7709d2`；核对新树后普通快进一次，随后记录实际 CI 链接与 checkout。根执行器不可用，没有声称本地测试；未打 tag 或发布。

旧 Build 71 已结束 failure：原件对应 `3bb243b2`，1578 XCTest、137 Swift Testing、两个学生 UI 流程通过，部分分式接口和 Finder 激活失败。原件已完整保存至 [NativeBuild71-3bb243](Evidence/NativeBuild71-3bb243/Readback.json)。Finder 的 Coverage 自动状态已从未运行改为真实失败；51 项 Linux 证据控制通过不能替代 Finder UI。

下一步运行同一组合的 75 套独立参考及原生全链路；并行继续复数向量空间、椭圆周长和 Student t 窄区间概率缺口。每项都以原始失败、固定参考和实际被测源码单独保存。


## 原生 UI 新终态：统计重开横向裁切及 Finder 激活失败

Build 69 原生学生 UI 为 1/2，原 AX 与截图确认重开后窗口宽 1178 超过当次 1024 宽显示区域，右侧 binCount 数值不在屏幕内；Build 70 原生学生/统计 UI 为 2/2，但两次 Finder 均在真实双击后未激活指定的 Axiom。失败点、所有原件身份和后续根因调查见 [NativeUIFailures-69-70](Evidence/NativeUIFailures-69-70/README.md)。这项提交仅保存原证据；不修改产品、不重跑原生测试、不改变最终验收。Build 72 的 Mac 作业仍实际进行中，其 Linux 成绩单独保留如下。

## 历史严格 Build 72 保存点：当时 Linux 完整检查通过、Mac 待结果

从严格分支 `3aff58a162ad33038d1bf8e1b1bd2b0687b15bf7` 接续，保留并行 `e287452320df694fd15e0ed5bc8f60d59e1027d0` 前的有效源码、测试及原始证据。只把唯一 Version.json 的 build 从 68 改为 72；当时并行最新可执行构建为 71。生成 Xcode/Bundle 字段由实际 CI 的 `python3 script/version.py` 完成。既有 PR #1 已普通快进到 `fe7709d2`，完整 [run 52986161482](https://github.com/airanluo-dot/Axiom/actions/runs/52986161482)已启动。PR 合并提交 `a9ec8d0` 与候选的完整树均为 `147bbd47ccae710444bd6538d516884aa2913f73`；实际 checkout/指纹和最终结果仍以该次原件为准。main、发布标签与 Release 未更改。

### 当前实际 Linux 结果（对应原始源码，不替代 Mac）

[run 52986161482 / portable job 164057117575](https://github.com/airanluo-dot/Axiom/actions/runs/52986161482/job/164057117575) 已实际成功。原 checkout 为 `a9ec8d0e41e5ac36bc374acd9987d6a0e6af19bb`，指纹 `7992c024eb6a154b8064598b7e8d97acc8bcd1a4dfe020c513c6c65ab03fd63d`，工作区改动为空。逐分片回读原始日志并核对长度、连续序号和 SHA256 后，原 XML 有 1,531 个唯一 XCTest、75 个唯一 Swift Testing 身份，均无失败、错误或跳过；原完整注册的 73 套接口参考均返回 0。

两个实际 Release helper 构建及四个独立参考步骤也成功，原 stdout 分别报告每接口 95 个精度、16 个线性代数、32 个惰性列表和 19 个集合形状用例。此保存点尚未回读这四份原始 JSON，不把 stdout 当成二进制哈希核验。官方 Linux 原件为 artifact `18339965642`，3,874,499 字节，完整 ZIP SHA256 `f0a1eb304cbef2b0a9239994e13123f7b15a68fbe3b4b70dd391fec6bbe222af`；后续只读回收该原件，不重跑产品。

随后 [只读回收 52989956917](https://github.com/airanluo-dot/Axiom/actions/runs/52989956917) 已实际成功：完整官方 ZIP 的字节数与 SHA256 一致，四份优化原 JSON 均与当前原 checkout/指纹对应，各自唯一用例及全部结果为每接口 95/16/32/19 通过，并记录同一组 Release helper SHA256。当前已保存明确标注为子集的 115,730 字节 `SelectedOriginals.zip` 与完整回收日志；未重新执行任何产品。详见 [StrictBuild72PortableReadback.md](StrictBuild72PortableReadback.md)。

原始 XML、73 套收据、完整 job 日志、分片元数据和独立回读结论保存于 `Docs/Evidence/PortableCore-a9ec8d0/`。严格 coverage gate 的实际 stdout 为 16 项检查通过，真实发布仍受完整验收阻止。Mac 同轮仍在执行，其结果单独核对。并行旧 Mac 70 的原件已经把缺口限定为部分分式参考检查的回复不完整，正在独立保留逐阶段诊断；不能把传输异常写成全部数学样例失败。

### 本次实际整合

- 复数矩阵统一入口采用 `ffdd5d1` / 证据 `fe34a12`：裸 MathEngine、安装后引擎、文档、CLI/MCP 和负次幂共用有界 FLINT Gaussian/有理矩阵路径。最终舍入结果分别验证两侧残差，保留精确秩、带符号零和资源/范围/收敛错误。实际 [52978934475](https://github.com/airanluo-dot/Axiom/actions/runs/52978934475) 为 47 项 XCTest、每接口原 32 例及新增 7 例、42 项有理求逆 ABI 和 10 项 Gaussian 求逆 ABI 全通过；原 27 行列式例与 20 Gaussian determinant ABI 也保留。这些是 Swift 6.2.4 Linux 的原源码结果。
- 中心仿射变换采用 `a8ab945` / 证据 `98351b6`，复用并行 `5a2afab` 的有效实现：中心、偏移和圆锥系数保持精确值到最终投影；只有原 Double 输入的各求和项分别确实为零时才保留原零符号。实际 [52982254076](https://github.com/airanluo-dot/Axiom/actions/runs/52982254076) 为 163 项 XCTest、CLI/MCP 各 14 新例与全部关联旧例通过。新增的零半径 `-0` 已在未改 a8 的 `ff4f4b1` 基线真实复现：3 方法、1 失败。当前选择 `1b4c8bb` 的最小半径分支及三个原样控制；[组合运行 52984693791](https://github.com/airanluo-dot/Axiom/actions/runs/52984693791)现已真实完成：166 项 XCTest、两接口各 14 固定请求与全部关联旧例通过。原失败和最终原件均已保存于 `75738fcf`；该结果仍仅归属组合 `1b4c8bb`，不替代新严格集成的完整验证。
- Swift 6.2.0 Release 优化器修复选用 `a77a6cb` 实际验证的显式循环和 guard-let，保留并行 d57 的动态空列表/嵌套形状回归及优化 helper 参考参数。实际 [52980438537](https://github.com/airanluo-dot/Axiom/actions/runs/52980438537) 两 Release helper 构建、原 61 项 XCTest、两接口各 64 固定请求全部通过；作业整体仍失败，原因是证据收集器漏识别同一行的 @MainActor 声明。原失败 Results、XML、18 成员 ZIP 和完整日志未改写；收集器修正已由 [52984164885](https://github.com/airanluo-dot/Axiom/actions/runs/52984164885) 实际 Python-only 回读：原 61 身份、18 ZIP 成员和每接口 64 回复核对通过，14 损坏控制全部拒绝；Swift 和 helper 均未重跑。最终证据 `d9e083c` 已保存。
- 完整注册保留原 71 套参考，新增统一逆矩阵与中心仿射，合计 73 套。原始 XCTest、学生 UI、统计、Finder 和失败用例均保留。独立 native ABI、Release CLI/MCP 及四套优化参考加入完整工作流；每套单独记录，不让其中一套失败阻止无依赖的检查。
- 保留显式 App-host 启动目标与实际 build settings 核对；设置核对失败仍使整体失败，但可继续采集已确认身份的独立原生诊断。原严格控制和并行新增控制都保留。打包/离线/数学原件在长 UI 步骤前提前上传，最终完整 xcresult 仍上传。

### 证据与下一步

矩阵、几何、组件优化器完整说明分别见 [ComplexMatrixInverseUnification.md](ComplexMatrixInverseUnification.md)、[CenteredAffineRange.md](CenteredAffineRange.md)、[ComponentReleaseOptimizer.md](ComponentReleaseOptimizer.md)。新集成细节、环境和命令见 [Strict-Build72-Integration.md](Strict-Build72-Integration.md)。

此前实际 a69 原生学生与统计闭环、文件管理原件继续保留；原默认统计 82 个 Canvas 探针、设置流程 164 个探针、8 个设置动作及 CLI/MCP 对实际文件的读回只属于 a69。Build 69 的实际 portable merge `6804f15` 原 1502 项 XCTest、75 项 Swift Testing、71 套参考全部通过，原件另存 `Docs/Evidence/PortableCore-6804f15/`；这也不是本候选的成绩。并行 Build 69/70 Mac 作业仍在按各自源码执行，状态应以实际 run/job 为准。

下一步读取上述当前源码的全部共享及 Apple Silicon 验证，保存实际失败与原件；并行隔离分支继续处理已由源码确认的非实复数 RREF 与变换后椭圆面积缺口，原输入/返回/最终结果须分别真实复现。Finder、实体触控板、VoiceOver、Liquid Glass 体验和全部 358 项最终验收仍未完成。原始 ID/要求及全部最终 pending 保留，不采用 trial/physical 豁免，不发标签、空发行版或安装包。

## 历史检查点记录

以下段落保留原来的提交、来源和当时结论；其中旧“正在运行”“待验证”等描述只属于各自检查点，当前状态以上节及最新原件为准。

## 当前严格检查点：原生学生与统计闭环已取得实际证据

从严格分支 `0db7e9fb33459536316d4bfac8832db8e9a983ea` 接续；本次仍是开发保存点，版本配置保持 0.1.0 Beta 1 / Build 68。并行 PR 已到 Build 69，下一次统一可执行验证必须使用新的单调构建号并重新生成版本配置。main、发布标签和 Release 未更改。

### 实际完成及来源

- [a69 原生运行 52971447946](https://github.com/airanluo-dot/Axiom/actions/runs/52971447946)已完成。原两条学生 XCTest 都通过，无失败或跳过；工作区指纹 `68cade03f302efd115a49a379a32b1e2ba73f1253ad02ef01f855c5744a7377c`、工作区改动为空。原学生曲线、交点、坐标复制、自动保存、多窗口和重开流程继续保留。
- 默认统计与设置统计都执行完毕。直方图、点图、箱线图的原输入和数学期望未变；默认保存/重开共 82 个原生 Canvas 探针，设置应用/Undo/Redo/重开共 164 个，8 个可见控件动作，CLI/MCP 各自对两套真实保存文件读取全部三图。完整来源、字节、哈希、原日志和五个磁盘快照见 [NativeStatisticalA69Readback.md](NativeStatisticalA69Readback.md)。独立回收核对不冒充重新执行原图像测试。
- 同一 a69 的原文件管理产物为 31 个独立 XCTest、CLI/MCP 各 36 个文件操作和 14 个列表用例全部通过；两次真实系统 Trash 操作的临时文件均已恢复。见 [NativeFileManagementA69Readback.md](NativeFileManagementA69Readback.md)。旧 798/15dd 失败原件保留。
- 因上述实际修复证据，NATIVE-011 的辅助功能结构和 AGENT-012 的文件管理自动状态从旧失败更正为 `partial_pass`。这两个条目的原要求及全部 358 项最终 `pending` 不变；没有声称实体 VoiceOver 或 Finder 已验收。

### 本次选择的验证运行修复

采用 `53380bb` 的有归属子进程等待器：超时仅中断本 runner 启动的 xcodebuild，允许它完成 xcresult 写出，再按需终止该子进程。即使中断后退出 0，超时标记仍使验证失败。两个串行学生方法各保留 30 分钟上限；完整原生作业上限调为 110 分钟以容纳独立 Finder 场景，没有删除任何断言。启动检查只在无既有 Axiom 进程时创建测试 App，并核对实际 PID 与可执行路径后结束该进程；不再按名称结束所有 Axiom 进程。

原 Linux 4 项实际子进程控制及相关原件在 `Docs/Evidence/Cloud-UIProcess68.json/.zip`，实际身份是 `993739f` 工作区、指纹 `d826e28be9bce4e0cb0278d1202a42f6a451bf7f72fc50f0bae5f4eb66676d93`。本检查点尚未执行统一 CI，不能把这些局部成绩写成当前严格集成的结果。

### 仍待完成

严格集成分支保留独立 Finder 目标和原学生文件身份验证，但尚无 Finder 原生执行结果。a69 环境是 Apple Silicon VirtualMac2,1 / macOS 27.0.1 / Xcode 27.1；实体 Mac、触控板、VoiceOver 和全部目标最终验收仍待完成。

并行 `91436f0` 的矩阵统一入口及原 32 例、42 ABI、Gaussian 行列式等证据单独保存；最新来源核验见 [InverseResidual68Readback.md](InverseResidual68Readback.md)。当前正在独立验证裸 MathEngine、85 阶、1024 置换及精确长比例的组合边界，尚未把该数学候选叠加到本检查点。另有待实际复现的圆心变换中间范围问题；`07d169a` 已保留 Swift 6.2 Release 优化器在 ComponentPlanner 嵌套 Optional.map 上的真实崩溃，等价源码修复和优化构建在独立分支接续。下一统一候选合入真实通过的修复，更新唯一 Version.json 并运行完整 Linux/Mac 验证。

未修改原始覆盖基线，未采用并行 trial 发布豁免；`release_gate.py` 仍要求全部原始目标与实际验收。未发布安装包、标签或 Release。

## 历史检查点记录

以下各节保留当时的源码、运行和观察；其中“正在运行”“尚待验证”等描述只对应各节当时的检查点，当前状态以上节与最新原件为准。

## 独立 Finder 验证与原件复核已保存（尚未原生执行）

此检查点从严格 `3c00c605519bc8ced99619e7f9b34dcfe47fc4b3` 接续，保留其统计字段修复、完整目标及发布门禁。合入 `d75e759a4be6e0b18ede72d363a6a3ebfd0e38e7` 的独立 Finder 目标和 `a522eb20ae3c8c9dbdbe37ed04a0de48a25c0357` 的原件核验。版本仍为 0.1.0 Beta 1 / Build 68；没有改动生成版本配置或发布任何安装包。

Finder 只使用原学生 UI 真正保存、同源码同二进制并已由 CLI/MCP 读回的文件。独立真实 New 窗口、原文件块 ID、文件字节及 inode 共同限定场景；保存/重开的窗口不会与其他恢复文档混用。每次候选文件单击后由 Finder 真实 Cmd-C 提供 URI，再核对路径和文件身份，核对通过才截图或双击。没有向文档或剪贴板写入预期答案，也没有重置默认关联。原学生两方法、全部数学期望与旧失败保留。

[3a32d82 的 Linux 运行](https://github.com/airanluo-dot/Axiom/actions/runs/52975186707)实际通过配置、37 项证据控制（保留原 35 项，新增两项点击/路径绑定控制）和 16 项原 scope/status gate；真正 release gate 继续被完整验收要求阻止。先前 `017cbf` 配置失败、`37b49bc` 的 35 项通过均保留。此运行没有执行 Xcode 或 Finder；不能将 FILES-005 改为原生通过。原件在 `Docs/Evidence/FinderControls-3a32d82/`，操作与接续命令见 [FinderWorkflow.md](FinderWorkflow.md)。

完整 verify 已接入 Finder 配置/控制与独立 Mac 场景：在原学生步骤后执行，不以整个统计场景 success 作为前置条件，而由原学生方法、真实附件和输入来源核验决定是否运行。保留 Finder 原 JSON、日志、截图、AX、附件、xctestrun 及完整 xcresult。当前没有为此检查点启动重复的整套 Mac。

三个独立原件说明已入库：[15dd 统计失败及 dfcf 官方 Linux 原件](NativeStatistical15ddReadback.md)、[统计名称候选](StatisticalNames68Readback.md)、[Gaussian 行列式前后原件](GaussianDeterminant68Readback.md)。记录只归属各自真实提交/工作区指纹；后两份局部结果不是严格分支的新执行。行列式原 27 例前后未变，两处新增测试的错误手算/位数界限修正及原失败都明确保留。

矩阵求逆的 `9306d64` 已有实际 focused success；并行 `3de04eb` 另含 Gaussian 求逆入口、单项/置换矩阵和不同范围。两者仍在各自分支保存，正在统一公开入口、精确源、容差残差和资源范围，尚未在本检查点叠加。下一完整候选必须保留两方已验证能力及原失败，执行新源码的全部共享与 Mac 验证。a69 学生 Mac 运行 [52971447946](https://github.com/airanluo-dot/Axiom/actions/runs/52971447946)的最终结果另行核对，不能沿用旧截图宣布通过。

原始 358 项 ID、要求、automatedVerification 和最终 pending 状态保持。本检查点没有并入 main、没有创建标签/Release，完整集成和实体 Mac 验收仍未完成。

## 统计字段修复接续（Build 68，完整验收仍未通过）

从 `0b2982df582207385ac7de4a5a5e7892cd1fbda2` 继续，选择并行 `a69bcfdc99dcaf49ec16880004b7a2e6daa4f4a3` 的原生统计字段修复与对应验证器，不采用并行分支的 trial 发布豁免。原始 358 项身份、要求、最终 pending 状态、严格发布门禁和全部旧失败保留。

[15dd39b 原始 Mac 运行](https://github.com/airanluo-dot/Axiom/actions/runs/52966194388)实际执行两个学生 UI 方法：原学生流程通过，统计流程在 `input-1` 失败。原公式已完整输入；原 AX 中 `binCount` 的 value 是 `5`、没有 label、节点为 Disabled，而测试曾把结果当作 label 查询。没有将其解释为数学分组错误。原统计设置和保存重开未到达。原件与源码身份保存在 `Docs/Evidence/Cloud-Native-15dd39b.json/.zip`；该 5,584,837 字节 ZIP 是经逐成员核对的归档子集，不冒充官方 16,567,341 字节整包。

修复使用可选取、不可编辑的原生 `NSTextField`，把数量名称作为 label、实际格式化数值作为 value，正确发布更新。UI 与离线证据检查同时要求 identifier、名称、数值、enabled 和 hittable，拒绝名称/值交换、缺失、错误数值及禁用字段。原 histogram/dotplot/boxplot 源式、预期数学值、画布探针、保存重开和 CLI/MCP 读回均未改变。

该修复的局部 Linux 原报告与原件为 `Docs/Evidence/Cloud-StatisticNames68.json/.zip`，指纹 `68cade03f302efd115a49a379a32b1e2ba73f1253ad02ef01f855c5744a7377c`。其原始记录与当前严格集成结果分开；[a69bcfdc 学生 Mac 运行 52971447946](https://github.com/airanluo-dot/Axiom/actions/runs/52971447946)正在执行，尚无通过结论。没有另起同一学生 Mac。

[旧完整运行 52969460666](https://github.com/airanluo-dot/Axiom/actions/runs/52969460666)现已结束，整体失败：实际 Linux checkout `dfcf04b3da8732e7de907b6d02b6f6e48f7bea7c` 的原 XML 为 1478 个唯一 XCTest、75 个唯一 Swift Testing，均无 failure/error/skipped，69 个唯一参考脚本 exit 0；native 作业在执行步骤前 cancelled。官方 Linux ZIP 3,759,473 字节及 SHA256 `1cdc6dd5cb39e0a0b1325033b65c500bb9c999fc6ef46cd2840ff7f59003a1ae` 与仓库存档相符。旧政策下的元数据检查通过不等于当前严格发布门禁通过。

下一步：保留该次实际统计结果；合入独立 Finder 菜单/真实选中 URL/双击重开验收和成熟 FLINT 复数矩阵逆修复的实际前后证据，再核对 main、PR #1 和所有并行头，统一执行新源码完整验证。当前严格集成、实体 Mac、VoiceOver 及全部功能最终验收仍待完成；未创建发布标签或 Release。

## Build 68 严格合并检查点（尚无本检查点完整成绩）

已选择并保存 `a59a85d` 部分分式源码及前后原件、`cac0978` 测试 Trash 恢复修复及 17 项实际控制、`c9a4c96` 真 App-host 三方法/32 次 AX 遍历的原生通过原件。原失败全部保留，358 项仍待最终验收。详细来源、源码边界、完整命令与待办见 [Strict-Build68-Integration.md](Strict-Build68-Integration.md)。

并行 PR #1 已从旧头变为 `861d4dd51c7971f2a048a3c1a595f844d291171a`，Build 68，触发 [52969460666](https://github.com/airanluo-dot/Axiom/actions/runs/52969460666)。此次通过合并父提交保留其历史，并选择全部有效产品变化；不采用其跳过逐项及 physical 验收的发布政策、相关放宽测试或公开试用说明。main 仍为 `1d0745a`。

本严格分支只修改唯一 Version.json 为 Build 68，生成配置由后续实际 `python3 script/version.py` 产生。完整 workflow 已接入69套参考、独立真实 App-host、17项清理控制及三个原件日志 profile。完整 SwiftPM/Mac 和原有学生/统计断言没有删减。

旧 861 的 native 作业没有并发取消设置，更新 PR 并不能保证取消它。当前先保存严格分支，继续读取该实际运行；没有另外重跑整套 Mac，也没有把其结果归给本检查点。后续合入真实 Finder 验证及具体新修复后，再统一更新 PR 并执行新源码完整验证。未合并 main，未发标签或 Release。

## 严格接续检查点：保留实际失败，整合可复核修复

本检查点以同仓库独立分支 `codex/full-scope-continuation-20261231` 的 `a50ff4eb43bde1a8863a969299beaee299ea9113` 为基础。它是尚待统一验证的集成保存点，仍为 0.1.0 Beta 1、Build 67；没有修改版本号、发布标签或安装包发布状态。原始 358 项 ID、要求与最终验收状态不变，全部仍待最终验收。严格的 AGENTS、产品要求、Acceptance、release gate、coverage gate 和发布工作流没有采用并行分支的 Beta 豁免。

### 当前代码与已发生的验证

- 精确四次因子的零实根证明已有独立 before/after：`24ad5d4` 的 51 项 XCTest 中 4 项失败，固定 22 例在 CLI/MCP 各通过 5 例；`08124f3` 的同组 51 项及每接口 22 例全部通过，旧 17/39/27 例与 28 个 C ABI 检查保留并通过。[实际 after](https://github.com/airanluo-dot/Axiom/actions/runs/52964121499)。本集成选择 `4667083` 的显式因子证明与补充回归，保留 `1947e0d` 原件；该组合本身须重新执行统一验证，不能直接继承 08124 的通过结论。
- 合入实际协同文件操作路径修复：I/O 仍用 NSFileCoordinator 提供的 URL，仅在同父目录等价且文件名完全一致时保留调用者的回执拼写；缺失父目录保持稳定错误；仅真实沙盒应用发送对应扩展请求，移动后的真实 presenter 通知保留。原固定 36 例不改。Linux 局部结果与原 Mac 29/36 失败分开保存，Darwin 新实现尚待验证。
- 选择 `15dd39b` 的候选输入修复：每次按键仍立即提交文档；可取消的计算与绘图等待 110 ms 输入暂停。新增原生逐字符编辑检查；长公式界面用实际键盘事件逐段输入，并对每个可见前缀逐字断言。原公式、最终比较、保存重开与 CLI/MCP 读回要求不变。这不是已证实的 Mac 修复。
- 合入离线可编辑图像示例入口、原始采样诊断折叠显示和非音乐双声道坐标提示。示例从真实内置文档读取，保存路径、文档身份、撤销与中途编辑保护保持明确。其局部 Linux 报告按各自指纹保存，原生显示和听觉体验仍待验证。
- 原生测试原件日志导出新增 mathematical 与 student-ui 两种明确输入集合。导出完整原字节、长度、SHA256 和源身份；缺失或格式错误明确保留，不重写输入文件，不转换失败结论。新 Python 导出器尚未实际执行；下次完整运行会提供该执行证据。

### 已确认的 Mac 阻塞

[798d558 原生运行 52961519887](https://github.com/airanluo-dot/Axiom/actions/runs/52961519887) 真实完成但失败。28 项文件协调/listing 原生方法通过；固定文件操作在两个接口均为 29/36。首个学生流程通过，并通过真实 Cmd-C 复制坐标 `(1, 2)`，测试没有写入预期剪贴板内容。第二个统计流程在第一个 histogram 的键盘事件合成超时，原截图显示输入停在 `histogram([-7,-7,-7,-6,-6,-5]`，尚未输入 `,1/2)`。不能把这个结果写成统计保存或设置流程通过。

这次原生 point 探针的两处 signal 5 有确定原日志：AppKit 返回的 NSArray 包含 forwarding proxy，Swift 强制元素转换触发失败。已保留原始 XML、AX 观察、事件日志、stat99 截图与 accessibility 文本：
[DarwinFileOperations-798d558.md](DarwinFileOperations-798d558.md)。保存的 11,020,949 字节 ZIP 是原 artifact 的归档子集，不冒充原 16,630,428 字节 artifact；逐成员身份及来源另记。

随后真正的 App-host `be268ee` [运行 52966177405](https://github.com/airanluo-dot/Axiom/actions/runs/52966177405) 已排除两个构建元数据阻塞：build-for-testing、真实 build settings、实际 ARM64 app/test 及签名检查通过；三个原方法实际执行，复制方法通过，两项 AX 方法失败，共 96 个断言。42 份原 probe 绑定真实 Axiom.app、同一实际 PID，App running/active、window key/visible，但 AX readouts 仍空。原日志与 Results 保存于 `Docs/Evidence/NativeComponentHost-*-be268ee.*`。不能将问题归因为“只缺 App 宿主”；没有删除 SwiftPM 方法、放宽断言或跳过 Mac。

### 完整结果、后续合并和复现

原 Build 67 完整运行 `167527a` 的 Linux 与 Mac 原件已完整补记，见 [Verification-Build67-167527a.md](Verification-Build67-167527a.md) 和 [Mac 原件核对](Verification-Build67-167527a-Mac.md)。Linux 1371 项 XCTest、75 项 Swift Testing 与当时的 64 套接口参考通过；Mac 1410 项 XCTest 含 8 个 failure 元素、135 项 Swift Testing 通过。原 Mac 110 个断言失败与 8 个失败方法不能混用。这些成绩只对应原提交。

已纳入严格独立候选 `d34a1a8` 的公开 AX getter/hit-test/实际 AX parent 入口：原三个方法与所有断言保持，字段仅提供屏幕几何，观察节点必须由公开 AX API 返回。现有 `ab1f004` 的同探针 Mac 任务排队中，没有另跑重复 Mac。该候选和本集成尚无新原生通过结果。

待整合工作：有理部分分式固定 before/after；公开 AX getter/hit-test 的真实宿主后续结果；失败 Trash 回执的已知测试文件恢复登记。并行源 `46c54e9` 的有效产品代码已逐文件选择，后续源码尚未自动视为已合入。

下一次统一验证先更新唯一 Version.json 并实际运行 `python3 script/version.py`，再执行 `build_native_math.py --check`、`verify_swiftmath.py`、完整 Swift 测试及全部真实 CLI/MCP 参考。Mac 构建、手写/图像离线识别、移动后 bundle、真实 App-host、两条学生流程、统计设置与导出分别运行并保留失败。物理 Apple Silicon Mac 体验、完整 358 项逐项验收和 `release_gate.py` 仍是发布前置条件。

本检查点推送前仅完成源码/原件整合核对；没有本地执行器，没有将静态检查冒充运行成绩。完整 Linux/Mac CI 结果将在其实际源提交上另记。没有新 Release、没有发布标签、没有后台未运行任务的声明。

## 严格完整接续：合并并行有效代码，保留原始失败

本集成以 `b651889655d0ca8c34f992bbf9abd34218410c48` 为父提交，位于同仓库独立分支 `codex/full-scope-continuation-20261231`。选择性纳入并行源码 `8342ae7196e85473b8ede6614d98e3c2328395ce` 中有实际用途的修改：真实 App 宿主测试目标、统计界面证据路径控制、原创原生图标及安装后图标核对、Build 67 原始运行记录。没有纳入 `2ef05a8c94181fc124da6bea6a1576fa123762a3` 的发布放宽。

- 原始 358 项 ID、要求与最终验收状态保留。全部仍待最终验收；`script/release_gate.py`、`script/test_coverage_gate.py`、发布工作流、AGENTS 和产品要求沿用严格分支原件。
- 三项点坐标组件方法直接由真实 `AxiomMac` 宿主运行，与 SwiftPM 同一测试文件。当前独立候选为 `1da3cf909747611912a78050d5c009908da65801`，[实际运行 52961802044](https://github.com/airanluo-dot/Axiom/actions/runs/52961802044)；此处不提前填写 Mac 通过。
- [统计界面运行 52961519887](https://github.com/airanluo-dot/Axiom/actions/runs/52961519887) 使用 `798d558a7d150c069d8f28fb519886bc4e921160`。保留此前 `5be65bb` 的新空白窗口失败；首条学生流程成功不代替第二条统计流程。
- 图标采用现有并行分支的原生 Icon Composer 资源；SwiftPM 只排除 App 专用图标资源。安装核验增加对实际编译图标和系统读取预览的检查，未降低签名、公证、原生或人工验收要求。实际 Mac 编译、Dock 外观和安装后图标检查仍须运行。
- Linux Build 67 原始 XML 与 64 项接口参考已在 `Docs/Verification-Build67-167527a.md` 保留；仅对应 `167527a95b0ff98939e7d5c4b440c1e97d31e1d1`，不能作为本集成的测试结果。Mac 新增归档和 JSON 同样保留来源、失败与未验证边界。

本次没有本地执行器，未把静态阅读写成实际测试。下一次统一验证必须先生成当前版本字段、检查原生依赖，再执行完整 Linux/Mac 验证及新增 App 宿主和统计设置流程。所有旧失败继续保留；没有新标签、Release 或公开安装包。

## 当前接续约束核对（北京时间 2026-12-31）

后续并行提交 `2ef05a8` 已实际加入 Beta 1 发布豁免并修改 AGENTS/release gate；本会话未收到该放宽授权，当前接续保留 `db1851c` 产品源码及完整门禁，不合入该政策提交。外部分支保持不动。

本次用户仍要求完整交付 0.1.0 Beta 1：原 358 项要求、真实原生验证、实机验收及 release_gate 必须全部通过。并行提交 `829ca2c` 中关于免除逐项及实机验收的文字不构成本会话的用户授权；此处按当前明确指令补正该说明，保留其有效的目录列表修复及全部原始证据。详见 [ContinuationAuthority-2026-12-31.md](ContinuationAuthority-2026-12-31.md)。

当前 main 仍为 `1d0745ae`；PR 1 的 Build 67 源码头为 `7eb6bee`，实际 CI checkout 为 `167527a`，两者 tree 相同。完整 CI `52951897364` 的 Linux 成功，Mac 仅数学/文档测试步骤失败；8 个失败方法的 110 条原始断言来自点组件（2 方法 / 99 条）和文档列表（6 方法 / 11 条）。实际学生 UI runner 通过属于同一旧源码的独立结果，不能覆盖该失败，也不能覆盖随后新增的统计设置、复制或三维导出检查。

点组件诊断 `99153d6` 在独立 Mac 运行 `52958617733` 中，两种启动方式各 2 方法失败；原件保存于 `1d6c4b55`。后续真实应用宿主候选保留原断言；尚未验证，不记为修复。当前仍没有发布标签或发行版。

## ReadoutRelaunch67 on `codex/cloud-computation-20261231`, build 67

Parent `dda7a8c05a17fc76a855a89bc2685fe6d30338a4`. The source fingerprint is
`8329d1b53f72ccc3ccbdf36d3d3d3efccb5dc42e4828319289315ad37933a117`. [Results and commands](Evidence/Cloud-ReadoutRelaunch67.json)
and [raw outputs](Evidence/Cloud-ReadoutRelaunch67.zip) are from Linux before the push.

An explicit enabled static text role on the selectable point field, AX traversal from the real window and a request for native advertised selection types address the previous host observations. Statistical relaunch waits for an empty window and permits closing only a known point fixture matched by its original block UUID. Added independent Undo, clipboard and configured-chart verification from the parallel history. macOS-target parsing, workflow lint, evidence transport, autosave rejection, historical replay and 7 + 10 statistical verifier controls passed on Linux. Native execution is pending.

Run the focused Apple workflow on codex/cloud-student-20261231. Inspect the three native text-field tests, two UI methods, file coordination and system Trash on temporary files. Keep completed product interaction checks separate from the synthetic input controls.

## ListedPath67 on `codex/cloud-computation-20261231`, build 67

Parent `fd5fcb95a1f61116b4661362f935dc4b5a61c20c`. The source fingerprint is
`2ec8e4648aa6164f1dd4c99211d2ea8284244f4fbd98a6bf80b3139bbad98c8b`. [Results and commands](Evidence/Cloud-ListedPath67.json)
and [raw outputs](Evidence/Cloud-ListedPath67.zip) are from Linux before the push.

Build 67 on the Mac returned /private/var entries for a /var request in six test methods. Two assertions in one new Linux test reproduced the selected-root rewrite with a real directory link. Enumeration now keeps the selected path and every file alias using the actual depth. Authorization and metadata checks continue to use the resolved location. Both listings reject a retargeted root. All 81 focused XCTest and one Swift Testing case passed. Each helper passed 14 listing and 36 file cases, the original scope controls, two selected-root probes and 11 offline examples.

Repeat the six original [Mac failures](https://github.com/airanluo-dot/Axiom/actions/runs/52951897364/job/163943342003) with the new directory, file and helper tests. For the currently authorized full-scope continuation, all original requirements, native tests, physical Mac acceptance and script/release_gate.py remain required before publication. No release-policy relaxation has been supplied in this continuation.

## SpatialExport67 on `codex/cloud-computation-20261231`, build 67

Parent `7680368587f69c32b69ad42ac3074a2f9e2616f1`. The source fingerprint is
`1bc5d9145244838810c4a6c02c741c59d28d4b711957787d64936b69bdca76c9`. [Results and commands](Evidence/Cloud-SpatialExport67.json)
and [raw outputs](Evidence/Cloud-SpatialExport67.zip) are from Linux before the push.

All seven original production geometry preparation methods failed before correction. The combined export captures graph definitions only when the first graph is needed, shares those values across 2D and spatial blocks and creates a new snapshot on the next export. All 66 selected XCTest and five Swift Testing methods passed. Running the same seven original methods serially retained 14 observation records, one definition and one color callback each. Also verified 99 spatial, 17 statistical, 60 interchange, 32 lazy-list and 19 collection cases plus actual interface checks.

Repeat python3 script/native_swift_test.py --parallel with the model, app and render fixture paths, then python3 script/check_native_methods.py. Actual symbol, pixel and multipage checks belong to the next Mac build.

## LocalExplanation67 on `codex/cloud-computation-20261231`, build 67

Parent `61e6b406e6a251982b802f8a005e37bc13fa7253`. The source fingerprint is
`4cdf72510b479a5ad9b45530e2e6e74b0323ebbd0b0ca95f6853867604b51c9b`. [Results and commands](Evidence/Cloud-LocalExplanation67.json)
and [raw outputs](Evidence/Cloud-LocalExplanation67.zip) are from Linux before the push.

One per-window task now binds its evaluation to document content and explicit refresh. A previous result cannot be used after a local or external edit. Optional explanations require an enabled learning-mode expression and an actual successful math value. Tests checked the real 1/2 calculation, serialized payload contents, allowed loopback URL forms, rejection of redirection, invalid or excessive responses and stale input handling. All 35 targeted XCTest methods, seven offline policy controls, the guide, batch and real interface checks passed on Linux. No model or HTTP server was contacted.

On macOS with an explicitly authorized loopback model, inspect a synthetic expression and verify opt-in, cancellation after edits, and that the saved document and engine result do not change. Core operations must also continue to work when the service is absent.

## Earlier access to original native mathematical diagnostics

Parent `61e6b406e6a251982b802f8a005e37bc13fa7253`, branch `codex/native-test-diagnostics-20261231`. In actual Build 67 [run 52951897364](https://github.com/airanluo-dot/Axiom/actions/runs/52951897364), the mathematical/document step failed while independent format, recognition and UI checks continued; the connector could not fetch the still-running job's complete log. The next combined workflow therefore uploads original Swift output, generated XML, native-method gate record and test-host receipts immediately after that step, before the remaining independent checks. Existing final artifact uploads, test commands, outcomes and conditions are unchanged. Missing XML is not manufactured. This diagnostic-only commit does not rerun the active Mac or assert that its failure is fixed.

## OrderedBatch67 on `codex/cloud-computation-20261231`, build 67

Parent `5be65bb5b2920efcd4afedfd32dc26da020752b9`. The source fingerprint is
`31d2bdd3fd4370c9864088b8c0bdd8d66fbe8d37e73d78ed6db70c459f71abed`. [Results and commands](Evidence/Cloud-OrderedBatch67.json)
and [raw outputs](Evidence/Cloud-OrderedBatch67.zip) are from Linux before the push.

A malformed item could discard the reported results of earlier writes and abort later operations. Both helpers went from 4/9 to 9/9 mixed sequences. The real temporary workspaces before and after each rejected item were compared. The same input and error semantics apply in sync and async execution, with one-based error positions, preserved math source ranges, cancellation propagation and preflight rejection at 1,001 items. Thirty-four selected XCTest methods plus file, listing, guide and protocol checks passed.

Run python3 script/test_batch_reference.py and test_document_file_reference.py after rebuilding both helpers. The earlier PR 1 SHA predates these changes. Recheck Shortcuts and cancelled operations on Mac independently.

## StatisticalUIControls67 on `codex/cloud-computation-20261231`, build 67

Parent `65036f35f1704e8c089574ddc1eeb394a22c832c`. The source fingerprint is
`ac6c7329635d881944ca8daa8f817be85b0c13fa45e1f484fd865e641d011020`. [Results and commands](Evidence/Cloud-StatisticalUIControls67.json)
and [raw outputs](Evidence/Cloud-StatisticalUIControls67.zip) are from Linux before the push.

Added the independent three-graph XCUITest and its raw attachment, pixel and helper readback requirements to the packaged test target. Both real UI methods must execute without skips or expected failures. The earlier complete student method and helpers remain byte-identical. The focused Mac workflow also checks actual hosted point traversal and pasteboard selection. Five structural configuration controls, seven statistical evidence tests, 16 transport checks, 12 binding tests, two canvas archive checks and 21 autosave controls passed on Linux. These results establish only the verification tooling, not native UI execution.

Next native run: python3 script/test_native_student_ui.py --app dist/Axiom.app --output artifacts/native-student-ui. Inspect StatisticalUIResults.json, StatisticalReadbackResults.json and both original Canvas PNGs. The active Build 67 PR records one student method only. The new test must not be inferred from its result.

## SpatialContext67 on `codex/cloud-computation-20261231`, build 67

Parent `11cb0669ff53c4c599ff170eab520a5701184211`. The source fingerprint is
`e0bbfc7cf79ecada3b65b38709ce1e8edcd0788f3597933f50ebb14ad8f8dc28`. [Results and commands](Evidence/Cloud-SpatialContext67.json)
and [raw outputs](Evidence/Cloud-SpatialContext67.zip) are from Linux before the push.

Before the fix, the shared plot3d operation read a custom document definition twice for a curve, surface and segment. Three of four methods failed. Primitive detection, 3D series and native color mapping now reuse the evaluated workspace. Each visible 2D or 3D render captures definitions once across its blocks and discards them when a new render begins. All 81 selected XCTest and five Swift Testing methods passed. Both adapters passed 99 spatial cases, 17 statistical interchange cases and 32 list controls. The 19 collection-shape cases and existing real interface checks passed.

On a subsequent Apple build verify actual SceneKit node and Metal rendering tests alongside the new shared tests. A passing Build 67 PR check on 7eb6bee predates the 3D context fix.

## TypedVersionErrors67 on `codex/cloud-computation-20261231`, build 67

Parent `d93db4096e67b236fa6103d42d5eba2f12979d79`. The source fingerprint is
`0b0882784e783b70eb69931bd854c591838cc1f5791e013aca5b429b16882bc1`. [Results and commands](Evidence/Cloud-TypedVersionErrors67.json)
and [raw outputs](Evidence/Cloud-TypedVersionErrors67.zip) are from Linux before the push.

Two additional compatibility methods exposed seven mismatches on the first integration. A malformed version now remains a Swift DecodingError with a precise missing-key, null, type or corruption category. Its underlying header diagnostic still supplies the stable CLI and MCP code. Unsupported older inputs name the supported schema without calling them newer. All 67 selected XCTest methods, one Swift Testing method, original 18 compatibility rows per helper, 36 file cases, 60 format checks and 11 guide checks passed.

Rerun python3 script/test_document_compatibility_reference.py with both helpers and check native open/unsupported file diagnostics. The prior 7eb6bee build does not include these changes.

## Document version diagnosis after the original failing baseline

Branch `codex/document-compatibility-20261231` integrates latest cloud `6f5ea70c63a34dd51fd46c1065042375c881d0fa` with original failure evidence `066975ccd0c2277a4ce6f33d0c42d6cc41ae48de`. Product changes are a small preflight of the declared integer schema and an accurate unsupported-version message. Current body validation and original file bytes are preserved. Four typed XCTest methods and the unchanged 18-per-helper reference follow the actual baseline (35 existing tests passed; each helper 10/18). Existing file-organization checks remain separate controls. Actual post-fix run [52953929900](https://github.com/airanluo-dot/Axiom/actions/runs/52953929900) on product `1890d47d06483d50c2f3baad6adec1f1292dba0c` passed 54 emitted XCTest method results, the unchanged 18/18 compatibility cases per helper, and 36/36 file-organization controls per helper. Fingerprint `cefe4f0691199380a3f6ce7a91f683600748ffd06d97a5be874e731b2db5c217`; worktree and executable/resource hashes stayed fixed. Raw before/after logs and receipts remain separate. The scoped row is now partial_pass, never final acceptance. These serial XCTest statuses are not presented as an emitted XML artifact. See [full provenance and scope](DocumentCompatibility.md). All 358 original acceptances remain pending, no release/tag.

## PlotContext67 on `codex/cloud-computation-20261231`, build 67

Parent `22f48ba84ba10f4dc51bd02aedd435954f4b8ae7`. The source fingerprint is
`1b882e139ed02ad9801a7624161674c1ac5a034f327021fa1f836dc4ee4e914b`. [Results and commands](Evidence/Cloud-PlotContext67.json)
and [raw outputs](Evidence/Cloud-PlotContext67.zip) are from Linux before the push.

A real callback ran twice per statistical drawing and produced a different color than the geometry data. Four assertions failed in one method. The shared SVG path and native 2D data adapters now use the same prepared engine for sample and object colors, preserving the original component order. All 65 XCTest and five Swift Testing methods passed. Verified 17 chart interchange, 27 expression, 11 guide and 32 list checks per adapter plus the 60-case format round trip.

Probe the equivalent 3D routing and both palette scopes next. Run python3 script/test_statistical_plot_persistence_reference.py on a combined Mac build. The current PR 1 run predates this change.

## DocumentHeaders67 on `codex/cloud-computation-20261231`, build 67

Parent `7b756bb29c7280e554385dcab06efaf63e38dab8`. The source fingerprint is
`24c572da35be51391130df8757735b6e0f9855e746336ab43870bc571a84f05f`. [Results and commands](Evidence/Cloud-DocumentHeaders67.json)
and [raw outputs](Evidence/Cloud-DocumentHeaders67.zip) are from Linux before the push.

Verified a byte-identical 1,864-byte original schema-1 workspace from cf7055b. The in-root baseline passed 10/18 per protocol. A first correction passed 17, with a nonintegral header still lacking a distinct error. Version-first decoding now passes 18/18 per helper under two separate authorized temporary roots. Sixty XCTest, one Swift Testing, file operations, format, statistical, guide and expression-context checks passed. Unsupported layouts are rejected without rewriting. No real format older than schema 1 was available for a cross-schema migration.

The [original remote baseline](https://github.com/airanluo-dot/Axiom/actions/runs/52952220961) and the corrected local checks are separate. Run python3 script/test_document_compatibility_reference.py after rebuilding helpers and repeat native open, conflict and save on a real Mac. The running Build 67 PR predates these additional changes.

## FileOperations67 on `codex/cloud-computation-20261231`, build 67

Parent `049ab94f9c2950781a22c0abbc5633a1ec13fa77`. The source fingerprint is
`67391bc59fd080fa5789fe0ad7b7bc92d3fdaa8c7b2f6e254705ee1a2f59b563`. [Results and commands](Evidence/Cloud-FileOperations67.json)
and [raw outputs](Evidence/Cloud-FileOperations67.zip) are from Linux before the push.

Integrated the revision-checked file organization branch. Results advanced from 6/36 to 36/36 per helper. Additional negative cases found that creating a directory, moving and copying each followed a dangling destination. All three now reject the existing name, with unchanged directory contents verified separately per helper. Source aliases and root checks remain in force. Completed 63 XCTest, one Swift Testing, file listing, offline guide and protocol checks on Linux. Trash was explicitly unavailable and no source was removed.

The separate [PR 1 Linux job](https://github.com/airanluo-dot/Axiom/actions/runs/52951897364/job/163943342659) passed with the exact 7eb6bee source fingerprint. The [downloaded original](Evidence/Cloud-Portable-167527a.zip) matched the published digest, 1,371 XCTest, 75 Swift Testing and all 64 individual log hashes. It predates the file changes. Repeat python3 script/test_document_file_reference.py on the next Apple build. Its Trash case uses only a new temporary workspace, validates the actual returned location and restores that specific file.

## Build 67 全新构建通过，本地与 GitHub 记录分开

分支 `codex/cloud-computation-20261231` 已把 [7eb6bee](https://github.com/airanluo-dot/Axiom/commit/7eb6bee628b1bf4382f511b72743296cc3e4f353)
快进到 [PR 1](https://github.com/airanluo-dot/Axiom/pull/1)。
提交 `7eb6bee628b1bf4382f511b72743296cc3e4f353` 的源码树和 GitHub 临时合并提交
`167527a95b0ff98939e7d5c4b440c1e97d31e1d1` 的树均为 `23085132393f66832729efee08b3b72f9c79e4a5`。
基于 `1d0745ae81c70933db1561661dfa92bdc8ed5745` 的 main，已包含 PR 2 的 2348378。
记录时尚未合并主分支，未打标签、未发布。

独立移走旧 .build 和 artifacts 后，在 Linux x86_64、Swift 6.2 下重建。
[完整命令与返回值](Evidence/Cloud-clean67-Results.json) 和
[实际测试原件](Evidence/Cloud-clean67-Validation.zip) 覆盖 33 个命令、1,371 项 XCTest、
75 项 Swift Testing，失败、错误、跳过均为零。重新构建两个可执行程序后，
64 套参考脚本全部成功。原生数学缓存及 SwiftMath 固定来源、安装态 FLINT、独立数值
对照、结构编辑实际生成与重开、学生双向读回、安装清单控制均已执行。
运行前后工作区干净，输入指纹均为 `f2b2b3e7f0f71b0a791c0d9545622d268e8f30559d60d92a74d9730e803bf94b`。
该记录没有执行 Apple SDK 或图形界面。

[PR 1 的完整 CI](https://github.com/airanluo-dot/Axiom/actions/runs/52951897364)
尚无整轮结论。单独的 [0c9b558 实验](https://github.com/airanluo-dot/Axiom/actions/runs/52950191678/job/163937662376)
未获 Mac 运行机，0 步执行、0 产物，不是实验结果。实际集成用 5e436cd 的可选择 AppKit
坐标文本框，需检查原生遍历、复制、刷新以及完整 XCUITest。下一步还需验证
`script/verify_distribution.py` 的真实 DMG、ZIP，及真实硬件上的完整人工流程。

## Build 67 实际集成与复验入口

当前分支 `codex/cloud-computation-20261231`，代码父提交 `4ba9aefa899a3237bdfbdabafef455492beb2ca1`。
双平台复验输入指纹 `f2b2b3e7f0f71b0a791c0d9545622d268e8f30559d60d92a74d9730e803bf94b`。主分支仍为 `1d0745ae81c70933db1561661dfa92bdc8ed5745`。
本次只在唯一版本源增加构建号，发行目标仍为 Axiom 0.1.0 Beta 1。未创建发布标签或发行版。
358 项原始要求全部保留且待最终验收。下面是本次推送前的记录，不预填全量测试或实机结论。

- 原始 Build 66 在 [PR 2](https://github.com/airanluo-dot/Axiom/actions/runs/52940573415) 的 Mac 学生测试失败。
  [点交互通过的独立运行](Evidence/Cloud-NativeRun-506b355.json) 与
  [新版检查器的实际崩溃](Evidence/Cloud-AXCrash-0b8c184.json) 分属不同源码。
  [单标签实验](https://github.com/airanluo-dot/Axiom/actions/runs/52950191678) 单独核对。
  当前合并采用原生 NSTextField 显示点坐标，要求朗读标签、实际值、可选择复制、更新及手势均通过。
- 保留 [圆锥变换](Evidence/Cloud-ConicRange66.json)、[下标和撇号](Evidence/Cloud-NormalizedEdits66.json)、
  [精确分箱与密度](Evidence/Cloud-BinEdges66.json)、[选项存储与图形交换](Evidence/Cloud-StatisticalFiles66.json)、
  [目录范围](Evidence/Cloud-ScopedLists66.json) 与 [安装包验证控制](Evidence/Cloud-DistributionControls66.json) 的原始检查。
- 取回 `origin/codex/file-management-20261231` 的缺失文件操作诊断后，继续实作和验证移动、复制、
  系统废纸篓与目录管理。另需跟踪模型加载的磁盘写入、文档迁移、本地解释和实际性能。
  状态按每条证据范围记录。没有账户或网络回退。

从本提交执行 `python3 script/build_native_math.py --check`，`python3 script/verify_swiftmath.py`，
`python3 script/test_polynomial_factor_candidate.py --installed`，`python3 script/check_repository.py`，
`python3 script/test_coverage_gate.py`，`swift test --parallel`，构建 axiom、axiom-mcp 后执行
`python3 script/run_reference_checks.py`。用 `.github/workflows/verify.yml` 在真实 macOS 27 ARM64 环境
执行原生构建、移动、DMG 和 ZIP 检查、识别、断网与 UI。实体机人工检查见 [Acceptance.md](Acceptance.md)。
实际全量结果将另行绑定源码提交、树和指纹。

## StatisticalFiles66 on `codex/cloud-computation-20261231`, build 66

Parent `eda792ee9e8874491864f4450351883c5a95fe71`. The source fingerprint is
`a87441e63e0463177b13fccd97c4d33de4c08c724a3e51600b449064d2a654fa`. [Results and commands](Evidence/Cloud-StatisticalFiles66.json)
and [raw outputs](Evidence/Cloud-StatisticalFiles66.zip) are from Linux before the push.

The original 17 statistical persistence operations all failed. The initial configuration integration restored 16/17 per helper. A structured source selection error and forwarding the original expression for block-selected primitives finished the paired checks. Each adapter passed all 17, with six real SVG files and four editable files per writer. A separate primitive check exercised polygon, line and function selections. All 62 selected XCTest methods, 60 format cases, 27 chart expressions, 36 bin edges, 48 projections, 11 guide operations and interface tests passed.

Verify the actual native graph options and installable app in the next full run. Repeat python3 script/test_statistical_plot_persistence_reference.py and python3 script/test_format_roundtrip_reference.py on the combined Apple Silicon build. Preserve the separate point crash evidence.

## Historical document compatibility baseline

Branch `codex/document-compatibility-20261231`, parent `016a33a5b71317aa28164c41b10bc862611753a9`. Saved an actual original schema-1 document by its existing Git blob and 18 fixed real-helper compatibility cases before changing product decoding. Future/invalid headers are explicitly synthetic diagnostic inputs. Source is unchanged. Actual run [52952220961](https://github.com/airanluo-dot/Axiom/actions/runs/52952220961) passed 35 selected XCTest methods but only 10/18 fixed cases per helper: eight unsupported-version inputs are misreported as missing data/current-format type errors. Historical source bytes and all rejected files remain intact. Complete raw receipts and job output are preserved under `Docs/Evidence/DocumentCompatibility-Before*`. See [scope and exact historical provenance](DocumentCompatibility.md). Original 358 requirements remain mandatory and unaccepted.

## BinEdges66 on `codex/cloud-computation-20261231`, build 66

Parent `b825cce4474fd9bc76b4e5e6d26b5653f04aaf3e`. The source fingerprint is
`64cce841578714929d10e1f533326fc7ca338dc026a2f7aa04ff66c3c34e70cc`. [Results and commands](Evidence/Cloud-BinEdges66.json)
and [raw outputs](Evidence/Cloud-BinEdges66.zip) are from Linux before the push.

The direct and table routes first passed 28/36 across the original grid cases. Independent projection and density checks passed 22/48 per adapter. Three numerical methods failed. Combined exact grid and fused residual checks now pass 36/36 and 48/48. Each executable also passed 27 statistical expression, 39 fence and 32 lazy list cases. All 59 selected XCTest methods passed.

The [original baseline](https://github.com/airanluo-dot/Axiom/actions/runs/52949222376) remains intact. Repeat python3 script/test_statistical_bin_projection_reference.py on Apple Silicon. Histogram and dot plot interaction and fixed-count compatibility bins still require separate checks.

## StatisticalExpressions66 on `codex/cloud-computation-20261231`, build 66

Parent `e3f631e85631ee8e6315e514dba73f9da6d79a26`. The source fingerprint is
`d3749c230090d1c208a0668d7cc054e35e1aaf656e9ea47959dca9367813449b`. [Results and commands](Evidence/Cloud-StatisticalExpressions66.json)
and [raw outputs](Evidence/Cloud-StatisticalExpressions66.zip) are from Linux before the push.

Integrated histogram, dotplot and boxplot descriptors into the shared evaluator, retained statistical geometry, native Canvas routing, preview and inspector. Original 5/27 results include a missing document title in one baseline request. After restoring that required field and the product implementation, each adapter passed 27/27. All 86 selected XCTest methods, 39 fence checks, 32 list-control checks, 7 point pairs, 11 guide cases and document listing and student controls passed. The older direct binary64 bin-edge discrepancy remains separate.

Repeat python3 script/test_statistical_plot_expressions_reference.py and inspect all three graph types on Mac. Verify Finder selection only when the active workspace has a saved location. The prior point-only native job did not contain these changes.

## ScopedLists66 on `codex/cloud-computation-20261231`, build 66

Parent `831a9192c203300f115a75475d966f113960baaf`. The source fingerprint is
`6a94c87e0b7e95de4483c577bfde4636646385e56ce8e27f17949fd011eb215a`. [Results and commands](Evidence/Cloud-ScopedLists66.json)
and [raw outputs](Evidence/Cloud-ScopedLists66.zip) are from Linux before the push.

The unmodified file list reported directories ending in .axiom as documents. The branch repair passed 14/14 per adapter but also returned an out-of-root alias and ignored recursive=false. The combined reader lists regular workspaces and permitted file aliases, skips broken and directory links, checks cancellation and retains existing sort order and hidden-file handling. All 50 XCTest, one Swift Testing, the original 14 and two new scoped listing checks per executable passed. Both inventory snapshots matched. The 68 scope cases, 12 domain guards, 14 imported evaluations and 11 guide checks per adapter passed.

Rerun python3 script/test_document_list_reference.py after both executable builds. Finder integration and the native file browser remain separate checks. Test on the merged Mac build and preserve the existing 358 acceptance items.

## DistributionControls66 on `codex/cloud-computation-20261231`, build 66

Parent `ab55eba10caff9192146db7fb9794b39568b4af3`. The source fingerprint is
`faa87c297cc5e80d2b1c2003dcfcb2af9934bf6324c091e81f23298c01a9b29a`. [Results and commands](Evidence/Cloud-DistributionControls66.json)
and [raw outputs](Evidence/Cloud-DistributionControls66.zip) are from Linux before the push.

Both regular and optimized Python passed 16 distribution metadata and byte controls, and blocked the real release with the identical 358 unaccepted IDs. Sixteen coverage and sixteen release history checks passed. Read-only GitHub history confirmed the initial channel baseline. Linux correctly refused to inspect Mac installers. No native package inspection, signing service or publication ran in this check.

The next complete Mac workflow runs python3 script/verify_distribution.py after ./script/make_distribution.sh. Compare the mounted read-only DMG and extracted ZIP with the signed source app through artifacts/distribution/Inspection.json. The focused 0b8c184 job predates this change. Actual physical review and all feature acceptances remain pending.

## Native statistical presentation: actual source-specific Linux result

Source `e4f812839ca9a34f00fc790f8b9c47670eb5d920`,
fingerprint `cdb51f0cb7faa8a9e66252b911c0999fdedc02d8a83bba6fd0d678d195cc5539`.
[Run 52948206794](https://github.com/airanluo-dot/Axiom/actions/runs/52948206794)
completed successfully on Linux x86_64 with an unchanged worktree:
66 XCTest executed, no failures or skips; this includes all six new actual
native-adapter regressions. CLI/MCP each passed the unchanged 27 expression
references, and the 32 list-control plus 39 exact-fence checks passed.
[Summary](Evidence/NativeStatistical-e4f8128-Summary.json),
[original 27-case receipt](Evidence/NativeStatistical-e4f8128.json) and
[complete job log](Evidence/NativeStatistical-e4f8128.log) retain source identity
and original responses. The original XML remains in artifact 18322198926.

The selected macOS branches also parsed, using the Linux Swift frontend with an
arm64-apple-macosx27.0 target. That is not native compilation or execution.
SwiftUI/native pixels, statistical document settings/export and physical
acceptance remain pending. PLOT2-017/018/019 have this limited automated evidence;
none of the 358 original final acceptance states changes. No release/tag.

## Statistical configuration and export candidate saved before verification

The product candidate follows `db9e540cb902ae8e7ae37ba210a61a56c48f70c9`.
MathBlock.statisticalPlot, shared document/schema decoding, explicit block-ID
plot selection, native settings and SVG/PNG/PDF routing now use common options.
Original data and bin widths stay in the mathematical source. Statistical
zero-length whiskers are not rendered as extra observations; original geometry
and color positions remain unchanged.

[Contract and verification commands](StatisticalPlotPersistence.md).
The preceding baseline job identifies its unchanged e4f8128 product source;
this new implementation has not executed yet. It is saved for peer review and
targeted real tests, not counted as a pass. No original requirement is removed
or marked accepted, no version/release is published.

## Reproduce statistical export and saved-options gaps before changing product source

Branch `codex/statistical-persistence-20261231`, parent
`e4f812839ca9a34f00fc790f8b9c47670eb5d920`. Product source is unchanged.
The fixed 17 cases per actual helper require real SVG marks for all three chart
types, complete JSON/Markdown/LaTeX/MathML option roundtrips, unambiguous block
selection, and actual configuration diagnostics. Mathematical reference bins and
quartiles use Python Fraction only in this independent verifier; no test runtime
is a product dependency. Original 27 expression, 32 lazy-control and 39 fence
cases remain unchanged. This narrow baseline does not claim XCTest or native
execution; its actual failures will be retained before the implementation.

## Native statistical presentation candidate

Branch `codex/native-statistical-presentation-20261231`; shared source parent
`c3e869fbb89e352a970df1769db75d69f0cd6642`. This preserves the current cloud
`ab55eba10caff9192146db7fb9794b39568b4af3` formula changes and Finder
`23f97743be129aa96e415de6e0b5f92edb7e402d` actions; no concurrent code is reset.

The native canvas, statistical inspector and recognition/typing preview now use
the actual shared statistical descriptors and geometry. Original observations,
member paths, exact outlier classifications, dot topology and color-before-clip
ordering are retained. Point coordinates and scalar function analysis keep their
existing routes. See [implementation and validation](NativeStatisticalPresentation.md).

These changes are saved before execution. The root execution service is
unavailable; focused CI results and the combined native run are pending for this
candidate. The earlier shared `c3e869f` run is
[52947390962](https://github.com/airanluo-dot/Axiom/actions/runs/52947390962);
its result does not establish native visual acceptance for this new code.
All 358 original requirements remain pending final acceptance. No release/tag.

## Native Finder entry beside the existing system file commands

Parent `249de2437174d084ec6766c1e60cd931d921baac`, branch `codex/native-file-actions-20261231`, target remains 0.1.0 Beta 1 / Build 66.

The original 506b355 AX tree actually contains Duplicate, Rename, Move To and Revert To with their system selectors. These commands remain managed by DocumentGroup. Added “在 Finder 中显示” after the save group; it selects the current saved URL through NSWorkspace. An unsaved document has no callback and the command stays disabled. Focused scene values follow the current window and the observable configuration URL after a native rename or move.

The root execution service is unavailable. This small candidate is saved before the next combined native compile; no local execution or Finder interaction is claimed. No redundant unit test was added for this direct system action. Verify its enabled state, correct selected file and window routing in the next authorized Mac UI run. Original 358 requirements and acceptance states are unchanged.

## NormalizedEdits66 on `codex/cloud-computation-20261231`, build 66

Parent `249de2437174d084ec6766c1e60cd931d921baac`. The source fingerprint is
`77fa212e5cb1991e05fa07eba527468f2cf3ac9910e9a39b209ca37d7e2a06f3`. [Results and commands](Evidence/Cloud-NormalizedEdits66.json)
and [raw outputs](Evidence/Cloud-NormalizedEdits66.zip) are from Linux before the push.

A separate test initialization error in the incoming branch was corrected by passing Int64 to Rational. The unchanged editor then reproduced all four normalized-identifier problems. CLI and MCP each went from eight incorrect results of 100 to eight exact results of 6 for the actual generated and reopened expressions. All 23 selected XCTest methods, the original 18 evaluations per helper, 10 binding contexts and the existing recognized LaTeX checks passed.

Run python3 script/test_formula_insertion_boundary_reference.py --exercise-editor against freshly built helpers. Check IME composition and navigation on Mac separately. The compilation failure and subsequent mathematical failures are preserved individually.

## PR 2 original Mac readback from codex/cloud-computation-20261231

Parent `0b8c18459b12e37c28440a25a05f319bf01ce05e`. The [Mac job](https://github.com/airanluo-dot/Axiom/actions/runs/52940573415/job/163905473966)
failed at pointer hover. [Verified archive results](Evidence/Cloud-Native-d47f6f6.json)
and [original file bytes excluding OS diagnostics](Evidence/Cloud-Native-d47f6f6.zip) belong to
`d47f6f677b335a8c57b00918d9ad853a11a9e798`, the merge tree of the same contents as `2348378d5bdaed515b33d1fdec5d2e32c2c08617`.
On macOS 27.0.1 arm64 with Xcode 27.1, 1,322 XCTest and 131 Swift Testing methods
completed with no errors or skips, followed by 54 executable suites. Original
complex, exact polynomial, Core ML recognition, programmatic correction and
network-denied checks are itemized in the report. One disk-write diagnostic
for axiom-mcp recorded 8,589.95 MB over 1,275 seconds without a termination.
Measure repeated model loads separately before attributing this to one request.

The old hover failure prevented drag and autosave on PR 2. See the separate
[successful point run](https://github.com/airanluo-dot/Axiom/actions/runs/52941743467)
and [subsequent UI checks](https://github.com/airanluo-dot/Axiom/actions/runs/52945996033).
Repeat python3 script/run_reference_checks.py and the full packaged Mac suite on
the combined source. Physical acceptance remains open.

## Isolate the native point inspector accessibility recursion on `codex/cloud-student-20261231`

Parent `0b8c18459b12e37c28440a25a05f319bf01ce05e`. Pre-push fingerprint `684d2516fb6c178abcb191a2dc8c9d6a2922107ac702c632beddfdb3f605cbcb`.
[Mac run for 0b8c184](https://github.com/airanluo-dot/Axiom/actions/runs/52945996033) and [original evidence](Evidence/Cloud-Student-0b8c184.zip)
have archive SHA256 `4956f1b57334471bb515a0121375542a04daefc3dab89c87a789dbdea7399c18`.

On 0b8c184 the packaged help and six source/display checks, five audio and typesetting methods and 12 native format exchanges passed. Student curve entry, save/reopen, intersections and independent window passed. After the point (1,2) appeared, XCTest lost the editor. The app report shows SIGSEGV while querying accessibility labels, with recursion depth 5,611. No point drag or autosave completion is credited. This is distinct from the missing value on 92d1709.

The [original report and attachment manifest](Evidence/Cloud-AXCrash-0b8c184.zip)
were extracted from the 162,427,669-byte Xcode artifact using the
[read-only verifier](https://github.com/airanluo-dot/Axiom/actions/runs/52949752267).
Both published digests and the separately acquired manifest matched.
[Verified frames and report identity](Evidence/Cloud-AXCrash-0b8c184.json)
retain the framework call sequence. The stack does not identify one specific SwiftUI view.

The product change is limited to the point inspector. Axis names and values are now part of the selectable text without a second custom label on the same platform view. Canvas accessibility and actual gestures remain unchanged. Check the actual point text, accessibility enabled state, foreground status and original keyboard/mouse assertions. Retain .ips files and independent process reports even if the app has already exited. This is a candidate until the real Mac run finishes.

Linux syntax parsing for the affected macOS Swift sources, metadata checks, actionlint, four UI target checks, 16 transport controls, 12 binding controls, two canvas archive tests and 21 autosave controls passed. These did not exercise the Apple framework.
Run `./script/package_app.sh debug`, then
`python3 script/test_native_student_ui.py --app dist/Axiom.app --output artifacts/native-student-ui`
on an authorized Apple Silicon Mac. Full physical and release acceptance remain pending.

## Focused Mac checks for the new point inspector and offline help bundle

Parent `354fc16c4f179583bc543f3b3461134fceb9f70e`, `codex/cloud-student-20261231`, Build 66.
Pre-push source fingerprint `6510640fd22964b22793ae51a934d19957f193c062b1cded983666832f3cee48`.

Full typed curves, two windows, draggable point and system autosaves are unchanged checks. New assertions require an enabled AX readout, actual point information and compact decimal source. The guide must load all indexed pages from the packaged resources, with its two editable documents. Linux preflight passed nine guide packaging controls, target configuration, Swift syntax parsing and actionlint. Original products, tests and source-specific results are under 354fc16c4f179583bc543f3b3461134fceb9f70e.

Linux checks cover syntax and the historical attachment controls only.
Verify the packaged app with `python3 script/test_native_student_ui.py --app dist/Axiom.app --output artifacts/native-student-ui`
on Apple Silicon. No new native or physical acceptance is inferred.

## PointCoordinates66 on `codex/cloud-computation-20261231`, build 66

Parent `c49e3e10305a6f07063ef75579e7ea7fa8917815`. The source fingerprint is
`0ba8651d588fb4035475ee651361f2ee7124d0e31c7b0f5776d4666ef000a768`. [Results and commands](Evidence/Cloud-PointCoordinates66.json)
and [raw outputs](Evidence/Cloud-PointCoordinates66.zip) are from Linux before the push.

Both helpers went from 0/7 to 7/7 verified drag and readback pairs. Mouse coordinates keep the shortest round-tripping decimal, while an untouched 1/3 or a higher-precision decimal keeps its exact value. A keyboard step now acts directly on graph coordinates. The points inspector uses the same point and axis bindings as plot.interaction. Thirty-four selected XCTest methods, both student cross-reads and the real interface checks passed.

Run python3 script/test_native_student_ui.py --app dist/Axiom.app --output artifacts/native-student-ui on the authorized Mac. The 506b355 readback had a disabled AX readout. Its replacement still needs live confirmation. Physical VoiceOver and trackpad use remain pending.

## 根线程独立原件复核：506学生流程成功，完整Build66仍失败

原源码506b355e的ZIP已通过只读运行[52945302821](https://github.com/airanluo-dot/Axiom/actions/runs/52945302821)独立核对，1项XCUITest、5项原生组件、5项音频及12项格式交换实际通过；57个Canvas探针匹配，点拖动/键盘/Undo/Redo/系统重开和打开文档的自动保存都有原始文件与真实CLI/MCP读回。见[完整复核](NativePointSuccessReview.md)，包括原截图、摘要和仍然存在的AX Disabled、长分数及点导数提示问题。物理验收未完成。

Build66完整运行[52940573415](https://github.com/airanluo-dot/Axiom/actions/runs/52940573415)现已结束：Linux XML为1286 XCTest及73 SwiftTesting全过、无跳过；Mac的54个独立参考脚本全过，最后学生UI仍在旧的点追踪断言失败。实际checkout d47f6f6与PR头2348378整棵树相同；不能把506专项成功记为该完整运行成功。[完整Mac日志与结论](Evidence/Build66-Native-Summary.json)已保存。下一次完整整合必须包含506之后的修复并实际重跑。

## Verified original Mac point workflow and independent Build 66 portable run

Branch `codex/cloud-computation-20261231` at `a60b69cb858e6746556f6011207fae4815be1aac`. Results here are bound to
their original trees. The [Mac run](https://github.com/airanluo-dot/Axiom/actions/runs/52941743467) used `506b355e1633a115a0a245347672065078fb8020`, an
Apple Silicon VirtualMac2,1 with macOS 27.0.1 and Xcode 27.1. All five source,
appearance, AX and SVG tests and five native audio/layout methods passed.
[Archive comparison](Evidence/Cloud-NativeRun-506b355.json) checked the [52 UI attachments](Evidence/Cloud-Student-506b355.zip)
against the actual xcresult envelope and the [104 format files](Evidence/Cloud-NativeFormat-506b355.zip)
against their hashes. Twelve exchanges completed with eighteen inspections.
The original SVG matched all 36 samples at each scale. All three downloaded
archives matched GitHub SHA-256. The full xcresult stays on GitHub.

The typed curves showed (−2,0) and (4,6). All 57 Canvas probes passed. Of the
532 × 354 pixels, 67 changed after reopening and 66 after returning from a second
window, both in small pointer regions. Original and reopened JSON bytes matched.
The third document recorded (2.999999541, 4.000000311) after drag and
(3.199999541, 4.000000311) after the keypress. Undo restored (1,2), redo and
reopen restored the nudged location. The still-open document autosaved disable
and undo after 12.22 s and 15.81 s. Both actual adapters read the files.

The hover value is now correct, but AX marks it Disabled. Mouse-derived
decimal coordinates also expand into long fractions and a point should not
show symbolic derivative errors. Fix Plot2DView, WorkspacePlotInteractions
and WorkspaceInspector. Retest with python3 script/test_native_student_ui.py
--app dist/Axiom.app --output artifacts/native-student-ui on Apple Silicon.
Manual VoiceOver, physical trackpad, listening and release acceptance are open.

The separate [PR 2 Linux result](https://github.com/airanluo-dot/Axiom/actions/runs/52940573415/job/163905474610)
was `d47f6f677b335a8c57b00918d9ad853a11a9e798`, the same tree as `2348378`. Rechecked
[the original archive](Evidence/Cloud-Core-d47f6f6.zip), SHA-256 `a7e9a2868d59f07a8cb0f9768ccec241e64a340c9580ee53c3244b8a9f28a3a1`,
1,286 XCTest, 73 Swift Testing and 54 executable suites, with no skipped tests.
That source predates the AX fix, native help and later mathematics.

## FormulaEdits66 on `codex/cloud-computation-20261231`, build 66

Parent `55f455123d8760f66a220b8bb313ef86b0145005`. The source fingerprint is
`e2474282eba75ebeefe89d28a9b1ca03b89220e2e71c9fbaee1a6545c0e3656a`. [Results and commands](Evidence/Cloud-FormulaEdits66.json)
and [raw outputs](Evidence/Cloud-FormulaEdits66.zip) are from Linux before the push.

The local baseline matched all 18 recorded editor rows. Twelve generated expressions failed, including the incorrect value 100 instead of 6 for a variable followed by a root. With the merged fix all 21 selected editor tests passed and either adapter returned 18/18 correct values. The 10 context cases and 10 parse/value checks on four retained recognition outputs also passed. The latter did not run OCR.

The [original native-independent logs](https://github.com/airanluo-dot/Axiom/actions/runs/52942293421) and both variants are preserved. Rerun python3 script/test_formula_insertion_boundary_reference.py --exercise-editor after building both helpers. The aggregate runner now executes the exact editor model before each replay. Native UI and full acceptance remain pending.

## ConicRange66 on `codex/cloud-computation-20261231`, build 66

Parent `48c336e341c3c84c5d2e20cc7b62a738dce23aa5`. The source fingerprint is
`049ecc7a2a9c0714b28ee5563f63731068d7d05890783a38574c88c34b9cdd14`. [Results and commands](Evidence/Cloud-ConicRange66.json)
and [raw outputs](Evidence/Cloud-ConicRange66.zip) are from Linux before the push.

The unchanged product lost finite conic coefficients in 11 of 14 focused methods and passed only 1/14 real requests per adapter. Integrated 0e11b50 with its exact homogeneous matrix products and bounded coefficient projection. All 159 selected XCTest methods passed. CLI and MCP each passed 14 transform, 29 conic precision, 25 factored conic, 22 linear, 152 planar and 24 arc checks plus 14 arc document readbacks. Eight Fraction controls check the independent verifier only.

The [original CI](https://github.com/airanluo-dot/Axiom/actions/runs/52942064531) failed. The [repair branch](https://github.com/airanluo-dot/Axiom/actions/runs/52942928551) passed its selected Linux checks. The source above also has the new CLI/MCP suite in the aggregate runner. Repeat on the combined Apple build with python3 script/run_reference_checks.py.

## GuideReader66 on `codex/cloud-computation-20261231`, build 66

Parent `d9f98b4bf2f30c69dacb695775a1e6b414c73c04`. The source fingerprint is
`3a62487ef5755d0b3b35d71178aa90b3bc2b60c24180d17b106ca21ab4057998`. [Results and commands](Evidence/Cloud-GuideReader66.json)
and [raw outputs](Evidence/Cloud-GuideReader66.zip) are from Linux before the push.

The Help menu opens a native searchable guide with grouped topics, local links, literal source blocks and independent editable copies of both example documents. A copy receives a new document and revision identity, keeps internal block references and refuses an existing destination. Linux executed 32 XCTest methods, 8 Swift Testing methods, nine installer controls and 11 live operations per helper.

On Apple Silicon compile and open Help → Axiom 使用手册. Verify the native method nativeHelpLoadsTheInstalledLibraryAndBothActualWorkspaces against the packaged Resources, then exercise search, links, the save panel and reopening an independent example. The original 358 requirements remain pending final acceptance.

## InstalledGuides66 on `codex/cloud-computation-20261231`, build 66

Parent `506b355e1633a115a0a245347672065078fb8020`. The source fingerprint is
`8b9d4164786becb165c4890c961cda2209b311ca5b4f2441995f5ff6dbe283a0`. [Results and commands](Evidence/Cloud-InstalledGuides66.json)
and [raw outputs](Evidence/Cloud-InstalledGuides66.zip) are from Linux before the push.

The guide inventory stages 40 files including its index, five schemas, two editable workspaces, a function extension and offline Agent instructions. It excludes test logs, historical captures and maintenance files. Original source files remain available in the repository. The new receipts cover nine installer controls, nine XCTest and five Swift Testing methods. Against the previous binaries only the updated legal notices differed (10/11 checks each). Both rebuilt helpers passed 11/11, including all schemas, both examples and the exact 5/32 extension result. Interface and typed-student regressions passed in both directions.

On Apple Silicon run ./script/make_distribution.sh and python3 script/test_native_bundle.py dist/Axiom.app. The [active native run](https://github.com/airanluo-dot/Axiom/actions/runs/52941743467) targets 506b355 before this packaging change. No new physical or release acceptance is recorded.

## Native trace readout and keyboard focus on `codex/cloud-student-20261231`

Parent `4aaaed67280b3b6b9634e51b6a226b6ca956bcad`. Pre-push fingerprint `3660e666069389bacdd74060e66eff3f638ce2aa78c4acdd8c9f9e9c438f72aa`.
[Mac run for 92d1709](https://github.com/airanluo-dot/Axiom/actions/runs/52936835735) and [original evidence](Evidence/Cloud-Student-92d1709.zip)
have archive SHA256 `cd5ce91601750d735a8f60422680edec5453b57b2bd6b29ac6cecb9f44bd77c8`.

The 92d1709 native run failed before dragging. The pointer rendered the correct visible point and text, yet the Canvas was exposed as Other without a string value. The two equations and intersections, original document readback and second-window edits had already passed. The first two 532 × 354 canvases differ in 68 pixels confined to x=365…373, y=73…81. The new autosave sequence was absent from this source. All three display/editor methods, five audio/layout methods and twelve native format exchanges passed independently.

The [source-specific readback](Evidence/Cloud-NativeRun-92d1709.json)
matches all 31 UI attachments to the exported bytes. The
[format archive](Evidence/Cloud-NativeFormat-92d1709.zip) matches the GitHub digest
and all 104 retained data files. It contains 18 native inspections across 12 exchanges.
The compiled inspector was explicitly excluded by the upload workflow.

A non-hitting AppKit readout tracks the visible Canvas and exposes the current text, label, step navigation and applicable editing actions. It refreshes callbacks on document revisions. Pointer input focuses the canvas and empty locations clear stale coordinates. The unchanged hover assertion now also logs the actual AX properties. Keyboard tests require the blank area to clear before tracing. The focused suite now exercises the native accessibility view and actual SVG decoder too.

Linux parsed the four arm64 macOS Swift sources, checked the Xcode target configuration and workflows, and passed 16 transport controls, 12 evidence checks, two archive checks and 21 autosave verifier controls. None of these executed the new Mac UI.
Run `./script/package_app.sh debug`, then
`python3 script/test_native_student_ui.py --app dist/Axiom.app --output artifacts/native-student-ui`
on an authorized Apple Silicon Mac. Full physical and release acceptance remain pending.

## BoxFences66 on `codex/cloud-computation-20261231`, build 66

Parent `853ab51b7a2a90b13eb42a682946430c751c3d9e`. The source fingerprint is
`03fab0f7b9d72df03e4fc59cf7275ee0c9f23353b1f13190dd2e0abc8102a6f8`. [Results and commands](Evidence/Cloud-BoxFences66.json)
and [raw outputs](Evidence/Cloud-BoxFences66.zip) are from Linux before the push.

Reproduced four failing numerical methods on Linux and 13/39 checks per interface. The original checker sent 13 invalid table.chart requests. Of the 26 valid operations, 13 failed mathematically or in SVG. Merged 0ebb98d and the canonical Build 66 from 2348378. Exact comparisons now search the sorted tails, retaining all duplicates, signed zero and strict fence semantics. All 26 XCTest methods passed, with 39/39 statistical, table and SVG checks and 110/110 descriptive checks in each helper.

The same 100,000 observations gave identical CLI responses. Median wall time of three Linux debug processes including JSON and startup moved from 0.679 s to 0.256 s. The independent [PR 2 run](https://github.com/airanluo-dot/Axiom/actions/runs/52940573415) targets 2348378, without this change. Run the native Core Graphics method, now required in script/check_native_methods.py, on the combined source. List-valued histogram, dotplot and boxplot expressions remain separate work.

## Build 66 整合候选：完整 CI 待本次推送后执行

本记录对应已有 PR #2 的 `codex/build63-20261231` 分支；分支名是历史名称，
产品规范版本仍为 **Axiom 0.1.0 Beta 1**，本次内部构建号为 **66**。
没有发布标签、Release、安装包或最终验收声明。

### 本次基准与实际代码

- 主分支最新核对为 `1d0745ae81c70933db1561661dfa92bdc8ed5745`，保留完整 main 历史。
- 整合第一父提交为当前并行 cloud 的 `e4c96458d692b2eab46fbf87054f5ddba0d09819`。
  它已经包含此前圆弧、复数、原生识别、模型路径、列表惰性条件、自然语言精度、
  音频、文件交换、原生多窗口/点测试及 SVG 解码测试等累计工作；没有从快照回退。
- 几何保留当前 cloud 的共享插值方法，以及已合并的 `b5c2bdc2` 原生完整委托；
  同时保留三维异号端点、反向参数、真相消及非零下溢控制。两种共享零符号实现已
  逐段核对，最终集成仍须独立运行；最新直线容差、投影和 typed `resource_limit`
  改进不回退。夹具等价数值书写差异保留 cloud 原文。
- 双语显示采用 cloud 后续 `LearningReference` 共享词条与 `learning.terms` 接口，
  保留32个离线术语的中英文解释、例子和实际推导规则名，不把新功能退回早期四条
  显示补丁。原生布局及 VoiceOver 仍待验证。
- 合并 `ae1f2d95` 的原生自动保存测试：系统首次保存后，真实界面禁用点块、
  等待磁盘 false、原生 Undo、等待磁盘 true，再系统重开和 CLI/MCP 读回。
  初次保存后不再按 Command-S，不调用产品写入方法或 helper 写接口。
  原曲线、多窗口、拖动、键盘移动及完整撤销重做断言保留。
  四阶段原件、摘要、mtime、单调时间和全部字段验证见
  [NativeAutosaveValidation.md](NativeAutosaveValidation.md)。
- 全套工作流在 Linux 和 Mac 编译前补上 `verify_swiftmath.py`；
  保留并重跑既有 portability 步骤内的21个合成自动保存证据控制。
  它们只检查证据读取器，不是原生自动保存的通过结果。

### 已真实运行的历史源码证据

以下记录均绑定各自源码，**不能当作 Build 66 的运行结果**：

| 真实源码 / 运行 | 已取得的结果 | 证据 |
| --- | --- | --- |
| `b5c2bdc2` / [52938364155](https://github.com/airanluo-dot/Axiom/actions/runs/52938364155) | Linux 154 XCTest；CLI/MCP 各20测量、17残差、22线性、152平面参考全过，四个派生负零分支恢复 −π | [原始结果及映射](Evidence/GeometryLinear-Passed/Summary.json) |
| `ecc0a4c9` / [52935391649](https://github.com/airanluo-dot/Axiom/actions/runs/52935391649) | 14 XCTest；保留文档变量的9个原始精度请求在两接口全部通过 | [源码与原始结果](Evidence/NaturalPrecision-After/SourceIdentity.json) |
| `661275de` / [52935606103](https://github.com/airanluo-dot/Axiom/actions/runs/52935606103) | 64 XCTest、4检查器控制及39个原请求/接口通过；后续 cloud 音频采样实现仍须本次原生验证 | [原始汇总](Evidence/Tone-Shared-661275d-Summary.json) |
| `7fc342f9` / [52933142628](https://github.com/airanluo-dot/Axiom/actions/runs/52933142628) | macOS27.0.1 / Xcode27.1 ARM64 VirtualMac2,1：3原生组件测试和1条真实14步界面测试通过，两份系统保存文档分别由两helpers读取 | [真实多窗口记录](Evidence/NativeMultiwindow-7fc342f.json) |
| `2d85afd0` / [52935568785](https://github.com/airanluo-dot/Axiom/actions/runs/52935568785) | Python编译、16原运输控制、12绑定控制及项目配置通过；未执行点界面 | [驱动检查记录](Evidence/NativePointUIControls-2d85afd.json) |

另一个外部点交互原生任务 [52936835735](https://github.com/airanluo-dot/Axiom/actions/runs/52936835735)
测试的是 `92d17096`，不含自动保存增量；其完成后的原始日志应单独读取和记录，
不能把运行中步骤状态写成本次全部通过。

### 本次提交前结论与推送后验证

当前只完成源码、差异、原 358 项 ID/文本/状态及历史证据核对；
主执行环境仍无法连接，未声称主线程本地运行 Python、Swift 或 Xcode。
并行 cloud 的实际预推送检查保存在 Cloud-GliderIntegration65、Cloud-LearningTerms65、
Cloud-AutosaveControls65 的 JSON/ZIP 中；根线程已读取收据和代码，尚未独立读取这三份
ZIP 的每项原始内容。它们均不替代接下来针对 Build66 的完整 CI。
提交推送会由现有 PR 工作流生成本次实际 sourceCommit、sourceFingerprint、原始 XML、
协议响应、原生截图和文件字节。新结果应追加独立记录，不重写旧失败。

完整工作流保留所有独立数学参考、真实 CLI/MCP、原生编译/启动/打包，
移动后验证、原始手写及图片识别、单独校准的网络禁止验证、AppKit SVG、
实际 PNG/PDF 读回、原生音频渲染，以及原曲线/多窗口/点/自动保存 UI。
单项失败仍运行其余独立诊断；总体结果必须如实失败。

版本唯一手改文件为 `Sources/AxiomVersion/Resources/Version.json`；
生成命令为 `python3 script/version.py`，由实际 CI 执行，其余版本字段未手改。
[Build66Integration.json](Build66Integration.json) 保存整合父提交、
模块来源、源特定证据及尚待执行的范围。

### 仍未完成和下一步

1. 读取本次 Linux、Apple Silicon 全套实际结果，原始失败不得移除、放宽或跳过；
   对第一处真实失败作针对性修复并验证，同时保留其余独立诊断。
2. 完成统计图边界的原始数值复现，以及矩阵/分段/符号/三维/动态几何等原矩阵
   尚待验收的全部能力。统计图单独分支的 checker 操作名错误与数学错误分开记录。
3. 原生自动保存、SVG、最新音频及完整点交互仍需对应本次源码的实际证据；
   CI 虚拟 Mac 不代表用户物理 Mac 的触控板、中文输入、VoiceOver、离线识别语料、
   系统集成和性能已经验收。
4. 原 **358** 项 ID 和需求原文全部保留，全部最终验收仍为 pending。
   部分测试条目数和构建号不换算为完成率。`AcceptanceEvidence.json` 和
   `script/release_gate.py` 的全目标验收未通过之前不得发布。

以下按提交保存的历史段落只描述各自当时源码；遇到旧“尚未产生”或旧失败结论，
优先采用同源码实际 CI 和上面的当前接续记录，不能将历史快照当作最新状态。

## AutosaveControls65 on `codex/cloud-computation-20261231`, build 65

Parent `03fdcbb7e0c453e182ba29b0a0a492b395276bf8`. The source fingerprint is
`e88314f9476284a922bb336065de620c90099fc731f28a57ecaab1f7ba986b80`. [Results and commands](Evidence/Cloud-AutosaveControls65.json)
and [raw outputs](Evidence/Cloud-AutosaveControls65.zip) are from Linux before the push.

Integrated the open-document autosave and undo flow from ae1f2d9. The new controls verified 21 acceptance and refusal paths without writing a workspace. Both previous Mac archives and the old two-window file remain readable. The added negative execution confirmed that ordinary readback cannot satisfy an autosave requirement.

[Disk evidence requirements](NativeAutosaveValidation.md) apply to the next
combined native build. The running 92d1709 job predates this feature. FILES-009
remains open until the real system writer completes both observations.

## Independent geometry CI retained

The [focused b5c2bdc run](https://github.com/airanluo-dot/Axiom/actions/runs/52938364155) passed 154 XCTest and the 20, 17, 22 and 152 cases per adapter. Confirmed its source tree and XML in [the archive](Evidence/GeometryLinear-Passed/Summary.json). The latest combined implementation is 4cca2e6 with its own Linux result. This merge changes documentation and evidence only. Next integrate autosave and inspect the pending Mac workflow.

## GliderIntegration65 on `codex/cloud-computation-20261231`, build 65

Parent `9e542956cc5c4b7cee76e0cf1c89224a38ad7274`. The source fingerprint is
`5c8b73eff28dd9940fe0b57b498e0aa3471e5c3bbebf97d758c0e2de3bba95b9`. [Results and commands](Evidence/Cloud-GliderIntegration65.json)
and [raw outputs](Evidence/Cloud-GliderIntegration65.zip) are from Linux before the push.

Combined the signed-zero changes from b5c2bdc without adding a second interpolation implementation. Native segment endpoints now pass through the same code as interior and typed values. Linux passed 221 XCTest, three Swift Testing checks, all 22/22 sign and range requests and all 140 elementary complex cases per interface. Constraint, planar and arc reference suites also passed.

The [original failure archive](Evidence/GeometryGliderZero-Baseline/Summary.json) remains unchanged. Next integrate ccd8c84 evidence, open-document autosave and statistical plot checks before the combined Mac run.

## LearningTerms65 on `codex/cloud-computation-20261231`, build 65

Parent `e12bccbf03c85486b61a47dc8e28a06f0a303868`. The source fingerprint is
`60e8256568324ae4cb37020593eaa8d80c5cecda45870e3bdf22bf7ee7666b70`. [Results and commands](Evidence/Cloud-LearningTerms65.json)
and [raw outputs](Evidence/Cloud-LearningTerms65.zip) are from Linux before the push.

Integrated e22ac56 and added the shared learning.terms operation. The learning inspector now searches 32 offline concepts with bilingual definitions and examples. The same source names 39 derivation rules and dynamic standard-function and chain-rule cases. Linux passed 74 XCTest. CLI and MCP matched on 19 term queries including 16 distinct rule IDs from real solver derivations. Search never evaluates the input.

The [Agent guide](AgentAPI.md) includes the offline search and rule lookup.
Run `python3 script/test_interfaces.py` after compiling both helpers. Inspect
the native disclosure groups and language switch on the next combined Mac run.
Next reconcile signed glider zeros and verify packaging and distribution.

## SVGDiscovery65 on `codex/cloud-computation-20261231`, build 65

Parent `7914bf959dab7f47057fd94c874189aa47ca3859`. The source fingerprint is
`da92b1c6262bb554360cada83b8545f824107f817f7bf8b25c9cd5b6a8283517`. [Results and commands](Evidence/Cloud-SVGDiscovery65.json)
and [raw outputs](Evidence/Cloud-SVGDiscovery65.zip) are from Linux before the push.

Integrated 72c5636 and required named native test execution alongside actual AppKit SVG raster evidence. Linux parsed the Apple source and passed the 60 shared exchanges. The XML checker recognized the original three appearance/source cases and the historical recognition case. It rejected an older report without the required SVG test. No Linux raster result is asserted.

[SVG controls](NativeSVGDisplayValidation.md) describe the new native method
and its required files. Next verify publication metadata, packaging and actual
rendering in the combined PR. This checkpoint does not grant physical acceptance.

## HistoricalReadback65 on `codex/cloud-computation-20261231`, build 65

Parent `8980bdb5b900d43412d2314ad1396a660608581e`. The source fingerprint is
`0941b011819b7ad3c05f457add18ff1d259c39fe920e454402f432792978801f`. [Results and commands](Evidence/Cloud-HistoricalReadback65.json)
and [raw outputs](Evidence/Cloud-HistoricalReadback65.zip) are from Linux before the push.

Merged the original Build 63 diagnostics and subsequent angle, discrete and format evidence branches with no changes to product source. Checked the Git object identity and SHA256 of eleven archived files. The historical-only runner refused this newer product as expected. A separate run passed all four original numerical inputs through both current helpers, including exact/real large angles and the two extreme matrix identities. The workspace angle check also passed both directions.

Historical scripts remain scoped to their named branches. Next integrate the
SVG and bilingual controls, keep developer-only archives out of packaged
application resources and validate the distribution. The [Mac job](https://github.com/airanluo-dot/Axiom/actions/runs/52936835735)
uses 92d1709. No replay is counted as actual Apple execution.

## NaturalHistory65 on `codex/cloud-computation-20261231`, build 65

Parent `6f48bda038c554bf85d50863301400a28de3a7c6`. The source fingerprint is
`d34029136562764619e714be79cb6f01b3fc95bc964791df4061380c9fd3d2c8`. [Results and commands](Evidence/Cloud-NaturalHistory65.json)
and [raw outputs](Evidence/Cloud-NaturalHistory65.zip) are from Linux before the push.

Verified identical fixed natural inputs on both independent CI sources. The original two failures in 78cabcc reached 9/9 on ecc0a4c and this combined Linux checkout, per interface. The retained CI reports are separate from local evidence.

See [the original and current evidence](NaturalPrecisionContext.md). Next preserve the remaining focused checks and integrate native SVG rendering.

## GliderZeroSigns65 on `codex/cloud-computation-20261231`, build 65

Parent `8a414ba48964fc77aeb4e322e8bfae75d593cf0a`. The source fingerprint is
`4d4beedfb1f540ed4d3ac960ec0f1d4ab7627094906e4f8aa60757bb6918e985`. [Results and commands](Evidence/Cloud-GliderZeroSigns65.json)
and [raw outputs](Evidence/Cloud-GliderZeroSigns65.zip) are from Linux before the push.

The four added complex branch checks initially returned positive pi when the selected coordinate was negative zero. Shared segment interpolation now keeps endpoint and constant-axis signs without relabeling exact coordinates. Both interfaces passed 22/22 linear, 17/17 constraint, 20/20 range, 152/152 planar, 99/99 spatial and all arc checks. Linux passed 269 XCTest and four Swift Testing methods. The separate complex elementary set retained 140/140 through the ABI and both helpers.

[Linear measurement details](GeometryLinearProjectionRange.md). Next combine the
additional original evidence and native SVG/UI work, then check the actual
distribution. Darwin verification still awaits the fresh combined PR.

## ToneSamples65 on `codex/cloud-computation-20261231`, build 65

Parent `a55b817be366173d1cd0142e34194a39ce79c3e1`. The source fingerprint is
`0daac2f99705edd7d5255a8fdb20cb490320570cb1a0be1cb9ce02320985043f`. [Results and commands](Evidence/Cloud-ToneSamples65.json)
and [raw outputs](Evidence/Cloud-ToneSamples65.zip) are from Linux before the push.

The nonmusical sine renderer is now shared between the actual source node and direct numerical tests. Silent output is flagged explicitly. An unrepresentable nonzero Float32 amplitude is rejected before changing the active controls. Linux passed 23 XCTest, three real sample-generation tests, 39 references per interface and four checker controls. The tested buffers stayed continuous across size changes and returned to zero after a fade.

The [Mac job](https://github.com/airanluo-dot/Axiom/actions/runs/52936835735)
exercises an earlier renderer. The combined PR must independently validate this
new render callback. Next restore the glider signed-zero cases and stage the
distribution checks. No sound-device acceptance is inferred.

## PointDriverIntegration65 on `codex/cloud-computation-20261231`, build 65

Parent `f5af857b82d40963843d3d86dd9b75fbd05344e3`. The source fingerprint is
`7b57fe1f304587c92788661919bd046fccda4edd71280a3f9b6e25d7a9cd2854`. [Results and commands](Evidence/Cloud-PointDriverIntegration65.json)
and [raw outputs](Evidence/Cloud-PointDriverIntegration65.zip) are from Linux before the push.

Integrated point dragging, keyboard movement, undo and redo, and the original two-window Mac records. Both recorded native runs passed byte-level replay against archived documents, actual canvas images and structured results. All 27 captured records for 7fc342f match the original attachment. The current helpers also read its original graph file. The point gesture additions await a new native result.

[Two-window Mac data](Evidence/NativeMultiwindow-7fc342f.json) and
[original archive](Evidence/Cloud-Student-7fc342f.zip) belong to 7fc342f. The
[separate 92d1709 Mac run](https://github.com/airanluo-dot/Axiom/actions/runs/52936835735)
adds drag, tracing, image and audio tests. Inspect these before updating their
individual verification states. No physical acceptance is claimed.

## LinearSupport65 on `codex/cloud-computation-20261231`, build 65

Parent `0d42fdeedea0b0289b83cd42f301ca2629f6617c`. The source fingerprint is
`bd6655673357e72868b1541699a73749e60db07729d78c265a234a100a40351b`. [Results and commands](Evidence/Cloud-LinearSupport65.json)
and [raw outputs](Evidence/Cloud-LinearSupport65.zip) are from Linux before the push.

Integrated 8efd888 with the same stable inline label for both adapters. A new exact-coordinate regression covers premature rounding of a subnormal determinant. The original typed range error and node label are both required. Linux passed 227 XCTest, three Swift Testing cases and the original 18 linear, 17 constraint, 20 range, 152 planar, arc and nine natural command references through both helpers.

See [linear projection behavior](GeometryLinearProjectionRange.md). Next retain
the current combined Mac interaction evidence, review the independent
formula context and tone branches and verify the distribution. Native and
physical acceptance remain source-specific and pending.

## StoredLineInputs65 on `codex/cloud-computation-20261231`, build 65

Parent `d7befd540d192cfc92e329857e00da1233977a6c`. The source fingerprint is
`e0ee1c9e2e9190b7356bcccbb148160eee66c7e934ad414178256b2d4da8b8e5`. [Results and commands](Evidence/Cloud-StoredLineInputs65.json)
and [raw outputs](Evidence/Cloud-StoredLineInputs65.zip) are from Linux before the push.

Integrated f8398f5 with four additional raw-coordinate cases. Preserved the exact 14 earlier requests and error codes. The half-minimum must return resource_limit and both specific range message fragments. Linux passed 191 XCTest, four Swift Testing cases, both adapters at 18/18, and the original 17, 20, 152 and closed-arc references.

The historical f1f9c90 error envelope used the generic operation code.
The current source already preserves the original resource error. Next combine
8efd888's stable inline context and strengthen homogeneous scaling.
Actual native rendering and physical acceptance await the combined build.

## LinearRange65 on `codex/cloud-computation-20261231`, build 65

Parent `e71a85ac11cb22d5966d79322ec30cfca350663d`. The source fingerprint is
`c93711d82c51389e2012fd18bf3f13cc93e865b46bd7c96b218e5cadb44d8f52`. [Results and commands](Evidence/Cloud-LinearRange65.json)
and [raw outputs](Evidence/Cloud-LinearRange65.zip) are from Linux before the push.

Merged f1f9c90 and checked the original 14 requests, up from 7/14 to 14/14 per helper. Segment interpolation, exact drag ratios and line residuals no longer need a representable intermediate displacement. Static free points retain their binary64 type and signed zero. Line projections cover a foot that remains finite when the distance does not. Linux passed 254 XCTest, four Swift Testing cases and all selected helper references.

The per-protocol [baseline](Evidence/Cloud-LinearInputsBefore.json) and the
unmodified failing request archive remain available. Next merge the additional
stored line controls from f8398f5, retaining the original, more specific
`resource_limit` code and the additional message requirements. Mac gesture
execution is [tracked separately](https://github.com/airanluo-dot/Axiom/actions/runs/52936835735).

## LinearInputsBefore on `codex/cloud-computation-20261231`, build 65

Parent `bea175ace144468caf79644541923420165edfca`. The source fingerprint is
`712ce12206fe8f33dd6306e74d3bc59b05745998443a1cf883f3f188ff368185`. [Results and commands](Evidence/Cloud-LinearInputsBefore.json)
and [raw outputs](Evidence/Cloud-LinearInputsBefore.zip) are from Linux before the push.

Reproduced 7 failed methods out of 9 new geometry regressions. Both helpers passed 7 of 14 original linear cases. Stored inputs at the smallest positive coordinate went through exact decimal interpretation. Projection of tiny or huge segments collapsed, and a representable final distance could suffer intermediate overflow. These are observed failures.

Next integrate f1f9c90 and check all raw inputs and signed zeros. This baseline is intentionally failing.

## Integrated point, native format and offline tone verification

Parent `2aa7098fd20269c0a66cca68edd279137b29a801`, `codex/cloud-student-20261231`, Build 65.
Pre-push source fingerprint `c541ce3cca455825175c4c080ea1cd8dac783b8a90ff9b2ca75981607c5718b0`.

The prior 7fc342f compact Mac archive and original 27 files are retained. The next Mac job runs the source and appearance methods, five actual AVAudioEngine and Core Text tests, all twelve PNG/PDF exchanges and the extended original student plus independent point gesture workflow. Each real Apple check can record failures independently. Local syntax parsing, actionlint, 28 transport controls, 15 image-verifier controls and historical canvas replay passed. The new workflow has not run locally.

Linux checks cover syntax and the historical attachment controls only.
Verify the packaged app with `python3 script/test_native_student_ui.py --app dist/Axiom.app --output artifacts/native-student-ui`
on Apple Silicon. No new native or physical acceptance is inferred.

## Actual native multiwindow evidence retained

Source `7fc342f9dfa52d29f13a1a15938791c10098ab0d`, Build 65, passed [native run 52933142628](https://github.com/airanluo-dot/Axiom/actions/runs/52933142628): three native editor/appearance component tests and one complete 14-step UI flow, both actual documents read back by CLI/MCP. All three canvases were 532x354 with 19 original probes each; save/reopen PNGs identical, post-window PNG has a different hash and shows a hover marker, while retaining all probes. Source artifact 18316817470 was independently downloaded and hashed in reader 52935786157. Original log, parsed review and two raw screenshots are preserved in Docs/Evidence/NativeMultiwindow-7fc342f*. Only source-specific partial coverage is recorded; current later code, point interaction, native tone and physical acceptance remain pending.


## Native point interaction validation prepared

Base `bea175ace144468caf79644541923420165edfca`; adds a real third-window UI flow for literal point drag, pointer/keyboard trace, keyboard movement, document Undo/Redo and native save/reopen. Both packaged readers inspect the actual edited file through read-only document.open and plot.interaction. Original student curve assertions are unchanged. Code is committed for the next combined native run; no macOS, physical trackpad or coverage acceptance pass is claimed. See Docs/NativePointInteractionValidation.md.


## NaturalContext65 on `codex/cloud-computation-20261231`, build 65

Parent `fc76c4fc33af21a9a10b9ab6585b6baf78641554`. The source fingerprint is
`b5564b7eb55a7b7ef80cf383d6d91dc64465009f8ced7d845d6fc200c6138f27`. [Results and commands](Evidence/Cloud-NaturalContext65.json)
and [raw outputs](Evidence/Cloud-NaturalContext65.zip) are from Linux before the push.

Fixed natural-command integration and equation solving with a professional precision preference. Document bindings resolve for ordinary operations. Only scalar decimal evaluation defers its source definitions. Preview preserves the requested digits. Linux passed 185 XCTest and two Swift Testing cases. Both actual interfaces improved from 7/9 to all nine fixed cases and retained high-precision, context, polynomial and lazy-angle results.

See [the natural syntax and precision contract](NaturalPrecisionContext.md).
Next check 3ba6933 and its original linear projection inputs, and review the
[Mac two-window job](https://github.com/airanluo-dot/Axiom/actions/runs/52933142628).
All original requirements remain pending final acceptance.

## ToneSessions65 on `codex/cloud-computation-20261231`, build 65

Parent `906d8ecc6a15c648d74238da1ad5853e9199c41a`. The source fingerprint is
`9e09402f3164c7c45ffa2a5e329f3a5dc2bb3bfe2c2ecb8b8cc4dda98ba24ec1`. [Results and commands](Evidence/Cloud-ToneSessions65.json)
and [raw outputs](Evidence/Cloud-ToneSessions65.zip) are from Linux before the push.

Integrated a341ac5. Two new failed consent tests reproduced inherited playback on added items and automatic reactivation when a number became a tone. Explicit per-window authorization now applies only to selected active items. The last removed or stopped signal mutes the session. Linux passed 118 XCTest, five Swift Testing cases, 39 tone references, 32 list controls and both angle document directions. Actual Apple rendering remains pending.

[Playback and degrees of verification](Tone.md). Check the native offline audio
renderer and active formula layout in the combined Mac suite. Next resolve
coordinate tracing and the independently reported natural input and linear geometry
failures. Do not infer audible output, physical acceptance or publication.

## SharedTone65 on `codex/cloud-computation-20261231`, build 65

Parent `1d6740d5e54e9373abd79550e0d99942327dfb6c`. The source fingerprint is
`a1ab42ef4e762c8b63cdaa6e4ee0fba91da63d5931d5081297af65cd2fde25d9`. [Results and commands](Evidence/Cloud-SharedTone65.json)
and [raw outputs](Evidence/Cloud-SharedTone65.zip) are from Linux before the push.

Added the bounded tone descriptor and exact gain rules from 497c670. The earlier executable passed 2/39 cases per interface. The merged CLI and MCP each passed 39/39. The original Linux compile error at WorkspaceToneTests.swift:61 was reproduced. Formula preparation now runs on both platforms, with the actual width and height assertions in the native Core Text test. All 88 selected Linux XCTest, four verifier controls, both 14-case document flows and the 32-case lazy list suite passed.

[Typed tone scope](Tone.md). Next exercise graph tracing without side effects,
check the math-to-sound mapping and run the native Core Text method on Mac.
These Linux results include no audible or physical tests.

## NativeFormatChecks65 on `codex/cloud-computation-20261231`, build 65

Parent `e5394ce1a45a95c8b2e9e2ca2ad1643b5a2bcde6`. The source fingerprint is
`18d17874bfeca088d960a23bba1c94a7f8c9a1ed55b1b640a92e188dcc736ecf`. [Results and commands](Evidence/Cloud-NativeFormatChecks65.json)
and [raw outputs](Evidence/Cloud-NativeFormatChecks65.zip) are from Linux before the push.

Integrated 95be0a2, retained both prior verifier receipts and registered the native PNG/PDF flows on the PR and release jobs. The packaged verifier checks the actual resource location. Linux passed all 15 verifier-only controls and all 60 portable file exchanges with real helpers. Normal native mode was correctly rejected before executing rendering on Linux.

See [native PNG and PDF checks](NativeFormatValidation.md). The next combined
Mac build must run `python3 script/test_native_format_roundtrip.py --app dist/Axiom.app`.
The fixed 12 flows and 18 inspections have no new native result at this checkpoint.
Next integrate the pure-tone descriptor and check actual offline packaging.

## OfflineChecks65 on `codex/cloud-computation-20261231`, build 65

Parent `81a0b9634c5eb1dde7f3098a0bb65195ff818057`. The source fingerprint is
`ae0cba359709ca85504071c4e71c244de9000819ae610bd2ed19488dd5ba36ed`. [Results and commands](Evidence/Cloud-OfflineChecks65.json)
and [raw outputs](Evidence/Cloud-OfflineChecks65.zip) are from Linux before the push.

Integrated the independent denial wrapper. The ordinary Mac helper and image checks stay separate from two network-denied repetitions, so a missing isolation service does not suppress other diagnostics. Linux passed seven control methods, including a live loopback exchange, and explicitly refused the Mac-only execution. No offline product result is claimed.

[Isolation procedure](NativeOfflineValidation.md). NATIVE-003 and NATIVE-004
need actual packaged execution. Next combine the native PNG/PDF validation,
then inspect the PR results for all independent jobs.

## IndependentWindows65 on `codex/cloud-computation-20261231`, build 65

Parent `c66511c0c6957e033a28cb459f63a80633290e7e`. The source fingerprint is
`594d2e9876c64a25bf3c26dde82775098b2f94d7f7a31f4c02b0eaaca1218228`. [Results and commands](Evidence/Cloud-IndependentWindows65.json)
and [raw outputs](Evidence/Cloud-IndependentWindows65.zip) are from Linux before the push.

Integrated the two-window XCTest changes from 08d9f4a and 7fc342f. The current verifier checks both native files, three canvases, block identity and the visible undo and redo sequence. Linux passed 58 XCTest, three Swift Testing cases, two student workflows, a read of the earlier UI file and both 14-case angle exchanges. The new second-window workflow has no Linux UI result.

Read the [focused Mac run](https://github.com/airanluo-dot/Axiom/actions/runs/52933142628)
for 7fc342f. The [previous source](Evidence/Cloud-Student-cea46e9.json) exercised a single document.
Next integrate the calibrated offline and native PNG/PDF checks in the full workflow.

## Native SVG decoder evidence still required

Branch `codex/native-svg-20261231`, parent `c66511c0c6957e033a28cb459f63a80633290e7e`, Build 65.
Added one native-only test for the AppKit decoder actually used by image blocks:
the unchanged original SVG must match an independently encoded original PNG at
72 interior pixel observations across 1x and 2x. It has not executed on macOS.
[Exact scope and command](NativeSVGDisplayValidation.md). Preserve any real decode
or rendering failure; byte roundtrips do not stand in for native SVG display.
Next include this test in the same combined native run; no additional focused
Mac build is triggered by this checkpoint.

## ConstraintProbeMerge on `codex/cloud-computation-20261231`, build 65

Parent `e11db395e10ea14b0a99fdf471ecd0bd8081f86f`. The source fingerprint is
`90412f283501989be7610ef05a90a1cdbc2ce8c0e06f04513207cf4a6f3fc8d3`. [Results and commands](Evidence/Cloud-ConstraintProbeMerge.json)
and [raw outputs](Evidence/Cloud-ConstraintProbeMerge.zip) are from Linux before the push.

Integrated 8a1b2fb including its residual failure record and subnormal-probe regression. The solver uses incident geometry per point and common binary units. It rejects a nonzero trial coordinate that would round to zero. Linux passed 191 XCTest, 6 Swift Testing methods, all 17, 20 and 152 geometry cases per helper, the arc checks and 61 projection plus 99 residual ABI comparisons.

See [solver details](GeometryConstraintResiduals.md). Further work covers the
real multiwindow flow, offline packaged checks and native file rendering.
The mathematical change still needs Darwin validation.

## LengthSourceMerge on `codex/cloud-computation-20261231`, build 65

Parent `f5aee34b8e02910be4ed77c8fd12bf1d1450359f`. The source fingerprint is
`0781d3573846c80b953fa1b034690bf54f209fcbe86768a6a54029b5bc8eaba5`. [Results and commands](Evidence/Cloud-LengthSourceMerge.json)
and [raw outputs](Evidence/Cloud-LengthSourceMerge.zip) are from Linux before the push.

Merged 57edf7b with its real failure receipts and explicit rejection of an invalid external circle. The rationalized difference uses the integrated GMP/MPFR primitive, including an exact tie decision on the original tolerance. All 114 selected XCTest, 17 residual, 20 range, 152 planar, 61 projection and 99 native length checks passed on Linux.

Next integrate 8a1b2fb and its additional probe regression, then repeat the
native Mac workflow. The source-specific original files remain unchanged.

## LengthResiduals on `codex/cloud-computation-20261231`, build 65

Parent `bcd082f1361b8c2b38900d9121bef90331404c96`. The source fingerprint is
`243079c8f7c8ad6e636376ab89fd4774e01d926e1713cd6b73090e83533b295f`. [Results and commands](Evidence/Cloud-LengthResiduals.json)
and [raw outputs](Evidence/Cloud-LengthResiduals.zip) are from Linux before the push.

The seven original range methods initially had six failed methods. CLI and MCP each improved from 3/17 to 17/17 with identical request fixtures. All 152 planar cases and 20 adapter checks still pass. Linux passed 189 XCTest and 6 Swift Testing cases, plus 99 segment comparisons and the original 61 independent projection ABI checks. This includes signed, subnormal and overflowing segment pairs and a rounding boundary requiring 4096-bit refinement.

The native ABI and original failed inputs are in the [receipt](Evidence/Cloud-LengthResiduals.json).
Next reconcile 57edf7b and retain its original CI files. The same mathematical
projection must run on Darwin in the combined PR. Further constraints,
interactive editing and physical acceptance remain open.

## Two live Mac documents, undo and independent file readback

Parent `08d9f4ada4fe9692a97ac1cad90f12597340bae6`, `codex/cloud-student-20261231`, Build 65.
Pre-push source fingerprint `ba4cd42177b72223a599bc4ebeea23f9a2e56292837696df2e482ed89db8a661`.

Integrated the real 08d9f4a interactions. Use the native window title attribute observed in the earlier tree. The current validator requires an independent file, unique document and block identities, the four edit counts and all three original canvases. Both packaged helpers read the second document without writing it. The original one-window archive remains independently testable. Swift ARM64 parsing, actionlint, Xcode scheme checks, 28 transport controls and the saved 18-file evidence replay passed. The focused job also requires the source, motion and card rendering tests.

Linux checks cover syntax and the historical attachment controls only.
Verify the packaged app with `python3 script/test_native_student_ui.py --app dist/Axiom.app --output artifacts/native-student-ui`
on Apple Silicon. No new native or physical acceptance is inferred.

## Two live native documents and Undo/Redo

Branch `codex/native-multiwindow-20261231`, parent `bcd082f1361b8c2b38900d9121bef90331404c96`.
The student UI test now continues after its original unchanged checks: it opens
an independent document, reads a typed calculation, inserts/undoes/redoes a block,
saves that second file through NSSavePanel, then checks the original window and
file remain unchanged. The archived cea46e9 pass is a separate source.
[Exact interactions and remaining verification](NativeMultiwindow.md).
No native pass is claimed for this new test. Next include it in the combined
Mac build with the geometry, format, audio and network-denial changes.

## StudentArchiveCheck on `codex/cloud-computation-20261231`, build 65

Parent `0c95514467c5926b4df7116ace1d86fc16a6c19c`. The source fingerprint is
`7a3c64e28b7b749d433a6a031b0d7c4362d3bd03b49bf10667de8f9e5eda9c4d`. [Results and commands](Evidence/Cloud-StudentArchiveCheck.json)
and [raw outputs](Evidence/Cloud-StudentArchiveCheck.zip) are from Linux before the push.

The separate cea46e9 Mac debug test completed the typed student workflow. Actual system panels saved and reopened the file. Both canvases were 532 × 354 with identical PNGs. All 19 probes passed on both, along with both exact intersections and two packaged readbacks. On this Linux checkout the strengthened verifier rechecked the 18 originals against the actual xcresult attachment, rejected 11 altered controls, and read the original Mac document with the current Build 65 helpers.

[Mac source record](Evidence/Cloud-Student-cea46e9.json),
[original screenshot](Evidence/NativeStudent-cea46e9-Reopen.png),
[Apple job](https://github.com/airanluo-dot/Axiom/actions/runs/52928668157/job/163865844225).
The Mac debug result predates the current Build 65 integration. Next reproduce
064f381 and repeat the GUI workflow in a fresh combined PR build. Physical
acceptance, broader image/pen use and the complete Beta remain open.

## DisplayPreferences on `codex/cloud-computation-20261231`, build 65

Parent `8f1bf0e810a7b8a49cba20dcc3123cb4a40ad3c5`. The source fingerprint is
`d89ba5d476ce96e8cbebf9b50633f68e7532ea4e7806f69f96da04076c1c6999`. [Results and commands](Evidence/Cloud-DisplayPreferences.json)
and [raw outputs](Evidence/Cloud-DisplayPreferences.zip) are from Linux before the push.

The notebook uses an animation-free selection transaction under Reduce Motion. The SceneKit adapter disables inertia without changing the document pose. Card backgrounds respond to Reduce Transparency and Increased Contrast. The 3D diagnostics no longer cover the viewport. ARM64 Swift syntax parsed. Linux passed 65 XCTest, 14 Swift Testing cases and both real protocol checks, including live timers, slider playback and undo. The two new native rendering/camera methods still require macOS.

NATIVE-010, NATIVE-013 and NATIVE-014 have no new Mac result yet. Merge
the matching card background from 9e8e742 without duplicating it. The [Mac
layout job](https://github.com/airanluo-dot/Axiom/actions/runs/52928668157)
uses an earlier source. Next run the native preference tests on the combined PR.

## Offline proof controls passed on the recorded source

[Run 52931019167](https://github.com/airanluo-dot/Axiom/actions/runs/52931019167)
executed all seven portable controls, including a real ephemeral local TCP
exchange, on `3e9d3fa4b1d1d4956c9ef4dda7f7dae1a04b63cd`. Source syntax and
358-row metadata checks passed. [Receipt and original log](Evidence/NativeOfflineControls-3e9d3fa.json)
are saved. No Mac isolation or packaged product ran in this job; NATIVE-003
remains not_run and pending acceptance. Next execute both original packaged
suites under the calibrated policy in the next combined native run.

## Calibrated network-denied native verification

Branch `codex/native-offline-20261231`, parent `8f1bf0e810a7b8a49cba20dcc3123cb4a40ad3c5`, Build 65.
The existing packaged relocation and formula suites will run under a calibrated
network-denial policy. An actual loopback exchange must work without the policy
and fail with a permission error under it; unrelated failures never count.
Original math, image, handwriting, and document checks remain unchanged.
See [offline verification](NativeOfflineValidation.md).

This commit has no native execution result. The focused Linux workflow checks
only the proof controls and source metadata. Next merge with the other verified
module changes and execute the original two native suites once in the combined
Mac job. Full physical and all 358 final acceptances remain pending.

## WorkspaceAngleReopen65 on `codex/cloud-computation-20261231`, build 65

Parent `6f6a31a1719c6cb660a28870eb1d8eae6258982f`. The source fingerprint is
`d7ab312a74a63aedac7d3662ece7f04cf2c1465774aaeab134eaecf3b765cdde`. [Results and commands](Evidence/Cloud-WorkspaceAngleReopen65.json)
and [raw outputs](Evidence/Cloud-WorkspaceAngleReopen65.zip) are from Linux before the push.

The combined workspace verifier checked both executable hashes, adjacent resources, fixed read count and source fingerprint before and after the run. All 14 reads passed per direction, including action rejection and file-byte preservation. The original d53ae33 CI log preserves the 27 earlier assertion failures.

See [the source and persistence checks](WorkspaceRadianSources.md). Next integrate
the system Reduce Motion changes and test the combined Apple build. This readback
does not establish native input or physical acceptance.

## VersionHistory65 on `codex/cloud-computation-20261231`, build 65

Parent `cc0ff3d9bea66551ced6d7538384d0a7cb4b48f2`. The source fingerprint is
`c7eccd542f4398ea3c52faf5bf44565f504f0cd8270c00d25076f5e894936752`. [Results and commands](Evidence/Cloud-VersionHistory65.json)
and [raw outputs](Evidence/Cloud-VersionHistory65.zip) are from Linux before the push.

Rechecked the real release and tag lists. Neither contains entries, so the first Beta comparison is initial. Linux passed 16 history methods, 11 targeted XCTest cases, interface checks and all 16 coverage controls. The older GitHub CLI rejected --slurp. The revised reader handles consecutive pages, rejects malformed inputs and requires a successful API process. Python -O previously accepted all five invalid version controls. It now rejects all five. The updater no longer offers arbitrary prereleases on the Beta channel.

[Version policy and exact commands](ReleaseValidation.md) distinguish read-only
history checks from publication. [Earlier history CI](https://github.com/airanluo-dot/Axiom/actions/runs/52928309897)
was for 0548082. Next remove reliance on assertions in the final artifact checks,
verify both delivered archives and their checksums, and continue the native UI.
No release objects were created.

## Respect system motion and transparency preferences

Branch `codex/native-motion-20261231`, parent `cc0ff3d9bea66551ced6d7538384d0a7cb4b48f2`, Build 65.
The only explicit notebook scroll animation now follows the system Reduce Motion
preference. Notebook cards use an opaque native text background when Reduce
Transparency is enabled, without changing mathematical style opacity. Source inspection covered all 63 AxiomApp Swift files; it is not a
native test result. See [native motion verification](NativeMotion.md).
The equivalent card changes are integrated in e7c24b8 with higher-contrast
borders. Native tests remain part of the next combined Mac run. Physical
preference switching remains to be verified. All 358 final acceptances remain
pending; no tag or release was created.

## StudentLayout65 on `codex/cloud-computation-20261231`, build 65

Parent `7ebbfcc0ada3ba1ebec6e3c4a7c5e1e834284644`. The source fingerprint is
`fda4923e2881b36453d23435d95eb25552e6c9d3e5df3ec4dbfaf938f3e20c96`. [Results and commands](Evidence/Cloud-StudentLayout65.json)
and [raw outputs](Evidence/Cloud-StudentLayout65.zip) are from Linux before the push.

Integrated cea46e9 without replacing the source-bound attachment checks. The narrower layout retains the strict pre/post canvas size comparison and checks for overlap with diagnostics. Linux passed the ARM64 syntax parse, project controls, 88 XCTest, 21 Swift Testing cases, both student file exchange directions and a separate read of the original Mac document. Layout execution still requires macOS.

The [failed original Mac evidence](Evidence/Cloud-Student-5cc1db4.zip)
preserves the 490 and 487 pixel widths. The [focused layout job](https://github.com/airanluo-dot/Axiom/actions/runs/52928668157)
uses cea46e9. Next integrate 8eecb43 and test release validation with no publication.
No native claim is made for this combined tree.

## StudentTransport65 on `codex/cloud-computation-20261231`, build 65

Parent `dda195efc438647d2e3d05ab2b5119ccffdd7281`. The source fingerprint is
`b356659928261fa519fb9a5ad0809d0eaaa2d7acba3ae648eec3d7d6cd17aebd`. [Results and commands](Evidence/Cloud-StudentTransport65.json)
and [raw outputs](Evidence/Cloud-StudentTransport65.zip) are from Linux before the push.

Merged 459f31d including Build 65 metadata and retained the failed historical Mac run. The current XCUITest keeps diagnostics in memory and still requires NSSavePanel to create the actual file. Current and historical parsers share strict identity checks. Linux passed 16 current controls, 12 historical methods, the unchanged seven-file failed archive replay, 116 XCTest and 22 Swift Testing cases. Both Build 65 helpers also read the actual UI-saved file with unchanged bytes and passed the two cross-protocol student workflows.

[Native student run details](NativeStudentUI.md) distinguish the exact
sources. The [separate focused layout check](https://github.com/airanluo-dot/Axiom/actions/runs/52928668157)
uses cea46e9. Next integrate that work and the release-history checks before a
fresh PR build. The version remains Beta 1. No final acceptance or publication.

## StudentPanel on `codex/cloud-computation-20261231`, build 64

Parent `a54d38fc02998907726be07201b61141913302d4`. The source fingerprint is
`38bf08fa2b6a6c6da034115f1b56eda03d1610c483cd7e98461a280af4b08c3f`. [Results and commands](Evidence/Cloud-StudentPanel.json)
and [raw outputs](Evidence/Cloud-StudentPanel.zip) are from Linux before the push.

Combined the real Save and Open panel selectors with the shared computation changes. The earlier Mac 5cc1db4 UI saved and reopened an actual file. Its two canvas widths differed, so that UI test failed despite successful read-only packaged CLI and MCP checks. Linux independently read the same file with both current helpers, preserved its exact SHA256 and passed both new-document cross-reads, 92 XCTest and 21 Swift Testing cases.

[Mac 5cc1db4 original artifact](https://github.com/airanluo-dot/Axiom/actions/runs/52925381794/artifacts/18315130861)
contains both screenshots and the actual document. Next incorporate the
[display fix on cea46e9](https://github.com/airanluo-dot/Axiom/actions/runs/52928668157)
and the other Build 65 attachment controls. No physical Mac or release acceptance.

## FileRoundtrips on `codex/cloud-computation-20261231`, build 64

Parent `e53f40a42eebb4645a1a18911da0af4018b7fa2b`. The source fingerprint is
`b54d2658ab6994dd2ca59b0fb0d9b2cb6de7faf4e1c6ae75345157e35a338bcc`. [Results and commands](Evidence/Cloud-FileRoundtrips.json)
and [raw outputs](Evidence/Cloud-FileRoundtrips.zip) are from Linux before the push.

Corrected delimited text roundtrips at Unicode scalar boundaries, quoted content and single empty cells. The original 60 cases now all pass, up from 38. Twelve additional CSV/TSV exchanges compared 15,400 cells including both directions and repeated records. Linux passed 82 focused XCTest and 1 Swift Testing case, both interface checks and 10 independent formula-context cases.

See [file interchange](FormatRoundtripValidation.md), the incoming
[Linux baseline](https://github.com/airanluo-dot/Axiom/actions/runs/52925129824)
and `python3 script/test_format_roundtrip_reference.py` for reproduction.
Next combine the actual student editor, attachment and system file-panel checks.
Native rendering and physical acceptance remain open.

## WorkspaceAngles on `codex/cloud-computation-20261231`, build 64

Parent `f49593a6f4a2c9f8cbcf74b17d94b10d074f08bc`. The source fingerprint is
`a65a262208fb1662c2b425dc081b7859610acf84ea1b71e72171b768e45800c6`. [Results and commands](Evidence/Cloud-WorkspaceAngles.json)
and [raw outputs](Evidence/Cloud-WorkspaceAngles.zip) are from Linux before the push.

Integrated d53ae33 and reproduced 27 assertion failures in 6 of its 8 workspace tests. Ordinary and component evaluation, document definitions, ans, scoped arguments and partial list writes now retain the executed angle source. A saved action preserves both the binary64 projection and its exact affine form, including the case whose projection is 4 but whose sine is zero. Linux passed all 1204 XCTest and 70 Swift Testing tests. The two cross-protocol document directions improved from 6/14 to 14/14 mathematical reads each, with unchanged bytes after a rejected action.

[Binding and edit semantics](WorkspaceRadianSources.md) describe the replay
limits and explicit raw bindings. Reproduce both file directions with
`python3 script/test_workspace_radians.py` after building both products.
Next integrate a81101d, reproduce the independent file exchange failures and
check original bytes in both directions. Native source testing, actual human
acceptance and release remain separate.

## 发布历史核对的实际 CI 已通过

`0548082297f5d431a37cab2ce987130e7121727b` 的 [实际 job](https://github.com/airanluo-dot/Axiom/actions/runs/52928309897/job/163864684716)
通过 14 项发布规则/Git 控制、16 项既有覆盖门禁及 358 项原始需求一致性检查。
只读获取的真实 GitHub 历史仍为零个 Release，目标为 `v0.1.0-beta.1`，说明比较基线为 initial。
[原始结果汇总](Evidence/ReleaseHistory-0548082.json) 与完整 job 日志已保存。检查输出明确 `fullReleaseGatePassed: false`；
没有发布或创建标签，也没有修改唯一版本源。三个相关要求仅更新为部分自动验证，全部最终验收仍 pending。
下一步与最新数学、文档及原生 UI 源码合并后执行完整验证；本次历史规则通过不能代替那次运行。

## 发布前版本历史核对已实现，待实际规则验证

分支 `codex/release-history-20261231` 从 `f49593a6f4a2c9f8cbcf74b17d94b10d074f08bc` 接续。
原发布工作流只检查目标标签/Release 冲突；本次增加对完整已发布历史、标签内唯一版本源、构建号递增、Beta 连号及说明比较对象的核验。
[规则和命令](ReleaseValidation.md) 区分只读历史检查与完整发布门禁。Beta 仍为 1，Version.json 没有修改。

新的独立 Python 控制使用合成历史和临时 Git 标签，不构建或发布应用；现尚未执行。
完整 portable 验证也登记这些控制，原 16 项覆盖门禁继续保留。发布工作流只读获取历史后，将其交给原完整 release_gate；358 项最终验收、源指纹、实机、资产和草稿检查不变。
下一步读取该分支实际 CI、记录规则控制和当前空 Release 历史的结果，再与最新数学/UI修复整合。
没有创建发布标签、Release 或新 Beta 序号。

## GeometryDisplay on `codex/cloud-computation-20261231`, build 64

Parent `7d9068770951edccc84eb6cc55778f918fa1a354`. The source fingerprint is
`6a60d255c862995bbfb1f91ceb4e649c348a928b3cc7814e44380554da7e82a8`. [Results and commands](Evidence/Cloud-GeometryDisplay.json)
and [raw outputs](Evidence/Cloud-GeometryDisplay.zip) are from Linux before the push.

Merged eadc93c without reimplementing the geometry fixes. All 94 selected Linux XCTest cases passed including both display/measurement comparisons. CLI and MCP each passed all 20 range and 152 planar cases on this combined source.

See [geometry range evidence](GeometryMeasurementRange.md). These are shared
model results. Physical input and macOS rendering remain open. Next run
`swift test --filter WorkspaceRadianSourceTests` on the incoming d53ae33 tests
and retain the original failures before editing the workspace evaluator.

## GeometryMeasurements on `codex/cloud-computation-20261231`, build 64

Parent `1f31929598a095a81a9f67bbf07326430d7232d2`. The source fingerprint is
`abdebbd7f4c7f77478c0f2aa44bece963ccf487dbcb9c8c01d8a58ccbb573082`. [Results and commands](Evidence/Cloud-GeometryMeasurements.json)
and [raw outputs](Evidence/Cloud-GeometryMeasurements.zip) are from Linux before the push.

Linux passed 198 XCTest and 5 Swift Testing cases. CLI and MCP each passed 152/152 planar and 20/20 range checks. Frozen 1f31929 helpers had 120/152 and 6/20. The arc, conic, exact-geometry and spatial suites also passed. Verified the planar fixture regenerates byte for byte. Exact cross products now keep a nonzero angle of about 4.136e-25 radians on the display adapter. Unit lines, rays, transformed directions, circle and polygon measurements and extreme constraint residuals have direct regressions.

The [original CI](https://github.com/airanluo-dot/Axiom/actions/runs/52923702413)
and its corrected [angle-unit control](https://github.com/airanluo-dot/Axiom/actions/runs/52925154653)
belong to separate sources. Next merge eadc93c and run its display controls,
then integrate the workspace radian and interchange cases. The independent
[Mac save panel check](https://github.com/airanluo-dot/Axiom/actions/runs/52925381794)
is a separate source. Physical use, general constraints and release remain pending.

## IntegratedStudentEditor on `codex/cloud-computation-20261231`, build 64

Parent `d6e21d44090d10983ccc90792bac2a009dc67e0b`. The source fingerprint is
`208a85687e923710c5a2f6b90c6ac8ea57663c9ede77d2b6dfc1de5457f409d0`. [Results and commands](Evidence/Cloud-IntegratedStudentEditor.json)
and [raw outputs](Evidence/Cloud-IntegratedStudentEditor.zip) are from Linux before the push.

Included d6e714e and the original Build 64 Mac report. On the earlier 3e569da tree all native tests and both real handwriting paths passed, with simulated review. The UI step failed before typing. The 82ec37b debug run then reached the editor and exposed reordered Unicode input. Both failures and the original screenshots are retained. On this integrated Linux tree 63 XCTest, 16 Swift Testing and both student cross-read workflows passed.

[Native evidence](Evidence/Cloud-Build64-Native.json) records the hash
of the checked PR merge and the identical head tree. Next reconcile
[the focused editor run](https://github.com/airanluo-dot/Axiom/actions/runs/52922781618)
and [the alternate transport run](https://github.com/airanluo-dot/Axiom/actions/runs/52922162200)
without overwriting either branch. Complete real UI save and reopen, plus
the original point and byte checks. INPUT-010 and NATIVE-006 remain failed
until newer evidence justifies a change.

## Discrete validation history on the cloud computation branch

Merged 59d5d95 after an independent size, SHA256, source, test and transcript
check of both [prior discrete archives](DiscreteDistributionValidation.md).
The 0c9f5cf failure and 0d4bf2f pass remain distinct. The current product
tree still includes [0b87b2b](Evidence/Cloud-ExactDiscrete.json) and the
latest [d7e7d2b angle reduction](Evidence/Cloud-AngleProducts.json).
Next integrate d6e714e and inspect both native UI runs. No application
source changed in this evidence merge.

## AngleProducts on `codex/cloud-computation-20261231`, build 64

Parent `0b87b2b4d0a22e13d533a9bcdbc35fcc1321db3e`. The source fingerprint is
`a7405697c0179355c1e8f28f9f4a11c54117836918bd4cadde639007d0783fc1`. [Results and commands](Evidence/Cloud-AngleProducts.json)
and [raw outputs](Evidence/Cloud-AngleProducts.zip) are from Linux before the push.

The merged twelve-case propagation suite exposed a missing component product path. The earlier one-term product rounded sin(pi) to a nonzero value. Product reduction now starts with one and preserves affine source information without promoting nonlinear products to exact turns. Linux passed 75 focused XCTest including all twelve methods, and the 138, 57, 32, 6 and 19 reference sets on both interfaces.

[Retained prior branch findings](RadianPropagationIntegration.md) distinguish
the earlier test runs. Workspace definitions, previous answers, actions and
saved-file provenance still need separate checks. Next join the native UI
histories and the [focused Mac run](https://github.com/airanluo-dot/Axiom/actions/runs/52922781618).
The discrete integration is 0b87b2b. Do not infer native acceptance.

## ExactDiscrete on `codex/cloud-computation-20261231`, build 64

Parent `74f65a51bf6b5b139c6eef54b017708114c7caad`. The source fingerprint is
`02b7b2db6a8007871bf9f260edd95ccea236bf36aa8441064f7b1a57e6181c91`. [Results and commands](Evidence/Cloud-ExactDiscrete.json)
and [raw outputs](Evidence/Cloud-ExactDiscrete.zip) are from Linux before the push.

Formula support values and relative weights remain rational through ordering, mass and quantile decisions, moments and sampling. Both helpers passed 158/158 exact-type checks, all 54 existing distribution checks and the protocol suite. The focused Linux run passed 78 XCTest. All 32768 binary64 samples agreed bitwise with independent original-seed enumeration.

[Conventions and limitations](DiscreteDistributionValidation.md) distinguish
exact inputs from numerical parameters and preserve the original failing
probes. Next integrate the parallel UI histories and [the real keyboard
retest](https://github.com/airanluo-dot/Axiom/actions/runs/52922781618).
Complete the remaining planar metrics and constraints on the integrated tree.
These results are from Linux only.

## DiscreteNormalization on `codex/cloud-computation-20261231`, build 64

Parent `fc338518f926880131d7f7c99f058b691a8e70c4`. The source fingerprint is
`9fcc23416cce0d5bf2b8d0fba01682a158bc6d0d715aee8206ee49cf00675507`. [Results and commands](Evidence/Cloud-DiscreteNormalization.json)
and [raw outputs](Evidence/Cloud-DiscreteNormalization.zip) are from Linux before the push.

Integrated 0c9f5cf. The numerical discrete distribution now keeps exact binary64 weights through normalization, jump comparisons, moments and samples. The original 46 cases passed. Four later sampling requests used an invalid operations field. Preserved their failed transcripts and added rejection controls. The corrected requests retain the same sampling inputs and targets. CLI and MCP passed 54/54 each, and Linux passed 61 focused XCTest plus the distribution, inference and descriptive regressions.

[Background and numerics](DiscreteDistributionValidation.md) preserve
the 33/46 original baseline. Check the 0d4bf2f sampling envelope before
integrating full rational atoms and weights. Cross-check the UI branch
[on Mac](https://github.com/airanluo-dot/Axiom/actions/runs/52922781618).
Neither the new discrete code nor the current integrated source has full
native or physical acceptance.

## ExecutedAngles on `codex/cloud-computation-20261231`, build 64

Parent `02008d53b6c35e49a18d64df8f3e91e9c5f39e12`. The source fingerprint is
`e1db7185a383ac3cb7b5f5437e90469d48c8285fc50b65555d8d25e4712697e3`. [Results and commands](Evidence/Cloud-ExecutedAngles.json)
and [raw outputs](Evidence/Cloud-ExecutedAngles.zip) are from Linux before the push.

Merged both execution paths. The planner no longer invokes native callbacks while inferring a shape. Captured origins follow actual values through lists, reordering and shadowing. Linux passed 1137 XCTest, 70 Swift Testing and 45 executable suites, including all eight new propagation tests and the earlier 138 plus 57 radian references.

[Implementation and original failures](RadianPropagation.md) separate
the two earlier implementations from this source. Next merge the UI evidence
branch and inspect [82ec37b on Mac](https://github.com/airanluo-dot/Axiom/actions/runs/52920392637/job/163838811337).
Complete the remaining exact discrete support comparisons and rerun the full
Apple workflow for the combined tree. No tag or release.

## 附件解析修正已通过原始产物回放

`9dd848b025e423ded1b71be4bfacc33161df60ba` 的 [实际 CI](https://github.com/airanluo-dot/Axiom/actions/runs/52925749662)
通过 12 项合成控制、16 项覆盖门禁控制及原始 358 项要求检查。固定 Build 65 原始 ZIP 的 7 个文件完整读回，
原始 Unicode 输入失败与未保存文档保持不变。[记录](Evidence/NativeUI-9dd848b-AttachmentReplay.json) 明确区分回放与原生执行。

同一只读工作还独立下载并核对 `d6e714e` 的 [实际 Mac 产物](Evidence/Cloud-Student-d6e714e.zip)。
该源码的原生输入/组合文本回归执行一项并通过；实际 UI 保留了两公式、两个交点，19 项颜色/背景探针均匹配。
[原始截图](Evidence/NativeStudent-d6e714e-Curves.png) 已查看。完整 UI 仍在 NSSavePanel 文件名字段定位失败，没有保存或辅助程序读回。
`5cc1db4` 的保存面板修正正在 [独立 Mac run](https://github.com/airanluo-dot/Axiom/actions/runs/52925381794) 验证。
本分支未覆盖另一分支的编辑器实现；下一步从最新 cloud 合并已证实修复，再验证完整应用。没有发布标签或安装包。

## Build 65 原始 Mac 失败已定位，附件解析修正待验证

[实际 Mac job](https://github.com/airanluo-dot/Axiom/actions/runs/52922162200/job/163844622048) 测试 `820f5017`；
release ARM64 应用构建和移动后辅助程序检查通过。学生 XCUITest 执行一项、失败一项，
源编辑器实际 AXValue 为 `=(x²−4)/2y`，输入为 `y=(x²−4)/2`。没有保存文档，CLI/MCP 没有补建。
[汇总](Evidence/NativeUI-820f5017-Summary.json)、完整 job 日志及 [原始 ZIP](Evidence/NativeUI-820f5017-Original.zip) 均已保留。
ZIP 由只读 [回读 job](https://github.com/airanluo-dot/Axiom/actions/runs/52924794605) 独立核对字节数和发布 SHA256。

XCTest 已产生唯一证据附件，显示名为 `AxiomStudentUIEvidence_0_2DA54A41-0F16-4084-ABEE-6AF34134E465.json`。
旧导出器只接受原名称，因而漏读。本次补上实际序号/UUID 命名形式，保留测试归属、唯一性、原字节/哈希和文档绑定检查。
新增固定原始 ZIP 回放，明确保留历史失败，不制造 UI 保存文档。本次源码尚未执行；小型 Linux workflow 将执行控制和回放，不重建 Mac。
另一个 `d6e714e` Mac run 的原生编辑器回归通过，但学生 UI 仍失败；将独立读回后定位下一处阻塞。
358 项原始 ID、requirement 与最终 pending 状态全部保留；INPUT-010、NATIVE-006 记录此次实际输入失败。

## Build 65 证据传输控制已在实际 CI 通过

源码 `820f5017f4d733ffaac30b8b8242f7b7f1a4ab10` 的 [Linux job](https://github.com/airanluo-dot/Axiom/actions/runs/52922162200/job/163844622473)
实际通过 10 个合成传输控制、16 个覆盖门禁控制、358 项原始要求及版本一致性检查。
[原始记录](Evidence/NativeUI-TransportControls-820f5017.json)与完整日志已提交。
这些控制没有运行原生 UI，也不是数学或产品验收。

同一运行的 [Mac job](https://github.com/airanluo-dot/Axiom/actions/runs/52922162200/job/163844622048)
已完成真实 release ARM64 应用构建和移动后辅助程序检查，学生 XCUITest 正在执行；尚无最终 UI 结果。
并行 `cloud-student` 分支的 `d6e714e` 已针对 SwiftUI 回显导致 AppKit 光标移动增加版本标识，
[独立 Mac run](https://github.com/airanluo-dot/Axiom/actions/runs/52922781618)的原生编辑器回归通过，学生 UI 仍在执行。
下一步核对两份实际结果，并从最新 cloud 整合有效的编辑器修复与数学增量。全部 358 项最终验收仍待完成。
本次仅保存上述已执行控制的证据，不改变产品源码、不重复启动构建。后续各节保留其记录时的历史状态。

## Build 65 前置元数据失败已保存，校正后重跑

[第一次专用 Linux job](https://github.com/airanluo-dot/Axiom/actions/runs/52921765086/job/163843330866)在版本一致性门禁停止：唯一版本源已是 65，覆盖 checkpoint 顶层仍为 64。没有执行运输控制，也没有由该 job 执行产品或 UI。
[原始失败](Evidence/UITransport-2007351-MetadataFailure.json)和完整日志已保存。现同步 checkpoint 的构建号及待验证出处，保留严格门禁与全部 358 项要求。合成运输控制、覆盖门禁和工程结构检查分为独立步骤，某一步失败时仍保存其余可独立执行的诊断。没有修改任何数学/图像断言。

## 原生 UI 证据路径修复，Build 65 待验证

本分支从当前云端提交 `02008d53b6c35e49a18d64df8f3e91e9c5f39e12` 接续，保留其全部数学与图形增量，并保留原生诊断分支的已提交历史。
根执行环境仍离线；本次源码尚未执行，不将旧 CI 成绩归给新提交。

已核对 [Build 64 的最终 CI](https://github.com/airanluo-dot/Axiom/actions/runs/52914142268)：
实际测试合并提交为 `790fca7740c26a916111827048d41b98ee658b31`，源码指纹
`3c3be67526a7afe257021f790b0a1daadfc85eea998a93c502ce55f39af0476d`。
Linux 为 1,108 项 XCTest 与 70 项 Swift Testing；Mac 为 1,138 项 XCTest 与 124 项 Swift Testing；
两端各 40 个实际 helper 验证脚本通过。独立栅格化另执行一项通过。
原生打包、迁移、六个印刷图样及原始笔画的识别/纠错检查通过，通用手写识别和实机验收仍未建立。
[原始 CI 汇总](Evidence/Build64-ActualCIResults.json)区分每个执行环境与来源。

学生 XCUITest 实际执行一项、失败一项。应用已进入前台，首次写入项目目录的
`UIResults.json` 时得到 NSCocoaErrorDomain 513 / EPERM，尚未选择新建或输入公式；
这次不能验证前一次面板选择修复是否有效。
[原始 UI 结果](Evidence/Build64-StudentUIOriginal.json)、
[原始测试日志](Evidence/Build64-StudentUITestOriginal.log)和完整 native job 日志均保留。
未将此失败归因为数学错误，也未臆测具体权限机制。

本次 Swift 测试将自身数据放到 `FileManager.default.temporaryDirectory` 的独立子目录，
并在 XCTest teardown 中通过一个 keepAlways 的 JSON 附件保留原始结果、PNG、辅助功能树及
仅在真实系统保存面板生成后才存在的文档字节。其应用操作、公式、交点、颜色、像素、
保存重开和文件不变断言保持完整。Python 导出端已从 `57d8b6c6dd3114217536f9f22db40eb7165644ae` 整合：只接受该测试组的一份原始附件，核对每个文件的大小、SHA256、路径和唯一性，保留 UI receipt 原始字节。实际 CLI/MCP 读回会重新读取原始 manifest 和附件来绑定导出副本；原文件路径不会被重写。新的 Linux 合成控制和 Mac 真实执行正在提交，尚无本次通过结论。
下次使用同一已有 xcode-27 环境重建真实 ARM64 包并执行原生流程，先跑传输校验器的合成控制。

矩阵边界的 [c6f21a7 实际复测](https://github.com/airanluo-dot/Axiom/actions/runs/52918451045)
已通过六项 XCTest、CLI/MCP 各 124 项参考；[原始结果](Evidence/MatrixBoundary-c6f21a7-Results.json)
和日志已保存。它是 Linux 有界验证，不能代替 Mac 或 358 项最终验收。
版本只更新唯一 Version.json 的 build 至 65；CI 仍用 script/version.py 生成全部派生字段。
目标仍是 Axiom 0.1.0 Beta 1，没有创建发布标签或发布安装包。

## SelectedRadians on `codex/cloud-computation-20261231`, build 64

Parent `aa4305a717642c81d3d5b98f5d42832560b51459`. The source fingerprint is
`7a65f1eff1c07c8a229488d3799dbb96c4f64750f92475a017ab14266d22635e`. [Results and commands](Evidence/Cloud-SelectedRadians.json)
and [raw outputs](Evidence/Cloud-SelectedRadians.zip) are from Linux before the push.

The ordinary evaluator, delayed lists and planned components now preserve the angle returned by an actual call or selected branch. The original four 5762528 regressions first failed locally and now pass. Each helper improved from 21/57 to 57/57 on symbolic, numeric, list and large-offset probes. All 89 focused XCTest, one Swift Testing, 138 original radian and 32 plus 19 list checks passed.

[Initial failure](https://github.com/airanluo-dot/Axiom/actions/runs/52917907778/job/163830789780)
and [original CI evidence](Evidence/Cloud-Propagation-Before-5762528.zip)
identify the source independently. The first local attempt over-preserved a
tiny ordinary numeric addition. The corrected path retains ordinary rounding
for that case and replays a mixed large offset once unit resolution is lost.
Next reconcile the parallel typed result work 6f93de0 and its four additional
tests, especially raw rebinding inside delayed scopes. The [UI run](https://github.com/airanluo-dot/Axiom/actions/runs/52920392637)
checks 82ec37b separately.

## Actual Mac save, reopen and independent reads, canvas width mismatch on `codex/cloud-student-20261231`

Parent `5cc1db4687dae7cf10e1cdfbe8a7aef23f544643`. Pre-push fingerprint `016322939bc48d004efa7dda278a90a6fe9966e1603d530e77b2dbf556b2643f`.
[Mac run for 5cc1db4](https://github.com/airanluo-dot/Axiom/actions/runs/52925381794) and [original evidence](Evidence/Cloud-Student-5cc1db4.zip)
have archive SHA256 `309f64b0a72ce974b3d0ec98f8f540403f25b7a8bd3f9b43ecad199cbda19c29`.

The macOS 27.0.1 ARM64 debug app typed both formulas and saved the original document via NSSavePanel. It closed and reopened the document via NSOpenPanel, then showed both original sources, both proved intersections and all 19/19 color and background checks on each canvas. Packaged CLI and MCP read the file independently, agreed and preserved SHA256 2fb2742fa87e2af48d90af921cc5f24bb8e01e3cc773dbdc9d92b84293187e90. The UI test failed because the canvas changed from 490 × 363 to 487 × 363. Accessibility reports show window widths 1030 and 1067 and inspector widths 280 and 320 on a 1024-wide display. The later explicit save/byte comparison did not run.

Apply display-aware default placement, remove excess segmented-control padding, and use a compact initial sidebar and inspector while retaining resizable panes. Move all diagnostics into a scrollable region below the plot. Keep the strict canvas dimensions, labels and all pixel probes. In addition, reject overlap with the diagnostics and capture the window and canvas frames for comparison.

Swift ARM64 syntax parsing, the Xcode project configuration checks, twelve attachment controls and actionlint passed in Linux. The changed application still needs a new Mac run.
Run `./script/package_app.sh debug`, then
`python3 script/test_native_student_ui.py --app dist/Axiom.app --output artifacts/native-student-ui`
on an authorized Apple Silicon Mac. Full physical and release acceptance remain pending.

## System save panel and ordered native input on `codex/cloud-student-20261231`

Parent `d6e714eaa8f24fd885739676983462035d8bfae5`. Pre-push fingerprint `58344ae69e79cc9026c49b2818365635ea96c7d3dc309ebbdfc86766ca3527b6`.
[Mac run for d6e714e](https://github.com/airanluo-dot/Axiom/actions/runs/52922781618) and [original evidence](Evidence/Cloud-Student-d6e714e.zip)
have archive SHA256 `42ce880a431d986c115ab2bb0a2911dd70ee7273b6c6fff2ffccc7b744baa008`.

The identified AxiomAppTests product executed the source-field/IME test successfully on macOS 27. The UI typed both equations, preserved their order, exposed both proved intersection labels and passed 19/19 color and background probes. Save opened a real sheet, then the filename query failed before the file was written. The tree identifies save-panel, saveAsNameTextField and OKButton. A compatibility form of the Chinese title character 直 was committed by the keyboard and appeared as a missing glyph.

The test uses the observed window sheet and field identities. It retains both location dialogs, uses the system path command and verifies the selected name. Only edited titles receive NFC normalization. Formula source text and the helper byte checks remain unchanged.

Swift parsing and the four Xcode project checks passed on Linux along with twelve attachment controls. Actual Save, Close, Reopen and helper readback are pending.
Run `./script/package_app.sh debug`, then
`python3 script/test_native_student_ui.py --app dist/Axiom.app --output artifacts/native-student-ui`
on an authorized Apple Silicon Mac. Full physical and release acceptance remain pending.

## Native source editing and panel readback on `codex/cloud-student-20261231`

Parent `82ec37b2ab8b79b96a5eb77e156158d9b0a36f31`. Pre-push fingerprint `f9c73d34cc19d868c40f172ae3bc91902825373a861596c8b212823389a8d5a5`.
[Mac run for 82ec37b](https://github.com/airanluo-dot/Axiom/actions/runs/52920392637) and [original evidence](Evidence/Cloud-Student-82ec37b.zip)
have archive SHA256 `98bc78acad56498fc472d0ec812a2bd9bca89381fffc6a8b82ed1ea1b2fb42e3`.

The attachment reached the driver and passed byte verification. New Document, the first plot block and its Chinese title succeeded. The accessibility record and screenshot show `=(x²−4)/2y` after XCUITest sent `y=(x²−4)/2`. No document was saved. The event that moved the caret is not established by a final screenshot.

Only document and structural revisions can install replacement text in the source NSTextView. A local publication does not replace AppKit storage. The focused Mac workflow now checks repaint, IME and selection directly, and independently repeats the original keyboard workflow. Compact plot editing keeps more canvas height and scopes selection to the current block. The sidebar and diagnostic reader distinguish native AXValue from AXLabel. The reference equations, visible editor assertion, all 19 probes and the 350-point height requirement remain unchanged.

Linux passed the Swift frontend syntax parse for the modified macOS files, actionlint, 12 attachment controls and four UI project checks. No Mac result is attributed to this correction.
Run `./script/package_app.sh debug`, then
`python3 script/test_native_student_ui.py --app dist/Axiom.app --output artifacts/native-student-ui`
on an authorized Apple Silicon Mac. Full physical and release acceptance remain pending.

## Native student evidence transport on `codex/cloud-student-20261231`

Parent `aa4305a717642c81d3d5b98f5d42832560b51459`. The [Build 64 run](https://github.com/airanluo-dot/Axiom/actions/runs/52914142268/job/163818420291)
tested 790fca77, identical in tree to 3e569da. [Audited records](Evidence/Cloud-Build64-Native.json)
and the [original diagnostic ZIP](Evidence/Cloud-Build64-Native.zip) retain
the failure. On ARM64 macOS 27.0.1, 1138 XCTest, 124 Swift Testing, 40 CLI/MCP
suites, moved helpers, launch, six images and the one original drawing passed.
PencilKit returned no whole text. Core ML proposed the handwritten fraction,
and both helpers passed a simulated edit. INPUT-013 therefore has partial
automated evidence. Human handwriting accuracy and UI acceptance are pending.

The job failed only during the student XCUITest. After launch the test runner
received Cocoa 513 writing UIResults.json. It never reached keyboard input.
Evidence is now captured in memory and exported as a typed XCTest attachment.
The Xcode driver checks each digest and a diagnostic-only filename list.
It cannot materialize a document from the attachment. The actual document
must be saved by the app, reopened by the UI and read unchanged by both helpers.
The runner and application entitlements are unchanged.

Local Linux checks passed `python3 script/test_student_attachments.py`
(12 controls), `python3 script/test_native_student_ui.py --check-configuration`,
arm64 Swift syntax parsing, actionlint and the repository checks. Next inspect
the focused debug app run and correct any further observed UI issue. On Mac,
run `./script/package_app.sh debug` and `python3 script/test_native_student_ui.py --app dist/Axiom.app --output artifacts/native-student-ui`.
The full integrated release build must still run the workflow independently.

## ScopedVerification on `codex/cloud-computation-20261231`, build 64

Parent `638888410f9fc092b22719a55946e8e8c5cf2129`. The source fingerprint is
`2032bb599583ba9c9737e70e77345f8a343be52361778cbfa84471d9abae8124`. [Results and commands](Evidence/Cloud-ScopedVerification.json)
and [raw outputs](Evidence/Cloud-ScopedVerification.zip) are from Linux before the push.

The matrix-specific checkout failure was reproduced with foreign ownership and corrected using command-local trust for only the actual checkout. The original Mac raster ZIP is now archived and validated offline, including all four hashes, the identified host and the 27 input point IDs, indices and coordinates. No extra native execution is attributed to this replay.

The [new focused Linux job](https://github.com/airanluo-dot/Axiom/actions/runs/52918193192/job/163831710043)
passed all six matrix XCTest and 124 CLI and MCP cases each. Its source is
47d098e. The [isolated Mac run](https://github.com/airanluo-dot/Axiom/actions/runs/52917415544/job/163829189023)
used bb3dc58. [Original archive](Evidence/NativeRaster-bb3dc585.zip).
[PR 1 on 3e569da](https://github.com/airanluo-dot/Axiom/actions/runs/52914142268/job/163818420291)
passed test compilation, native math and documents, raster, real helper suites,
relocation, packaged recognition and independent handwriting diagnostics. Its
student XCUITest is running. Verify final receipts before changing native
coverage. Next retest the selected and returned radian values in 5762528
and the discrete distributions in 3749dfc.

## ElementaryGraphs on `codex/cloud-computation-20261231`, build 64

Parent `d5449b742acfb1978ccf52115c8a36a862aa8496`. The source fingerprint is
`682023ecbfd12da57df786166c72138ae36cebacb840231e159cca4070a76e5b`. [Results and commands](Evidence/Cloud-ElementaryGraphs.json)
and [raw outputs](Evidence/Cloud-ElementaryGraphs.zip) are from Linux before the push.

Affine elementary graph reports retain exact quarter-turn locations, finite endpoints and oriented limits. The real helpers passed 77/77 new cases each. Earlier helpers had no elementary report field. A separate large-shift test initially failed. Constant powers now retain the scalar range without increasing the degree limit for variable powers. All 66 focused Linux XCTest passed with the original large shifts. Domain, radian, rational graph, scope and student cross-read regressions passed.

[Method and constraints](GraphContacts.md) describe the real affine scope.
Raster accuracy at extremely large phase offsets still needs verification.
The [Mac run](https://github.com/airanluo-dot/Axiom/actions/runs/52914142268/job/163818420291)
has built its package and entered native tests on 3e569da. Next integrate the
isolated raster evidence and scoped Git comparison fix. Retain the new radian
propagation and discrete distribution cases from the parallel branches.
The SwiftUI changes have passed syntax parsing but require a real build.

## NativeRasterGate on `codex/cloud-computation-20261231`, build 64

Parent `0bcf788b2ad625e854feec8a1694d25b35445a31`. The source fingerprint is
`1bf3c1e8ceac5b0633bc83014018271c1d76e48f7b62bdedc083cc55e3f5228d`. [Results and commands](Evidence/Cloud-NativeRasterGate.json)
and [raw outputs](Evidence/Cloud-NativeRasterGate.zip) are from Linux before the push.

Merged the native isolation change from a6e9daa after confirming both of its parents were already in this branch. The Linux checks passed 25/25 gate controls, verified the one actual archived Build 58 raster case, and matched the Build 63 window hierarchy byte for byte. All six matrix replay XCTest and 124/124 cases per helper passed. Current macOS execution of the isolated test product is pending.

[Host command and execution constraints](NativeTestHost.md) describe the
independent Swift Testing product. The [Mac job](https://github.com/airanluo-dot/Axiom/actions/runs/52914142268/job/163818420291)
remains on 3e569da. Next include this gate in the following integrated Mac
run. The complete native suite is still mandatory. Continue the affine
elementary function analysis and real-axis boundary checks.

## ReciprocalDomains on `codex/cloud-computation-20261231`, build 64

Parent `80aa6074a5709193339d6898ff1d50968d40ec8e`. The source fingerprint is
`311f0b0420e0b063dd40c6169d95c09ab3e91bd28b9621eb6947fb12ff52894d`. [Results and commands](Evidence/Cloud-ReciprocalDomains.json)
and [raw outputs](Evidence/Cloud-ReciprocalDomains.zip) are from Linux before the push.

The structural real-domain inspector retains the two branches of reciprocal inverse trig functions, hyperbolic restrictions and the parity and sign of integer root indices. CLI and MCP each re-evaluated the returned predicates at 15 points for 17 sources. Results improved from 155/255 to 255/255. All 14 focused Linux XCTest, 63 graph contacts, 68 scope cases and 26 scope round trips passed.

Use the [truth-table verifier](../script/test_reciprocal_domain_reference.py)
for reproduction. Dynamic and noninteger root branches remain subject to
the actual evaluator. The full domain of an expression with complex
intermediates is not inferred from real-operation conditions. Next derive
one-sided limits and extrema for supported affine elementary arguments.
The independent [Mac run](https://github.com/airanluo-dot/Axiom/actions/runs/52914142268/job/163818420291)
still covers the earlier 3e569da tree only.

## MatrixBoundary on `codex/cloud-computation-20261231`, build 64

Parent `25c7e1941378c9cb940e695106303ca8ba433614`. The source fingerprint is
`3dc62768e545a1440c7773fb66319c77770fa137675c8cb7142df07f81003579`. [Results and commands](Evidence/Cloud-MatrixBoundary.json)
and [raw outputs](Evidence/Cloud-MatrixBoundary.zip) are from Linux before the push.

Integrated fcd7c08 from the parallel native-diagnostics branch and added reproducible generation for every new boundary. Both rebuilt helpers passed all 124 matrix range, 97 matrix operation and 16 linear algebra cases. The focused Linux XCTest run passed 27/27. The smallest subnormal solution was preserved, impossible projections returned explicit range errors and an inconsistent system was classified before projection.

[Boundary references](MatrixRangeBoundaryValidation.md) include both the
initial state and this validation. The [Mac run](https://github.com/airanluo-dot/Axiom/actions/runs/52914142268/job/163818420291)
has launched the debug build and is building its distribution from 3e569da.
The newer work is still pending Apple verification. Next address elementary
domains and asymptotes, discrete measures and the remaining geometry probes.

## GraphContacts on `codex/cloud-computation-20261231`, build 64

Parent `ceb1e0d21d454c42c8258e245cca245c59621ca6`. The source fingerprint is
`0ed29adff71333cc533fbaf85821544f31a9390f2739a1abcfb1daa059d38011`. [Results and commands](Evidence/Cloud-GraphContacts.json)
and [raw outputs](Evidence/Cloud-GraphContacts.zip) are from Linux before the push.

Removed spurious finite points at irrational poles and holes. Exact contact tests retain high orders and distinguish nearby extrema even at an identical display coordinate. CLI and MCP each passed 63/63 fixed cases, 144/144 independent SymPy comparisons and both student cross-read workflows. Earlier helpers passed 3/63 on the extended contract, partly because fields were absent. All 60 focused Linux XCTest passed.

[Methods and limits](GraphContacts.md) cover the original source, local
proofs and the distinction between global counts and projected locations.
The inspector source has passed syntax parsing only. The [running Mac job](https://github.com/airanluo-dot/Axiom/actions/runs/52914142268/job/163818420291)
uses 3e569da. Next integrate fcd7c08 with its four additional matrix
boundaries, then handle elementary domain boundaries including trigonometric
poles. No physical acceptance or release.

## Recorded native isolation result and focused setup failure

Source `bb3dc585614c22c0341169167431c915c8ed932b` passed the real ARM64/macOS 27.0.1 isolated raster job [52917415544 / 163829189023](https://github.com/airanluo-dot/Axiom/actions/runs/52917415544/job/163829189023). Exactly one completed case and all 27 original pen points were checked. The PNG hash remains `cd9fd60b087c08c0a7268d535fd992236914e668d6838d38ca3de5af634c878f`. See [results](Evidence/NativeRaster-bb3dc585-Results.json) and [original log](Evidence/NativeRaster-bb3dc585.log). This is only pen conversion/rasterization, not model inference or UI acceptance.

The matrix focus at `a6e9daae000de9909dd763c98edd435a557947da` completed dependency and metadata checks but failed at Git baseline identification with exit 129 before any Swift test or protocol request. Its [original failure record](Evidence/MatrixBoundary-FirstSetupFailure.json) and [complete log](Evidence/MatrixBoundary-FirstSetupFailure.log) are retained. The next run explicitly identifies and trusts only this authorized checkout, checks the exact GitHub SHA before building, and retains the full baseline comparison. It does not relax a mathematical check.


## Parallel native isolation at a6e9daa, prior to integration

Branch `codex/native-diagnostics-20261231` merges the current cloud radian work
`ceb1e0d21d454c42c8258e245cca245c59621ca6` with boundary-check commit
`fcd7c0898d46b99d2286c3922c1d7644c1a03c62`. No product source is replaced.

A dedicated native focus workflow runs the changed command on the existing
`xcode-27` runner, copies the byte-verified original pen samples, and retains
PNG, native drawing, pixel registration, xUnit and host receipts. It does not
prepare or run a formula model. Its result is pending at this commit.

The independent native raster command now selects and builds only
`AxiomRecognitionTests`. Its new XML gate requires the one actual completed
case, not merely a host launch. The full native Swift test step remains in place.
See [native host and observed XML evidence](NativeTestHost.md).

Two matrix XCTest methods and four actual-helper references extend the existing
120 cases. They verify the smallest nonzero coordinate, explicit errors for
unrepresentable coordinates, and inconsistency before projection. The checker
also preserves a structured failure receipt for a malformed solve envelope.
See [references and commands](MatrixRangeBoundaryValidation.md).

At commit time, root's execution environment remains offline. The new focused
Linux workflow will execute these checks and preserve source-specific logs.
It cannot validate the new Darwin test-product invocation. Build 64's separate
Mac run does not include this workflow change. All 358 original requirements
remain pending final acceptance; no release or tag is authorized by these checks.


## RadianArithmetic on `codex/cloud-computation-20261231`, build 64

Parent `3e569da64e28916365fac703b844c4c2f2bc3aef`. The source fingerprint is
`07c25d98dbc6acf29cd6e527c63ba86ff738492c14d953290cfff55d99bc9d2b`. [Results and commands](Evidence/Cloud-RadianArithmetic.json)
and [raw outputs](Evidence/Cloud-RadianArithmetic.zip) are from Linux before the push.

Removed the rounded-π remainder test that turned numeric inputs into false zeros and poles. Direct symbolic turns retain their rational offsets through the native Arb calculation. The CLI and MCP improved from 67/138 each to 138/138. The ABI passed all 138 radian, 94 existing scientific, 18 boundary and 94 concurrent checks. Linux passed 1113 XCTest, 70 Swift Testing and 41 executable suites.

[Radian rules and limits](RadianArithmetic.md) explain when a source
constant survives evaluation. [Build 64 before this change](Evidence/Cloud-build64-Results.json)
matched the [PR 1 portable job](https://github.com/airanluo-dot/Axiom/actions/runs/52914142268/job/163818420685)
with an identical tree, 1108 XCTest, 70 Swift Testing and 40 suites. The
[Mac job](https://github.com/airanluo-dot/Axiom/actions/runs/52914142268/job/163818420291)
is now running that earlier tree. These radian changes need separate Darwin
verification. Next audit rational graph contacts and asymptotes using
FunctionFeatureAnalysis.swift and the original denominator exclusions.

## Initial boundary and native diagnostics on the parallel branch

Branch `codex/native-diagnostics-20261231`, parent `3e569da64e28916365fac703b844c4c2f2bc3aef` (Build 64). Added two matrix projection-boundary XCTest methods and four CLI/MCP references while preserving the existing 120 cases and the proven replay implementation. These changes are saved before execution because the root execution environment is offline; no test pass is claimed. See [exact references and commands](MatrixRangeBoundaryValidation.md). The independent Build 64 CI does not include these additions. All original 358 requirements remain pending.


## Native64 on `codex/cloud-computation-20261231`, build 64

Parent `cd9e00a8bcbfb90c0081e6a713f5e81defefe560`. The source fingerprint is
`3c3be67526a7afe257021f790b0a1daadfc85eea998a93c502ce55f39af0476d`. [Results and commands](Evidence/Cloud-Native64.json)
and [raw outputs](Evidence/Cloud-Native64.zip) are from Linux before the push.

Moved the proof predicate outside the failing Swift Testing macro. The UI test uses the window-scoped New Document control found in the real macOS hierarchy and window-scoped Save, Open and Go buttons. Separate Xcode result archives preserve the full diagnostics. Linux passed 34 focused XCTest, 20 Swift Testing, two student cross-read workflows, archived-stroke compute replay, Swift parsing and configuration checks. No macOS compilation is claimed for this revision.

[Build 63 receipts](Evidence/Cloud-PR2-bb99ec8.json) tie head 96335ec to
its identical checked tree bb99ec8. [PR 2](https://github.com/airanluo-dot/Axiom/actions/runs/52910621638)
passed 1,042 XCTest and 69 Swift Testing on Linux, and 32 executable suites on
each OS. Both packaged helpers returned the original handwritten fraction from
one drawing via the real model and accepted a simulated edit. Native Swift
tests never ran. Compilation failed, then the isolated raster test could not
load its bundle and the PNG check failed. The separate UI run hit a Touch Bar
Cancel button before input. It produced no student document.
Next verify the new PR 1 run against its actual merge tree and correct any
remaining UI failure. The parallel numeric diagnostic reproduced three wrong
results per protocol. cd9e00a fixes both matrix probes. The radian fix remains
open. All 358 still require full acceptance. Do not publish.

## MatrixRange on `codex/cloud-computation-20261231`, build 63

Parent `4f210db926355328d63b01fe747af00dd3ef4a72`. The source fingerprint is
`ea0cb7eea5d3e5960374ba2ea11cf809f24dd23d6eb625b50e0e136ae8abe800`. [Results and commands](Evidence/Cloud-MatrixRange.json)
and [raw outputs](Evidence/Cloud-MatrixRange.zip) are from Linux before the push.

Recover underflowed row multipliers using the exact input bits, while keeping the requested numerical rank tolerance. CLI and MCP each improved from 88/120 to 120/120. Both ordered inverse products and all solution residuals agree exactly. The focused Linux run passed 47 XCTest and all earlier matrix, linear algebra, polynomial and geometry checks.

[Range replay](MatrixDynamicRange.md) describes the denominator and
scaled-pivot policy. [Build 63 native logs](https://github.com/airanluo-dot/Axiom/actions/runs/52910621638/job/163806929825)
show a Swift Testing macro compilation failure in NativeGraphAnalysisIntentTests,
which prevented test-bundle loading and the raster PNG. The independent
XCUITest also failed. Next fix the compile error, read the UI test result
and verify the scalar large-radian probe. Native and physical acceptance
remain pending.

## InferenceQuantiles on `codex/cloud-computation-20261231`, build 63

Parent `280312120778bf8faffed1f6fb0e36e71fdd11a5`. The source fingerprint is
`8c9c04f3ee8917ccde3917e04f5b150d75f88477c15c5c28ead7504a720973e7`. [Results and commands](Evidence/Cloud-InferenceQuantiles.json)
and [raw outputs](Evidence/Cloud-InferenceQuantiles.zip) are from Linux before the push.

The t and chi-squared quantiles compare enclosures before rounding, including at adjacent tail probabilities. Each helper passed 82/82 strict checks, up from 9/82 on 7e947ee. Some original misses were one rounding step. Direct ABI checks passed 67 references, 15 boundaries and 67 concurrent calls. Linux also passed 48 focused XCTest plus all earlier inference, moments, density and normal probability regressions.

[Quantile methods, precision limits and original failures](InferenceQuantiles.md)
cover the bounded native comparisons and the separate fallback. Large repeated
samples still need profiling. On [the earlier native job](https://github.com/airanluo-dot/Axiom/actions/runs/52910621638/job/163806929825)
the math test step and isolated pen step have both failed. Read the complete
log and archive before attributing either failure to the recognizer. The
separate Linux numerical probes found incorrect scalar and matrix values
on 2803121. Reproduce with both helpers before the next native submission.

## MatrixQuadrature on `codex/cloud-computation-20261231`, build 63

Parent `8709a6ce991d2e4276b2945f5df0bdbbdc96ed00`. The source fingerprint is
`bec5509ee6ea3957d52ac58fda00dc6c53879220e78bde7cc787f536bf19f4b8`. [Results and commands](Evidence/Cloud-MatrixQuadrature.json)
and [raw outputs](Evidence/Cloud-MatrixQuadrature.zip) are from Linux before the push.

Finite real matrix integrals share adaptive panels, preserve shape at equal bounds when known, retain the global scope of user functions and report per-entry estimates. The CLI and MCP each passed 67/67 cases, up from 16/67 on f126449. Linux passed 87 focused XCTest, 45 matrix input, 97 matrix operation and 19 lazy component cases. Scope checks also passed 68 references, 12 persisted guards and 14 imported evaluations.

[Implementation, limits and preserved failures](MatrixQuadrature.md)
distinguish estimated error from proof. Complex and improper matrix integrals
remain open. The separate [Build 63 job](https://github.com/airanluo-dot/Axiom/actions/runs/52910621638/job/163806929825)
has built a distribution from its own earlier source. It is running native
tests. This integration next needs the t and chi-squared quantile checks
and a clean shared build.

## PlanarConstructions on `codex/cloud-computation-20261231`, build 63

Parent `33f8ed1320395dbd1350044f566d51b507a8650c`. The source fingerprint is
`396035ada7e456edb1b82ddf40695f2822fbc004e1717d39c76680d86f752892`. [Results and commands](Evidence/Cloud-PlanarConstructions.json)
and [raw outputs](Evidence/Cloud-PlanarConstructions.zip) are from Linux before the push.

Fixed right-angle bisector incidence, supplement orientation and straight-angle reflections. Matrix images preserve each source direction, and collapse to a point only when the image direction is zero. The two helpers improved from 28/68 to 68/68 on the fixed construction cases. Linux passed 62 focused XCTest, 24 arc cases plus 14 document checks, 21 geometry, 45 centered conic and 99 spatial cases.

[Construction details and previous failures](PlanarGeometry.md) give the
independent geometric tests. Polygon metrics and constraints need further
work. Next run the matrix quadrature regression and then combine both changes
for a clean shared build. No native session has run this revision.

## Descriptive on `codex/cloud-computation-20261231`, build 63

Parent `bc229ea4a09d011e1a506d56675ac003c3b09d99`. The source fingerprint is
`2d30b38078e3d94dc79d72f94ebd12cd8d9b10276548d45521cfc3517e6d97e6`. [Results and commands](Evidence/Cloud-Descriptive.json)
and [raw outputs](Evidence/Cloud-Descriptive.zip) are from Linux before the push.

Paired covariance and correlations preserve exact offsets, midranks and representable tiny results. Mixed sums retain small terms. A five-number summary no longer evaluates unrelated moments. Both helpers passed 110/110 checks, up from 71/110 on a9f455e. The focused Linux run passed 156 XCTest and seven Swift Testing cases. Inference and lazy list control regressions passed.

[Statistical conventions](DescriptiveStatistics.md) explain input types and
limits. The earlier [Build 63 native job](https://github.com/airanluo-dot/Axiom/actions/runs/52910621638/job/163806929825)
has passed debug launch and is packaging. The later integrated source still
needs Mac and physical verification. Next run the planar geometry and matrix
quadrature reference scripts with both rebuilt helpers.

## Inference on `codex/cloud-computation-20261231`, build 63

Parent `74b30be44f80ebaf56abe1bee5eb233680245427`. The source fingerprint is
`c1b58fb2db233231049ec13496b20889d42abd0bd32d6f2a1c7d0383392520e6`. [Results and commands](Evidence/Cloud-Inference.json)
and [raw outputs](Evidence/Cloud-Inference.zip) are from Linux before the push.

Repaired precision loss in raw and summarized mean tests, Wilson endpoints, constrained proportion tests and Pearson statistics. Inference and diagrams retain the actual tails. Both interfaces passed 104/104 selected cases across all 19 inference requirements, up from 28/104 on earlier helpers. The Linux suite passed 1075 XCTest, 70 Swift Testing and 35 executable suites. Direct ABI checks passed 59 references, 11 boundaries and 59 concurrent calls.

[Inference details](Inference.md) document the model assumptions, domain
limits and tail methods. Work continues on distribution quantiles and long
lower-tail evaluations around 1024 degrees of freedom. PR 2's running native
job covers the earlier Build 63 candidate only. Full native and physical
acceptance of this later integration remains open.

## Parallel63 on `codex/cloud-computation-20261231`, build 63

Parent `a9f455ea7458ba9b36ae9195deb11126240af932`. The source fingerprint is
`5178caa81acdbe048f18f6b413f5d66d230c90b0ffba4545cd308b3e07ace722`. [Results and commands](Evidence/Cloud-Parallel63.json)
and [raw outputs](Evidence/Cloud-Parallel63.zip) are from Linux before the push.

Merged the 96335ec candidate with the matrix entry and spatial changes. Selection now rejects missing or inconsistent model provenance and mismatched pen IDs, while manual corrections retain the original observation. Verified long exact normal bounds, archived recognition, matrix input and spatial results. 49 XCTest and 14 Swift Testing passed. Both helpers passed 35 interval, 50 normal tail, 45 matrix input and 99 spatial cases.

[PR 1 run 52908944907](https://github.com/airanluo-dot/Axiom/actions/runs/52908944907)
verified the earlier head `f126449` in the portable job. Its native job was
cancelled with no steps. [PR 2 run 52910621638](https://github.com/airanluo-dot/Axiom/actions/runs/52910621638)
tests `96335ec` via `bb99ec8`, which has the same tree. It has passed FLINT
verification and independent pen and model preparation on an actual Mac.
Packaging, native tests, UI and full job conclusions await final receipts.
These PR runs do not include the later cloud merge.

[Independent grid](Evidence/Cloud-SpatialGrid.zip) records 1022 checks per
protocol on the earlier `a9f455e` helper bytes. The first run misclassified
one real zero as an exact zero in its verifier. Both runs are retained.
Next run inference references and recheck PR outcomes before advancing main.
All original acceptance states remain pending.

## SpatialEntities on `codex/cloud-computation-20261231`, build 62

Parent `690f17048f46ab03e5709bca1a78111aa12d84e8`. The source fingerprint is
`38a65fed4ed851a54a39ebb3f96c206cda4547510500fe52d2e88e1ad590ce6d`. [Results and commands](Evidence/Cloud-SpatialEntities.json)
and [raw outputs](Evidence/Cloud-SpatialEntities.zip) are from Linux before the push.

The two helper protocols each passed 99/99 spatial entity checks, up from 45/99 on earlier Build 62 helpers. Tests covered strict cell inclusion, real spherical and cylindrical coordinates in sections, unselected polar angles, anchored vector dot products and rotation under extreme units. Passed 82 targeted XCTest and 4 Swift Testing cases, plus 21 exact geometry cases, 45 conic cases and all original 24 arc and 14 document checks.

[Spatial entities](SpatialEntities.md) lists the tested coordinates,
transformations and remaining scope. Linux tests check actual mesh and section
data. SceneKit and physical viewing need independent Mac checks. Continue with
inference and the remaining control and document gaps. PR 1 tests earlier
source and cannot validate this later change.

## MatrixInput on `codex/cloud-computation-20261231`, build 62

Parent `5a6cfb4bdbc826f8834a3a02da75b820722fb3dd`. The source fingerprint is
`86f458fadb8ffa7024d8aa69830c08e543234113cbbbf0cb5d6d459b69c55ee5`. [Results and commands](Evidence/Cloud-MatrixInput.json)
and [raw outputs](Evidence/Cloud-MatrixInput.zip) are from Linux before the push.

Implemented editable dimension shortcuts, matrix comprehensions with separate row and column bindings, and unambiguous bracket operations. Both helpers passed 45/45 input cases, previously 10/45, and 97/97 matrix operations. 72 targeted XCTest methods passed along with 19 collection shape, 10 formula context and 32 lazy control cases per interface.

See [matrix entry and round trips](MatrixInput.md). Command–Option–M,
Tab navigation, selection, marked text and VoiceOver still need real native
testing. The original fraction evidence and other Mac results remain tied
to their specific commits. Continue with the pending inference, 3D and
matrix quadrature changes before fresh full validation.

## Parallel Build 63 candidate on `codex/build63-20261231` — verification pending

This checkpoint preserves the current parallel history through
`5a6cfb4bdbc826f8834a3a02da75b820722fb3dd`, including the complete root
Build 61 at `521791a`. Main was last read at Build 58 `1d0745a`.
Only the independent candidate branch is being updated. No release is published.

The two normal-distribution exact inputs now use the general rational projection
budget, with 5000-digit valid-ratio and original-domain controls. Native adoption
of a Core ML handwriting candidate checks its source observation and raster.
Three synthetic incomplete-execution controls supplement the preserved real
Build 58 outputs. The portable job runs the canonical version generator and
FLINT's installation identity result is printed in the job log.

The latest parallel FLINT install-copy verifier, independent pen/model setup,
scientific and matrix operations, collection shapes and centered-conic changes
are retained. No older file replaces those commits. This integrated source has
**not** been locally compiled or run: the executor disconnected during the
local merge. New portable/native CI results remain pending and must be tied to
their own checkout and source fingerprint. All 358 original requirements retain
pending final acceptance.

See [the recoverable state and exact next steps](OfflineContinuation-2026-12-31.md).
The preceding root Linux results remain [Build 61 evidence](Evidence/Build61-ReferenceResults.json);
they do not certify this source. The old PR native job has completed with failure,
as recorded in [its readback](Evidence/CloudPR52904469752-NativeReadback.json).
The sections below are historical source-specific records.

## CenteredConics on `codex/cloud-computation-20261231`, build 62

Parent `a6eed3b0f3b213d7a24287922f6ca9f2cc2ca578`. The source fingerprint is
`3e09c2d85e69d4a36fc15ea0ebc4d5c8f278d3c78b1197a380520e2bdabf3e24`. [Results and commands](Evidence/Cloud-CenteredConics.json)
and [raw outputs](Evidence/Cloud-CenteredConics.zip) are from Linux before the push.

A centered rank-one conic intersecting a circle or arc retains both independent radicals until ordering and arc membership are known. Both real helpers passed 45/45 fixed cases, up from 15/45. Both passed a separate 600-request grid including 53 required collision diagnostics. All 76 targeted XCTest methods, 25 factored and 29 earlier conic references, 24 arc cases, 14 document checks and 21 exact-geometry checks passed.

[Derivation and bounds](CenteredRankOneIntersections.md) distinguish
the centered parallel lines from general unresolved conics. Existing exact
incidence and failure cases are retained. Mac validation of this tree and
the native UI remains pending. Next integrate the row and column comprehension
input path and rerun both helper suites before updating the PR.

## CollectionShapes on `codex/cloud-computation-20261231`, build 62

Parent `f1264497d93a2d7c8da75d09c40c575db068a9d3`. The source fingerprint is
`4c4ce14d224076e068dfaff1c801460382b3db3cde3e185c5d1c18adb3c453dc`. [Results and commands](Evidence/Cloud-CollectionShapes.json)
and [raw outputs](Evidence/Cloud-CollectionShapes.zip) are from Linux before the push.

Fixed collection axes in list-controlled plots. Both interfaces passed 19/19 new graph checks, previously 0/19, with all original 32 lazy controls, 7 conditional shapes and 6 nested shapes unchanged. 72 targeted XCTest methods passed. Bounded unique results and literal piecewise frequencies now expose gaps where a component is absent.

[Earlier full Linux validation](Evidence/Cloud-f126-Results.json) for
`f126449` matched the tree tested in [PR 1, run 52908944907](https://github.com/airanluo-dot/Axiom/actions/runs/52908944907).
Both Linux runs passed 1028 XCTest, 69 Swift Testing and 30 executable suites.
Mac validation was queued. This list change has separate local evidence.
The [pre-change archive](Evidence/Cloud-ListShape-Before.zip) includes the
initial missing verifier description and the corrected comprehension reference.
Next run the native job on the later integrated tree and continue conic and
matrix input work. Physical and full-scope acceptance remain open.

## NativeSetup on `codex/cloud-computation-20261231`, build 62

Parent `1511432ea5e732196f4e4547ea7b60d39300dd13`. The source fingerprint is
`44e690c8e06d3845e3af6e1b5693521fd8f89d7de06fa197931f7c2572c81799`. [Results and commands](Evidence/Cloud-NativeSetup.json)
and [raw outputs](Evidence/Cloud-NativeSetup.zip) are from Linux before the push.

On the PR test merge, both relocated helpers recovered a handwritten fraction with the original PencilKit nils intact. Each parsed the observed formula, evaluated it as 2/3 and evaluated the explicit denominator edit as 1/2. The job still failed. FLINT installation changed the dylib ID, and GitHub then skipped fixture preparation. All three upstream functions and eight setup controls passed on Linux after the workflow repair.

[Original CI and artifacts](Evidence/Cloud-PR1-010c6f1.json) cover only
[the earlier run](https://github.com/airanluo-dot/Axiom/actions/runs/52904469752).
The tested GitHub merge `010c6f1` and PR head `e2b3112` have identical trees.
The portable job passed 965 XCTest, 62 Swift Testing and 24 executable suites.
On arm64 macOS 27.0.1, Xcode 27.1, 995 XCTest passed and 7 of 113 Swift Testing
cases failed. The identified host recorded missing test fixtures or model
resources. The installed app, drawing mode, relocated references and process
launch succeeded independently. The isolated PNG was absent. Packaging uses
its own installed resources. No new head inherits that result.

The verifier now checks the actual installed receipt, the locked test sources,
every named PASS, and a byte comparison after replaying FLINT's install ID
operation on a private copy. The formula pack and pen fixture each run even
after an unrelated test failure. The macOS workflow now also exercises
`./script/build_and_run.sh --verify`. See [native setup](NativeCISetup.md).
Rerun the new source on macOS and inspect every receipt before advancing
the PR. Full product and physical acceptance remain blocked.

## MatrixOperations on `codex/cloud-computation-20261231`, build 62

Parent `8b7444f7f87cbc8fb60d2d0b12d38214f6a0cd07`. The source fingerprint is
`fc24d4be3a51cec0d18b1994c2b7704a5b2e796b808b6fdb0d930907eb0e7174`. [Results and commands](Evidence/Cloud-MatrixOperations.json)
and [raw outputs](Evidence/Cloud-MatrixOperations.zip) are from Linux before the push.

Implemented row space, column space and left null space. Matrix algorithms no longer invoke similarly named user functions for structured requests. Extreme units, cancellation, pivot selection, index bounds and negative powers have dedicated checks. 82 focused XCTest methods passed. Both helpers passed 97/97 matrix, 16/16 scaling and 20/20 small eigenvalue cases.

See [matrix operations](MatrixOperations.md). The current source still
needs all remaining input and native tests. The original PR 1 Mac job has
finished with a FLINT install-identity mismatch and skipped fixture preparation.
The moved helpers each produced and evaluated a real handwritten fraction,
but the missing isolated PNG left the overall job failed. Preserve the
original evidence and rerun after correcting verification and dependencies.

## ScientificFunctions on `codex/cloud-computation-20261231`, build 62

Parent `7e947ee76a4c3438fe83a342f73c906e24399b3c`. The source fingerprint is
`ffb5e447d530b56a4af659f36c7614fb576a444b19877b652cd79ae6de7b9661`. [Results and commands](Evidence/Cloud-ScientificFunctions.json)
and [raw outputs](Evidence/Cloud-ScientificFunctions.zip) are from Linux before the push.

Both real interfaces passed 156/156 fixed scientific cases across FN-001 through FN-040, up from 113/156 on the immediately preceding helper bytes. Direct C checks passed 94 references, 14 boundaries and 94 concurrent calls. A full Linux run passed 1017 XCTest, 69 Swift Testing cases and 29 executable suites.

[Scientific functions](ScientificFunctions.md) describes the additional
GMP, MPFR and FLINT/Arb calls. Existing exact-source and complex tests remain.
These are targeted reference results, with no final acceptance granted.
The earlier PR 1 Mac job reached application packaging but its FLINT,
native tests and isolated drawing steps failed. Read the final raw artifacts
before diagnosing. Next integrate matrix and list operation fixes and rerun
the complete native workflow on the combined tree.

## StudentUIIntegration on `codex/cloud-computation-20261231`, build 62

Parent `8e197686feac64e9fc3d74523163e97cfe5902cf`. The source fingerprint is
`d0bc537c3071cc3117237b1787440c1f35fe94f82d345f6ca532368c94bb15cd`. [Results and commands](Evidence/Cloud-StudentUIIntegration.json)
and [raw outputs](Evidence/Cloud-StudentUIIntegration.zip) are from Linux before the push.

Integrated the full parallel Build 61 history through 521791a. Both typed student document flows passed. The UI readback verifier also passed using a document created by the CLI as a control. This did not run XCUITest or OCR. Targeted checks passed 51 XCTest and 23 Swift Testing cases. The exact-source ABI passed 61 cases and each helper passed 45 projection cases.

The native UI test retains the 19 original curve and background probes.
It now tests each of two distinguishable colors at each location. The file
reader checks both stored colors, selected graph identity and automatic
comparison against explicit analysis. See [native UI](NativeStudentUI.md).
PR 1 currently tests the earlier handwriting head. Preserve that job's
independent outcomes and investigate its FLINT upstream failure. The updated
Xcode target requires a new native run. The release gate remains closed.

## Combined handwriting recognition on `codex/cloud-computation-20261231`, build 62

Parent `986acd3a4b73ebabf40b55814bbf213c1c6005c0`. The source fingerprint is
`b977f6d3792ec869c392ba5f8744d49077ed633260588bef93c7ce28b3586c34`. [Results and commands](Evidence/Cloud-CombinedRecognition.json)
and [raw outputs](Evidence/Cloud-CombinedRecognition.zip) are from Linux before the push.

The parallel 3140a19 work and the cloud branch now share a single supplementary model invocation. The original nils, actual model evidence, shared parse, raw source, correction and caller context are preserved. The Linux integration run passed 1007 XCTest and 69 Swift Testing cases. The 27-suite executable run passed and the additional exact-source projection suite passed 45/45 per helper. Direct projection ABI passed 61/61.

The original focused candidate fixture and the parallel general recovery
controls are both retained. Live native recognition, the new Xcode UI target
and physical use remain pending on this combined source. An additional
[557-case grid](Evidence/Cloud-QuadraticGrid.zip) exercised the preceding
quadratic helper bytes on both protocols, separately from this run.
Next incorporate the parallel UI notices, workflow and checkpoint, reconcile
the two-curve default colors with the screen and file assertions, then run
fresh tests. The existing PR Mac job is for the earlier source.

## Quadratic projection on `codex/cloud-computation-20261231`, build 62

Parent `8b72d51a6b691cd8f1cc1c64a9916885b2baf0ca`. The source fingerprint is
`13e8ce8dc752d889cb1fbfc9a4e02649cdb6afcd01b901b4ef513f8de111b9ea`. [Results and commands](Evidence/Cloud-QuadraticProjection.json)
and [raw outputs](Evidence/Cloud-QuadraticProjection.zip) are from Linux before the push.

Reject out-of-interval algebraic conjugates before projection. Enclose the retained roots at higher precision and keep the original residual check. Graph analysis also retains different mathematical roots that round to the same coordinate. 94 targeted XCTest methods passed. Compared with 7/27 on the archived Build 61, both helpers now pass 27/27 quadratic, 39/39 exclusion and 17/17 original factored solver cases.

See [the independent radical bounds](QuadraticProjection.md). The common
display coordinate does not transfer a rational proof to its irrational
neighbors. The current Apple Silicon job tests the earlier PR head. Integrate
the new parallel UI, exact projection and handwriting commits next. Rerun all
native and shared checks on the final tree. Full acceptance remains open.

## Polynomial domain exclusions on `codex/cloud-computation-20261231`, build 62

Parent `b1c9aa6967812d84f92d0678d3546331a721a556`. The source fingerprint is
`8e262dbbf175079ae3e1b9a938c965103a139b08f75eb30879b4a0e95f6d2fb7`. [Results and commands](Evidence/Cloud-PolynomialExclusions.json)
and [raw outputs](Evidence/Cloud-PolynomialExclusions.zip) are from Linux before the push.

Close or identically displayed roots are now separated algebraically. Original rational bounds, exact quadratic exclusions, scoped variables, unselected branches and incomplete higher-degree branches have distinct checks. A clean rebuild passed all 87 focused XCTest methods and both real helpers passed 39 exclusion cases and all 17 earlier native solver cases.

[Original attempts](Evidence/Cloud-ExclusionAttempts.zip) include a test-only
numeric literal syntax error, then signals 11 and 4 and incorrect array reads
in incremental automation tests after the EquationSolution layout changed.
The affected test object files predated their rebuilt dependencies. The same
source fingerprint passed all cases from an empty Swift build directory.
Preserve this distinction if reproducing. See [domain details](PolynomialExclusions.md).
Next check projections of quadratic roots against exact interval boundaries and
preserve separate plotted points at equal machine coordinates. The PR Mac job
has started and its FLINT upstream step failed. Its native evidence is pending.
No native or physical acceptance is inferred from these shared results.

## Rational projection integration on `codex/cloud-computation-20261231`, build 62

Parent `2745e3d46725f9ff734ae7bd535517362eba8860`. The source fingerprint is
`7a34e4bfeed246dd491f73d9b762ae39e131a75010e6a2d38331ceb3c1a40d0f`. [Results and commands](Evidence/Cloud-ProjectionMerge.json)
and [raw outputs](Evidence/Cloud-ProjectionMerge.zip) are from Linux before the push.

Integrated the parallel 41c16aa rational projection bridge and retained both sets of Build 58 evidence. The direct GMP/MPFR ABI passed 61 cases, and 28 existing Swift regressions passed. This check covers the native library call on Linux. Further product call sites and Darwin behavior remain to be verified.

The [first PR portable job](https://github.com/airanluo-dot/Axiom/actions/runs/52904469752/job/163786840641)
passed on GitHub's test merge `010c6f1`. Its tree equals head `e2b3112`.
The [artifact](https://github.com/airanluo-dot/Axiom/actions/runs/52904469752/artifacts/18305980337)
contains 965 XCTest and 62 Swift Testing passes, 24 passing suites and the
installed factor receipt (18 cases, 12 boundaries and 54 concurrent calls).
The prior ownership failure is resolved on that hosted Linux container.
The native job remained queued at this check. The later normal interval,
student and rational projection work belongs to a separate source tree.
Next integrate exact exclusion checks and recheck caller projections before
the next full shared and native runs. Release and all physical checks remain pending.

## Student graph and file workflow on `codex/cloud-computation-20261231`, build 62

Parent `8fa626014814e2377b110498dddff34858020637`. The source fingerprint is
`004ab41f049dcec8bcafce764eedff295a4c89b5ec9c9011525f2ae4e0c163d2`. [Results and commands](Evidence/Cloud-StudentGraphs.json)
and [raw outputs](Evidence/Cloud-StudentGraphs.zip) are from Linux before the push.

The two Unicode functions produced the exact crossings (−2, 0) and (4, 6) using only the workspace and a selected block ID. Both CLI and MCP created a document, reopened it with fresh processes and cross-read the other file. Every 65-point curve and the individual SVG bytes survived reopening. A focused Linux run passed 21 XCTest and two Swift Testing methods. Correction provenance was tested independently of live recognition.

Use [the example](../Examples/ParabolaAndLine.axiom) and follow the
[student workflow](StudentPlotWorkflow.md). The native inspector, the dedicated
App Intent and the two machine endpoints call the same block-based analysis.
The native window, keyboard focus, undo, Finder, live OCR and Shortcuts remain
to be verified. The CLI and MCP runs are distinct from those checks.
[PR 1](https://github.com/airanluo-dot/Axiom/pull/1) currently tests the earlier
handwriting commit. Integrate the parallel Build 61 branch before the next
full run. All 358 original requirements remain pending final acceptance.

## Normal interval probabilities on `codex/cloud-computation-20261231`, build 62

Parent `e2b3112fe6181ff2296c256c200a914ddcd1ee17`. The source fingerprint is
`87e47bd896e024a70ba120e85e4486f1b71e9f6dc6c268278ddcbfcb09028226`. [Results and commands](Evidence/Cloud-NormalIntervals.json)
and [raw outputs](Evidence/Cloud-NormalIntervals.zip) are from Linux before the push.

The first receipt expected XCTest XML from a serial filtered run and left the coverage build stale. The parallel run produced XML for all 35 methods and the metadata was regenerated. The 35 fixed normal-interval cases improved from 15 to 35 passes per real CLI and MCP endpoint. All 50 existing tail and quantile cases per endpoint and 35 targeted XCTest methods passed. The direct ABI additionally passed 26 interval results, 15 boundary or environment checks and 26 concurrent calls.

[PR 1](https://github.com/airanluo-dot/Axiom/pull/1) tests the earlier
`e2b3112` handwriting change. Its [Linux recheck](Evidence/Cloud-handwriting61-Results.json)
passed 965 XCTest, 62 Swift Testing and 24 executable suites on a clean tree.
[CI 52904469752](https://github.com/airanluo-dot/Axiom/actions/runs/52904469752)
is separate and has yet to finish. New commits are isolated while that run
retains its original head. Continue with the student plot and correction
workflow, then verify `script/test_normal_interval_reference.py` on the
integrated source and both relocated Mac helpers. All 358 requirements still
need full acceptance. No tag or release has been created.

## Cloud integration on `codex/cloud-integration-20261231`

The single unreleased target remains **0.1.0 Beta 1**. All 358 original rows
await final acceptance. The cloud branch includes main `1d0745a`, Build 59,
Build 60 and the parallel Build 61 continuation through `697d1ac`. Use
`git fetch origin` and compare both main and the active continuation before
merging. No released installer or physical acceptance has been established.

- [Build 58 native job](https://github.com/airanluo-dot/Axiom/actions/runs/52898681523/job/163767874247)
  finished with one failed Swift Testing assertion. 967 XCTest methods passed
  and 108 of 109 Swift Testing cases passed. Both identified test hosts ran.
  The corrected drawing registered all 27 sampled points, and relocated
  explicit formula calls recognized the fraction. The PencilKit text path
  returned nil for all three groups and could not propose a fraction.
  The previous three near-unit complex logarithms now pass on Darwin.
  [Native cases, hashes and replay](Evidence/Cloud-StrokeRecovery.json)
  and the unchanged [native archive](Evidence/Build58-Native-CI.zip) retain
  the failure separately from the [portable Git failure](Evidence/Build58-PortableCIResults.json).
- On Linux x86_64 Swift 6.2 this checkout independently reproduced 965 XCTest,
  58 Swift Testing and 23 executable suite passes on the clean `437573a`
  baseline. Installed factor checks also passed under the simulated foreign Git
  owner. The baseline has its own [record](Evidence/Build60-ReferenceResults.json).
- The cloud change keeps the original PencilKit observations and offers a
  separate on-device whole-drawing proposal for an unresolved stacked fraction.
  The model receives only the original pen drawing. The user can inspect,
  select and edit its raw LaTeX. Updated helper diagnostics reject a missing
  candidate and independently check parsing and exact evaluation before and
  after correction. The [Linux replay](Evidence/Cloud-StrokeRecovery.zip)
  passed 20 focused Swift tests, rejected 16 negative cases, and ran 8 real
  math calls from archived output. It did not run a model or the native UI.
- Next run `swift test --parallel` and `python3 script/run_reference_checks.py`
  on the integrated tree. Run the unchanged native stroke assertions, relocated
  helpers and `script/diagnose_native_handwriting.py` via the PR's macOS 27
  workflow. Continue the verified normal interval and student workflow work,
  preserving other writers' overlapping changes. No release until full
  coverage, native tests, physical use and `script/release_gate.py` pass.

## Parallel Build 61 shared verification

- The only goal remains **Axiom 0.1.0 Beta 1**, `v0.1.0-beta.1`, unreleased. All **358** original IDs and requirements remain mandatory and pending final acceptance.
- Isolated branch `codex/build61-20261231` descends from saved Build60 `1e97c96009098713cdb685c8a74220401dfb4e3d`. Main was freshly read at Build58 `1d0745ae81c70933db1561661dfa92bdc8ed5745`; no history or dirty worktree was replaced.
- Actual clean local source **`4d43219f1fb40c28121b6be009de2cb322ba2bc9`**, identical implementation tree to remote **`c42e6c5a22e276947599c12fa30ebf33bd7a2f78`**, passed **977 XCTest**, **65 Swift Testing**, **24 independent executable reference suites** and all **12 command groups**. Source fingerprint before/after is **`8e2f602b8349658ad68cd7ed6cf3159dc4273ce1ebb1bb17dcaf2359667fabb2`**. See `Evidence/Build61-ReferenceResults.json` and its complete raw archive. These are Linux/shared results, not native/UI acceptance.
- Exact-source rational operations now use the existing GMP/MPFR over the whole rational or whole supported function before final rounding. New references pass **45/45 per actual CLI/MCP** versus old Build58 **12/45**; native C checks pass **61/61**. Original complex range/log/arithmetic, normal50, conic25, arcs24+14 document checks and all previous suites pass. Resource bounds and exact-domain rejections remain explicit.
- Shared handwriting retains the actual PencilKit text/nil groups and original strokes while adding separately sourced CoreML candidates only when needed. The model's raw LaTeX is preserved for the adopting workspace's function context. The **7 portable composition checks** use archived actual outputs and explicitly synthetic policy controls; they do not establish new model accuracy. The original Mac fraction assertion remains unchanged and pending a new run.
- Native candidate UI now shows actual per-candidate source, raw model output and diagnostics; no automatic adoption. Machine descriptions document the optional supplementary result. Independent image, drawing and default-stroke diagnostics continue after failures and still fail overall when any required check fails.
- The actual Build58 Mac evidence remains separate:967 XCTest passed;108/109 Swift Testing passed;20 machine suites passed. Original candidate absence failed, while the actual one3-stroke/27-point drawing reached CoreML and passed2/2 relocated formula checks+4/4 math checks. Original207-member native and5-member raw-log archives are retained. Earlier process traps did not recur in that identified-host run; no broader recognition acceptance is inferred.
- Added real Xcode student UI execution to the existing native job, along with independent rational C and relocated50 normal/25 conic/45 rational references. XCUITest must type formulas, inspect actual curve pixels and exact intersections, save/reopen through native panels, then have CLI/MCP read that UI-written file. Only structural configuration and synthetic verifier checks have run locally; Mac compilation and actual UI execution remain pending.

### Next concrete work and source association

1. Save this full shared evidence checkpoint to the same remote branch, verify its exact Git tree, freshly compare main and fast-forward only from the observed ancestor. Preserve any concurrent writer. The implementation is already saved at remote c42e6c5; this document's later evidence commit is not claimed saved until its returned SHA is verified.
2. Inspect the new exact main SHA's full native CI and focused handwriting run. Keep original fraction/source/correction assertions and all raw outputs. Read each independent test/ABI/reference/relocation/recognition/UI result, not just the workflow badge. Never substitute the earlier Build58 native or Build60 shared result.
3. Continue the isolated exact conic algebraic-root work and the rest of the358-requirement ledger; complete local native/physical accessibility, input, offline and performance acceptance. `script/release_gate.py` remains blocked, and no tag/Release/installer publication is permitted.
4. Reproduce shared verification with locked dependency and SwiftMath checks, `swift test --parallel`, native arithmetic/factor/Sturm/normal/rational/selected upstream references, `script/run_reference_checks.py`, repository and coverage checks. Native work adds actual packaging, identified-host Swift tests, moved helpers, formula/default-stroke diagnostics and `script/test_native_student_ui.py`.

## Archived Build60 same-source shared verification

- Target is **Axiom 0.1.0 Beta 1**, `v0.1.0-beta.1`, unreleased. All **358** original IDs and requirements remain pending final acceptance. No installer release or tag has been created.
- This isolated branch is `codex/build60-20261231`, based on remote Build59 `b4851cbed8794dd45d570b14d3a8e3b676794308`, itself descended from main Build58 `1d0745ae81c70933db1561661dfa92bdc8ed5745`. Old dirty worktrees and prior validated checkpoints are retained.
- Actual source `d82c75e45ccd6cf960161f88afd803dd7b28cc7c` passed **965 XCTest + 58 Swift Testing**, **23 independent executable reference suites**, and all **11** command groups (locked dependency integrity, SwiftMath, native arithmetic/factor/Sturm/normal ABI, selected upstream functions, repository and coverage checks). Source fingerprint before and after: `ee2411cc2437a2fbdc9421588ad637ae8e7ee1e28c79a1efed4686cbc0c61364`. See `Evidence/Build60-ReferenceResults.json` and its complete raw archive. These are Linux/shared results.
- The conic increment passed70 targeted XCTest and CLI/MCP25/25 new cases versus old Build58 5/25. Existing29 conic cases,24 arc cases+14 returned-document checks and21 exact geometry cases still pass. Its original failing responses and first XCTest helper failure are retained in `Evidence/Build60-Conic-Results.json`; the corrected helper preserves the actual required collision error.
- Normal tails and quantiles passed26 targeted XCTest and CLI/MCP50/50 versus old Build59 21/50. Native calls passed37 probabilities,23 quantiles,25 boundaries and60 concurrent calls. The new upstream verification runs only three named FLINT functions, including Arb erfcinv through its upstream erfinv test, and does not relabel this as the complete library suite. See `Evidence/Build60-Normal-Results.json` and `NormalTailAccuracy.md`.
- The CI metadata fix passes18 factor cases,12 ABI boundaries and54 concurrent calls with Git ownership rejection simulated. It uses the established per-command exact-checkout trust helper, not a global Git exception. The original failed Build58 portable log is preserved in `Evidence/Build58-PortableCIResults.json`.
- Main Build58 [full CI52898681523](https://github.com/airanluo-dot/Axiom/actions/runs/52898681523) remains a separate run. Its actual native full-test step failed at12:41:32 Beijing time; the subsequent independent raster step succeeded. Later CLI/MCP, relocation, formula and stopped-stack diagnostics are still running in this snapshot; their final receipts are not yet available. A successful step does not establish general recognition acceptance.
- The separate Build58 focused job never acquired a runner and has zero executed steps; `Evidence/Build58-FocusedQueueResults.json` preserves that outcome. It has not been retried while the complete native job runs. Build57's actual SDK-header failure and earlier real process/candidate failures are also retained.

- The completed Build60 checkpoint is saved at remote `437573a67b0f74ffc5447e9f47a624e85883eb3b`, tree `86f7fc31581312eec3b88a88ebb79851e350b846`, verified equal to the local tree after a fresh fetch. The tested implementation `d82c75e...` maps to remote `0489f74e88410fa521866412c67fd53e39fbc659` with the same file tree. `Evidence/Continuation-RemoteCommitMap.json` preserves all local/remote commit associations for this continuation.

### Next concrete work and source association

1. Save this verified checkpoint to the existing remote branch and compare its exact Git tree. Before advancing main, read its actual head and integrate any other writer without rewriting history. Keep the running Build58 native job alive.
2. Read the completed Build58 native artifacts and original logs. Identify SDK/host identity, the first failing recognition stage, empty candidate versus process trap, raw strokes, model result and relocated helpers separately. Do not insert expected answers into recognition input.
3. Integrate the isolated shared rational-projection fixes and genuine native student UI test target only after their own review and meaningful checks. Those active branches are not part of these965+58 results and are not accepted by this checkpoint.
4. Required shared commands: `python3 script/build_native_math.py --check`, `python3 script/verify_swiftmath.py`, `swift test --parallel`, `python3 script/test_native_math.py`, `python3 script/test_polynomial_factor_candidate.py --installed`, `python3 script/test_polynomial_real_root_count.py`, `python3 script/test_normal_tail_native.py`, `python3 script/test_native_flint_functions.py`, `python3 script/run_reference_checks.py`, `python3 script/check_repository.py`, and `python3 script/test_coverage_gate.py`.
5. The Mac sequence still requires the real app build/distribution, `script/native_swift_test.py`, actual relocated CLI/MCP, formula recognition, independent raster/stopped-stack diagnostics, and native UI. The current student CLI/MCP document roundtrip is not a native UI or handwriting test.
6. Complete all remaining original coverage, physical input/accessibility/offline/performance acceptance and `script/release_gate.py` before creating the first release. The gate remains blocked; no version-sequence change can bypass it.

## Previous source-specific checkpoints

The original time/source associations below are retained; they are not results for the current source.



## Archived Build59 solver verification

- Target remains **Axiom 0.1.0 Beta 1**, `v0.1.0-beta.1`, **unreleased**.
  All 358 original IDs and requirements remain pending final acceptance.
- Base main: **Build58 `1d0745ae81c70933db1561661dfa92bdc8ed5745`**, verified
  tree `dfb9f9be9336c21458f15aab69330721f541aeae`. Build59 is isolated on
  `codex/build59-20261231`; previous local history and old worktrees are retained.
- This pre-push local checkpoint passed **945 XCTest + 58 Swift Testing**,
  **21 independent executable reference suites**, and native dependency/ABI,
  SwiftMath, repository and 16 coverage-gate checks. Source fingerprint before
  and after validation: `0d602130d2553051e9965bd1de61a62c7683efa836a9271d7ed5c47a183c7d96`. See `Evidence/Build59-ReferenceResults.json`
  and its raw `Build59-Validation.zip`. No Mac result is inferred from Linux.
- `NumericalCalculus.swift` now reuses verified native rational factors after
  the existing rational-root and square-free steps. Every factor retains exact
  interval membership and the original equation/domain checks. Linear and
  quadratic factors can establish completeness; unresolved higher factors and
  failed candidate validation still block that claim.
- Original omitted root `-2/1000001` and incomplete quadratic-factor quartic
  outputs are preserved. The new actual CLI/MCP fixed suite passes **17/17 per
  protocol**, versus **1/17** on the old Build58 executables; **35 targeted
  XCTest methods** also pass. The learning trace retains sibling branches and
  states the actual verified factor identity without inventing internal steps.
- Build58 [full CI52898681523](https://github.com/airanluo-dot/Axiom/actions/runs/52898681523)
  and [focused52898681552](https://github.com/airanluo-dot/Axiom/actions/runs/52898681552)
  were launched for that exact main SHA. The captured snapshot still has the
  portable dependency build in progress and native jobs queued. Do not replace
  this with an assumed success or reuse their future results as Build59 evidence.
- Build57 native attempt 1 never acquired a hosted runner. Focused attempt 2
  did run on ARM64/macOS27.0.1/Xcode27.1 but failed test-host compilation before
  Swift/recognition execution. Build58 explicitly added the SDK sysroot; the
  new actual Mac test-host, PencilKit, raster/PNG/model and packaged helper
  results remain separate pending questions. Original failures and artifacts
  remain indexed in the archived Build58 section below.

### Next concrete work and save procedure

1. Save this independently validated solver branch with verified remote SHA/tree.
   Keep the running Build58 Mac jobs alive; do not repeatedly cancel them by
   publishing another main checkpoint just to refresh documentation.
2. Read Build58 actual native logs and receipts. Preserve each independent
   failure, SDK/host identity, test counts, original strokes, candidate sources,
   model output and moved helper result. An empty text candidate and a process
   trap are different observations; do not force the expected fraction into input.
3. After native results and any necessary source fixes are integrated, safely
   advance main only if its head is still the expected parent. Run full native
   verification of that new exact source including the new solver reference.
4. Continue actual conic intersection and normal-distribution tail/quantile gaps
   in separate worktrees; these investigations are not implemented or verified
   by this frozen solver checkpoint. Keep broader graphics, UI, documents,
   accessibility, offline/physical use and all remaining original requirements.
5. Required commands are `python3 script/build_native_math.py --check`,
   `python3 script/verify_swiftmath.py`, `swift test --parallel`,
   `python3 script/test_native_math.py`,
   `python3 script/test_polynomial_factor_candidate.py --installed`,
   `python3 script/run_reference_checks.py`, and repository/coverage checks.
   Mac runs use `script/native_swift_test.py` and the actual build/distribution,
   moved bundle and formula checks in `Docs/FormulaImageRecognition.md`.
6. `script/release_gate.py` still blocks release because original acceptance is
   incomplete. No release tag, empty release or accepted installer is produced.

## Previous source-specific checkpoints

These older pre-push statements and logs retain their original time and source.
The current checkpoint above supersedes their then-pending execution plans.


## Archived Build58 pre-push checkpoint

- Single target: **Axiom 0.1.0 Beta 1**, `v0.1.0-beta.1`; **unreleased**.
  All358 original requirements remain pending final acceptance; no scope or
  Beta-number change and no release/tag/accepted installer.
- Base main is Build57 `fd2805d2b010f13cc7d7849fccb18acd0f93b6fc`.
  New work is isolated on `codex/build58-20261231`, canonical build58. The
  previous local and remote trees were checked identical before branching.
- Source fingerprint: `9fd44a8aa7817d43f5826e749b760906cfeb98e23df8dd398f22439124452971`. Actual local Linux Swift6.2 results:
  **937 XCTest +58 Swift Testing**, zero failures/errors;
  **20 independent executable suites passed**. `Evidence/Build58-ReferenceResults.json`
  and `Build58-Validation.zip` retain raw requests/responses, XML, logs and hashes.
- The first final metadata checks caught the still-Build57 continuation row
  after canonical version58. Only the coverage checkpoint metadata was corrected;
  the two failing gates were rerun successfully, preserving both original failed
  logs/receipt. A later real Mac result exposed the SDK selection problem below;
  after that repair, this final full shared sequence ran again on the new source.
  Release gate still fails for the original unaccepted scope.

## Actual changes in Build58

- Added locked, in-process FLINT3.6.0 for ordinary rational-polynomial factoring.
  The original `x^4+4` and `x^4+5*x^2+4` omissions are preserved. Typed rational
  coefficients enter the mature library, whose content/factors/multiplicities
  are multiplied back exactly. Original domains, variable binding, constants,
  solver behavior and existing learning steps remain; missing backend teaching
  steps are explicitly described instead of fabricated.
- Unified library build and upstream checks passed. Product installed ABI:
  18/18 fixed factorizations,12/12 boundaries,54/54 actual concurrent calls.
  Actual loaded FLINT/GMP/MPFR paths and versions are recorded. Swift targeted
  factor/learning/native tests26/26 and actual CLI/MCP21/21 each passed; old
  Build55 helpers passed10/21. Existing GMP/MPFR/SymEngine references pass.
- Added the FLINT shared image, exact source archive and licenses to the
  lock-driven distribution path; the moved-bundle verifier now requires actual
  factor computation, matching runtime versions and relocated libraries. Mac
  execution of this new packaging requirement remains pending.
- Nested list-controlled if/piecewise expressions now retain syntactically
  provable stable result axes. No branch or condition is evaluated to infer
  shape.66 targeted tests and six new CLI/MCP plot references pass; original
  32 lazy controls and7 shape fixtures remain unchanged and passing. True variable
  lengths, opaque native ranks and conflicting scalar/list shapes remain open.
- The native test host now explicitly queries the selected macOS SDK path and
  version through xcrun and passes that real sysroot to Clang. This repairs the
  concrete header-search omission observed in the Build57 focused retry; its
  actual Darwin build and runtime still require the new CI.
- Independent ABI failures no longer prevent the other portable/native tests
  or native app/recognition diagnostics from collecting evidence. An actual
  failed step still fails the complete workflow; nothing is marked optional.

## Source-specific CI and next work

Build57 [full CI52895040763](https://github.com/airanluo-dot/Axiom/actions/runs/52895040763)
portable job163756055130 completed **success**,925 XCTest +58 Swift Testing and
18/18 reference suites, with the same source fingerprint as local Build57.
`Evidence/Build57-PortableCIResults.json` preserves its original artifact/logs.
The subsequent original-attempt metadata shows full native job163756054757 and
focused [recognition52895040774](https://github.com/airanluo-dot/Axiom/actions/runs/52895040774)
job163756055535 **cancelled before any runner steps**; both workflows concluded
failure. `Evidence/Build57-NativeQueueResults.json` preserves this separately
from the earlier queued snapshot. The original GitHub pages report that a
hosted runner did not acquire the jobs after multiple attempts, together with
an internal server error. These are dispatch failures before test execution.
The same-source focused retry did acquire a real ARM64/macOS27.0.1/Xcode27.1
runner: job163763021092. Its environment/dependency preparation passed, but
both host compile commands failed to find `CoreFoundation/CoreFoundation.h`
before SwiftPM or PencilKit began. `Evidence/Build57-FocusedAttempt2Results.json`
preserves the original commands, complete logs and artifact. It is a test-host
preparation failure, not a new recognition test or fixed-crash result. Build58
adds the actual SDK sysroot; that correction awaits its own Mac execution.

1. Save the Build58 branch with matching remote trees and safely advance main
   only after checking its actual head. Both original Build57 attempts have now
   ended; run new full/focused Mac verification for this exact Build58 source.
   Native host identity, source-to-PNG orientation, PencilKit fraction,
   model prediction and packaged CLI/MCP remain separate verification questions.
2. When main is advanced safely, run its source-specific full Mac suite including
   installed FLINT references and moved helper factor calls. All full358-row,
   physical, accessibility, offline and release gates remain mandatory.
3. A separate solver follow-up has actually reproduced missed/incomplete exact
   roots in `NumericalCalculus.swift`; it is not included in this frozen Build58.
   Reuse the verified native rational-polynomial factors with existing exact
   linear/quadratic interval/domain checks, retaining unresolved higher factors.
4. Continue remaining conics, graph shape limits, symbolic/numerical scope,
   native editor/rendering, documents, Shortcuts and real use. The student typed
   workflow still verifies(-2,0)/(4,6) and both saved/reopened curves through
   CLI/MCP; that is not handwriting or physical UI acceptance.
5. Required commands: `python3 script/build_native_math.py --check`,
   `python3 script/verify_swiftmath.py`, `swift test --parallel`,
   `python3 script/test_native_math.py`,
   `python3 script/test_polynomial_factor_candidate.py --installed`, and
   `python3 script/run_reference_checks.py`. On authorized Apple Silicon/macOS27/
   Xcode27 follow `Docs/FormulaImageRecognition.md`, use the identified native
   test host and actual build/distribution/relocated-bundle/formula checks.

## Previous evidence

The archived sections below retain earlier pre-push statements and command
receipts. The source-specific current checkpoint above supersedes their
then-pending plans without changing their original results.


## Archived Build57 pre-push checkpoint

- Single goal: **Axiom 0.1.0 Beta 1**, `v0.1.0-beta.1`; **unreleased**.
  All358 original requirements remain pending final acceptance. Internal build
  numbers and reference counts do not measure product completion.
- Base main is `cb6aa41dd78ba3aa6b6e76cfe67863780896952b`, Build56.
  Work is isolated on `codex/build57-20261231`, canonical build57. Original
  worktrees and earlier history are preserved; no force-push or rollback.
  The remotely saved source checkpoint `f4facfff72e84a5a05a7fbf5bd2efbb2adb4eaed`
  has the exact Git tree of local `759991eb7cc58bd0ca6d2cb9b06380c629cf6b75`.
  Final integration wiring and this evidence record still need the final push.
- Local source fingerprint: `4522173c47202e716749bf3b34f2da041854d5afcac6a12cc1198624d2bfc0dd`. The command receipt records
  local HEAD `759991eb7cc58bd0ca6d2cb9b06380c629cf6b75` plus all uncommitted integration
  paths. Fingerprint before/after every final command is identical.
- Actual Linux Swift6.2: **925 XCTest +58 Swift Testing**,
  no failures/errors; **18 independent executable reference suites passed**.
  Locked GMP/MPFR/SymEngine checks,42 pinned SwiftMath files, native arithmetic
  ABI references and16 coverage metadata controls passed.
  `Evidence/Build57-ReferenceResults.json` and `Build57-Validation.zip` retain
  raw logs, XML, actual protocol transcripts, binary hashes and earlier failures.

## Completed Build56 CI — supersedes the former running status

[Full CI52890728145](https://github.com/airanluo-dot/Axiom/actions/runs/52890728145)
and [focused recognition52890728131](https://github.com/airanluo-dot/Axiom/actions/runs/52890728131)
both completed. `Evidence/Build56-CIResults.json` identifies the exact source,
original downloadable archives and retained hashes.

- Portable job163741802836 passed909 XCTest +58 Swift Testing and all14
  independent executable suites.
- Native job163741802475 **failed**:939 XCTest ran with one failed method
  containing the three near-unit complex-log failures; Swift Testing emitted
  partial successful results before the recognition process SIGTRAP. It does
  not count as a complete successful Swift Testing run.13/14 reference suites
  passed. The real ARM64 app packaged, relocated helpers passed their separate
  checks, and the app process launched; physical UI was not tested.
- Both original Darwin hyperbolic defects are fixed in this actual run:
  C98/98 +ABI11/11, CLI/MCP94/94 each. Elementary C/CLI/MCP each137/140:
  ln/log10/log2 of the fixed near-unit input lost a tiny real component at C.
- Independent focused raster and four packaged original-stroke calls yielded
  real stacks in PencilKit's preference initialization, with
  `CFEqual(NULL)` and no bundle information in the crash reports. Runtime
  bundle identity is a repair hypothesis requiring the new explicit trace. PNG/model execution was
  not reached in these calls. This does not prove the separate nil fraction
  candidate has the same cause, nor validate the earlier raster orientation fix.

## Build57 repairs and actual shared evidence

- Compensated `fma`/TwoSum near-unit `log1p` preserves complex logarithm real
  components while retaining platform principal phase/signed zeros. All original
  140 fixture expectations and tolerances are unchanged: C/CLI/MCP140/140;
 48 independent boundary values also passed. New Darwin execution is required.
- Complex arithmetic reuses GMP/MPFR only for risky intermediate scaling and
  cancellation; CLI/MCP36/36 independent rational cases pass.
- Exact conic incidence and supported arc filtering pass29/29 per protocol,
  retaining the original false-coincidence and direct-API rounding failures.
  The original24 arc references and14 document roundtrips per interface pass.
- Existing GMP/MPFR certifies tiny1x1/2x2 eigenpairs:20/20 per CLI/MCP with0 ULP
  roots and independently recomputed residuals. General native3x3+ remains the
  existing Accelerate path.
- Density scaling passes35 fixed values through two entry points,70/70 each
  CLI/MCP. The first full run's normal-density precision failure is retained
  and repaired with its original3e-15 assertion unchanged.
- Packaged CLI/MCP now receive real generated Mach-O bundle identities. Native
  Swift Testing uses a development-only identified host that loads the unchanged
  test bundle and preserves original arguments/results. Actual usage and identity
  are recorded; missing usage fails verification. No SDK binary is edited and no
  test is skipped. This is an unverified Darwin candidate until the next CI.
- Student typed Unicode workflow still checks both curves, exact intersections
  (-2,0)/(4,6), save/reopen and CLI/MCP/SVG roundtrip. OCR and physical UI remain
  separate. Conditional-list fixtures still preserve lazy unused branches.

## Next concrete work

1. Save this coherent Build57 integration, compare remote/local Git trees, then
   fast-forward main only if it still matches the inspected parent. Record the
   new SHA and inspect that source's full and focused Mac CI, without rewriting
   this pre-push evidence as a CI pass.
2. Read `artifacts/native-test-host/*/Results.json`, native/raster test logs,
   `handwriting-diagnostics/Results.json` and formula bundle results. Verify actual
   identified test-host execution, CLI/MCP identifiers and no pre-raster trap.
   Then independently diagnose fraction candidates, raster pixels, model input,
   output parsing and correction semantics. Keep raw strokes and all failures.
3. Verify all140 elementary and94 hyperbolic executable cases on Darwin, plus
   conics29/eigen20/density70/arithmetic36 through actual native CLI/MCP.
4. Continue original scope: general conic/quartic completeness, dynamic list
   ranks, symbolic capabilities, editor/rendering/documents/Shortcuts/accessibility
   and physical/offline acceptance. The factor audit's FLINT candidate is isolated
   and not integrated into this product; native linkage must be proven before
   claiming any new factorization capability.
5. Run `python3 script/build_native_math.py --check`,
   `python3 script/verify_swiftmath.py`, shared `swift test --parallel`,
   `python3 script/test_native_math.py`, and all18 suites via
   `python3 script/run_reference_checks.py`. On authorized Apple Silicon/macOS27/
   Xcode27 use `Docs/FormulaImageRecognition.md` and
   `python3 script/native_swift_test.py --parallel`, then actual
   `./script/build_and_run.sh`, `./script/make_distribution.sh`, relocated bundle
   and formula bundle checks. Full358-row/native/physical acceptance and
   `script/release_gate.py` still block any tag, release or accepted installer.

## Archived Build56 pre-push validation

The following sections preserve the earlier pre-push observations and their
then-pending next steps. The current status and completed CI above supersede
their running/pending descriptions without deleting original evidence.


- Single goal: **Axiom 0.1.0 Beta 1**, `v0.1.0-beta.1`; **unreleased**.
- Integration branch: `codex/continuation-20261231`; canonical build **56**.
  Restored from actual `main` `632438bce975256b9b384708d597e38802d0c3c0`
  (Build55). Original dirty worktrees were preserved; no rollback or force push.
- Independently verified modules already saved on the remote continuation branch:
  complex range repair `1e71813d380e3724cd227d9e8d722a11264d0250` and recovered
  circular arcs `a26b38e5341165b6c2fc8d6fbd29fb0bddc94f9f`.
  Their Git trees exactly match local tested module trees. This paragraph records
  the pre-main-push state; subsequent native CI must identify its actual head SHA.
- Final local source fingerprint: `a0d48ecf65085203f63bacab7985dae17e0b4ca226d3fcb7611b868c342b6bc0`.
  The command receipt records local HEAD `ae936209493518671c2839702cb4b163a43083a1` plus the
  explicit uncommitted integration changes. Fingerprint before/after all commands
  is identical; committed document-only evidence does not change that fingerprint.
- Actual Linux Swift6.2 results: **909 XCTest +58 Swift Testing**,
  zero failures/errors; all **14 independent executable reference suites passed**.
  `Evidence/Build56-ReferenceResults.json` indexes original logs,XML,protocol
  requests/responses,binary hashes and `Build56-Validation.zip`.
- Fresh native dependencies use the unchanged locked GMP6.3.0,MPFR4.2.2 and
  SymEngine0.16.1 sources/hashes. GMP/MPFR upstream checks and final dependency
  precheck passed;42 pinned SwiftMath files/two reversible patches verified.
  Independent native ABI checks passed647 integer,15 elementary,6 polynomial,
  42 interval and34 rational-binary64 cases. Original missing-m4/cmake failure is
  retained; tools were extracted from verified configured Debian downloads into
  the task directory, without changing product dependency versions.

## Implemented and measured in this checkpoint

- Complex range reduction preserves tiny tanh/atanh components at the native C
  boundary: C98/98,ABI11/11,CLI/MCP94/94 each. Original77 input/expectation/tolerance
  cases remain unchanged. Actual platform libm output and adapted output are
  independently recorded. Darwin rerun remains required.
- Recovered17 C99 complex elementary functions, preserving principal branches,
  signed zero, explicit complex types and integer powers. C/CLI/MCP140/140 each
  andABI11/11 passed. Near-overflow/cancellation complex multiplication/division
  gaps remain separate; local follow-up commit
  `8944e4219abc666b9e2303a9f9e7168857f3906f` has not yet been merged or verified.
- Source-preserving circular arcs now filter support-circle intersections to
  the closed arc and retain exact endpoint/tangent/coincidence/transform and
  document semantics.87 targeted tests,24 reference cases and14 roundtrips per
  CLI/MCP passed. General conic and arc-glider limits are still explicit.
- Conditional list plotting retains statically proven extra result axes without
  evaluating unused branches. Initial22 failed assertions were retained and
  corrected by recording the shadowable Boolean fallback assumptions.34 targeted
  tests and seven actual plot2d cases per CLI/MCP pass; the original32/32 lazy
  list controls also pass. Dynamic/unknown result ranks are still incomplete.
- Original handwriting raster evidence proved a vertical inversion. The extra
  caller CTM flip is removed; actual native pixel registration, raw stroke/archive
  preservation, synchronous per-stage diagnostics and same-input LLDB reruns are
  ready. No native test or crash fix is inferred from the Linux result.
- Student workflow entered `y=(x²−4)/2` and `y=x+2`, obtained exact intersections
  `(-2,0)` and `(4,6)`, checked65 samples per curve and1025 SVG vertices, then
  saved/reopened in fresh CLI and MCP processes in both directions. Expression,
  style,viewport,geometry and exported SVG bytes survived. This is typed input;
  OCR, GUI and physical interaction remain unaccepted.
- CI runs all independent reference suites and retains overall failure, even if
  an earlier reference fails. Native failed tests no longer block independent
  raster,packaged helper,formula and debugger evidence. Each student rerun uses
  a fresh output directory; the initial existing-output guard failure is kept.

## Remaining work and exact resumption

1. Push the coherent Build56 tree, verify the remote SHA, and inspect the native
   and portable runs for that SHA. Keep local conclusions separate from CI.
   No new native result exists in this pre-push record.
2. Read `artifacts/native-swift-tests.log`, `recognition-check/raster-tests.log`,
   `handwriting-diagnostics/Results.json` and the LLDB process stderr/stacks from
   native CI. Isolate PencilKit fraction nil,recognition test signal5 and both
   packaged helper traps independently. Preserve original strokes and every
   failed result; do not provide expected formulas to the recognition engine.
3. Confirm both old complex Darwin failures and all new elementary references.
   Then merge/verify the separate complex-arithmetic checkpoint with
   `swift test --filter ComplexArithmeticTests` and
   `python3 script/test_complex_arithmetic_reference.py`, before full validation.
4. General conics still falsely report coincidence after exact coefficients
   are rounded to binary64. `Evidence/ConicCoincidence-Build55-Before.json`
   preserves the actual counterexample. Follow-up is isolated on
   `codex/conics-20261231`, in `ElementaryIntersections.swift` and
   `ConicIntersections.swift`; no completion is claimed.
5. Continue all original requirements, native formula editing/recognition,
   rendering, documents, accessibility,Shortcuts,offline and physical acceptance.
   All **358 original requirements remain pending final acceptance**. Coverage
   states are evidence categories, never a product completion percentage.
6. Run `python3 script/build_native_math.py --check`,
   `python3 script/verify_swiftmath.py`, `swift test --parallel`,
   `python3 script/test_native_math.py` and `python3 script/run_reference_checks.py`.
   On authorized Apple Silicon/macOS27/Xcode27 follow `Docs/FormulaImageRecognition.md`,
   then run `./script/build_and_run.sh`, `./script/make_distribution.sh`,
   `python3 script/test_native_bundle.py dist/Axiom.app` and
   `python3 script/test_formula_recognition_bundle.py dist/Axiom.app`.
   `script/release_gate.py` remains blocked; no tag,release or accepted installer
   may be published before complete native and physical evidence exists.

## Build55 completed CI, recovered on 2026-12-31

The earlier continuation claimed that Build55 native results had not yet arrived.
Actual [CI52878383276](https://github.com/airanluo-dot/Axiom/actions/runs/52878383276)
completed **failure** at 2026-12-31 09:47:55 Asia/Shanghai. This supersedes that
stale status, not the original implementation or its successful shared evidence.
`Evidence/Build55-CIResults.json` indexes the original portable/native ZIPs,
complete native job log, each artifact member/hash and the source-specific jobs.

- Portable job163700769132 passed **864 XCTest +58 Swift Testing** and all prior
  executable references, including unchanged list controls **32/32 per CLI/MCP**.
  The previous 7/32 baseline and all original failures remain preserved.
- Native job163700768335 actually built the Apple Silicon application, verified
  moved helpers and launched the process. This is not physical UI acceptance.
- Formula resources loaded in the real relocated application. **Six distinct
  image samples** passed **12/12 protocol checks**; **four single-formula samples**
  passed **20/20 structural/value checks**. These are not twelve images or general
  OCR/handwriting accuracy. The former alias-path failure no longer blocked this
  printed fixture set.
- PencilKit still produced no fraction candidate. The recognition test process
  exited signal5. Both packaged original-stroke formula calls exited -5 with empty
  stderr, before drawing math checks. The old collector found zero matching crash
  reports. These observations do not establish one common cause.
- The original handwritten PNG was vertically inverted relative to its source:
  six-pixel registration found20/27 original positions versus27/27 mirrored ones.
  The Build56 source removes the extra caller CTM flip and adds a real native
  pixel-registration assertion; its native rerun is pending.
- Complex native reference passed75/77; CLI and MCP each72/74. The two tiny
  components were already zero at the C ABI reference layer, before Swift/JSON.
  The exact original failures and tolerances remain. Build56 shared checks are
  separate from the still-required Darwin rerun.

## Historical checkpoints

- Previous committed implementation: **Build 54**,
  `c8449be2cb9571595c86eb37cea91f435e5e114b` on `main`.
  [CI52876993567](https://github.com/airanluo-dot/Axiom/actions/runs/52876993567)
  portable job163696148124 passed **839 XCTest +58 Swift Testing** and all
  executable references. Its original17-member artifact and exact job snapshot
  are in `Evidence/Build54-Portable-CI.zip` and `Build54-CIResults.json`.
  Native job163696147180 and focused recognition job163696154106 were queued
  without executed steps in the recorded snapshot. Shared fingerprint
  `31793101a1b0fb0bd48fc3330532266143686bcc8aa37cc54b0e967465b6e2c5`
  and local evidence remain in `Evidence/Build54-ReferenceResults.json`.
  Formula resource inventory now canonicalizes roots/children consistently and
  compares complete path components. Six portable filesystem tests passed while
  pinned hashes/sizes, unknown/missing files and internal-symlink rejection remain.
  Darwin alias and full compiled-pack tests await actual native execution. The
  unchanged relocated formula harness remains decisive. The separate Build52
  signal5 and original PencilKit fraction are not claimed fixed by path handling.
- Previous committed implementation: **Build 53**,
  `6c86021437c9f284e7a9325db5b89a54bce06384` on `main`.
  [CI52875629953](https://github.com/airanluo-dot/Axiom/actions/runs/52875629953)
  portable job163691583304 passed **833 XCTest +58 Swift Testing**, the native C99
  bridge77 references/11 ABI controls, CLI/MCP74 complex cases each, and all
  existing precision, matrix, moments, scope, geometry and protocol references.
  The original17-member artifact is retained as `Evidence/Build53-Portable-CI.zip`;
  exact metadata is in `Evidence/Build53-CIResults.json`. Native job163691582476
  cancelled after15minutes1second with no assigned runner/steps; focused
  recognition job163691582275 also cancelled without executing. The cancellation
  reason is not established; no native product result is inferred.
  Local shared evidence fingerprint
  `78e71e9a5f26a820d89bef396ba8fa7908d363e97dcab2ee484b9e19502536b2`
  and all raw before/after evidence remain in `Evidence/Build53-ReferenceResults.json`
  and `Build53-Validation.zip`. Native C99 handles12 complex hyperbolic/inverse/
  reciprocal functions plus aliases, with signed-zero/principal-branch and bounded
  subnormal handling. Ordinary real/MPFR contracts are unchanged. Initial C module
  import and XCTUnwrap test-harness failures were corrected without changing math
  assertions and retained in the archive. Developer mpmath1.3.0 is pinned/licensed,
  not a product runtime dependency. CI now retains actual DiagnosticReports when
  available, without attributing the Build52 signal5 to an unproven cause.
- Previous implementation: **Build 52, shared verification passed**, based on
  committed Build51 below; implementation commit
  `a90901d7b712b1b3b7fb3938f50460946772ffd8` on `main`.
  [CI 52871509460](https://github.com/airanluo-dot/Axiom/actions/runs/52871509460)
  portable job `163677845935` passed 826 XCTest/58 Swift Testing and all references.
  Its original 15-member portable archive and 92-member native archive are retained.
  Native job `163677845487` ran on ARM64/macOS27.0.1/Xcode27.1/Swift6.4:
  **855 XCTest passed**, plus **66 App and 1 Document Swift Testing** cases.
  Actual App distribution, strict ad-hoc signatures, relocated helpers, all
  CLI/MCP references and process launch passed. Both original Vision image
  fixtures and the previously failing runtime UTType conformance passed.
  The original PencilKit fraction still failed (whole drawing/three groups nil).
  The recognition test process terminated with signal5 before the six-image
  and derived-handwriting inference results. Its cause is not established.
  Packaged formula inference failed before prediction because its resource
  inventory compared different legal /private/tmp and /tmp path spellings.
  Original outputs/logs are indexed by `Evidence/Build52-CIResults.json`.
  Focused recognition job163677845895 cancelled after15minutes without a
  runner or steps; no recognition ran in that separate job, cause unknown.
  **826 XCTest +58 Swift Testing passed**, with zero failures/errors and stable
  source fingerprint `d866597f98b300131bd1f17e297737d7f63631b2447ba4cad3282844d1316cf0`.
  Actual CLI/MCP passed 68 cross-module boundary cases, 12 executable domain
  guards, 14 imported-scope evaluations and 21 exact geometry/ordering cases.
  The existing 95 precision, 16 matrix, 30 moment, 10 function-binding and
  recognized-LaTeX references also passed, along with 8 solver and 7 derivation
  cases per protocol. `Evidence/Build52-ReferenceResults.json` indexes unchanged
  original logs/XML, requests/responses, binary hashes and validation archive.
  The first full run passed 825 XCTest but failed one pre-existing Swift Testing
  assertion: fence-first Markdown scanning split a cross-line backtick span.
  The original assertion was preserved; source-order literal-region scanning
  repaired the regression. Both runs and the extra regression are retained.
  Implemented: shared GMP/MPFR elementary intersections before render conversion;
  certified final spatial projection; exact stable sorting/mixed comparisons;
  correct 3D section axes/resolution/budgets; foreign declaration/builtin scope;
  literal Markdown code; and unknown-field rejection from the actual bundled
  workspace schema through both files and inline machine documents.
  Before-fix executable evidence is preserved in `Evidence/Build51-Scope-Audit.zip`.
  A focused native recognition workflow now executes the same product modules
  and original fixtures independently of app packaging. It is additional
  diagnostic evidence, not a replacement for the full native/release gates.
  **Partial native evidence is now recorded; full native and physical acceptance remain blocked.**
  Remaining: original PencilKit recognition, formula process trap and installed
  model path handling; physical Shortcuts/interaction/accessibility/performance.
  Arc intersections and list Boolean/conditional semantics remain in progress.
  The following Build53 addresses complex hyperbolic functions without deleting
  the original failures or claiming whole-complex-domain acceptance.
- Previous committed implementation: **Build 51**,
  `0f16e659933d2e6166da05b06938b9e87391134c` on `main`.
  [CI 52867051457](https://github.com/airanluo-dot/Axiom/actions/runs/52867051457)
  portable job `163662833066` succeeded with 776 XCTest/58 Swift Testing and all
  executable references. Its unchanged 14-member archive is preserved in
  `Evidence/Build51-Portable-CI.zip`; exact metadata is indexed by
  `Evidence/Build51-CIResults.json`. Native job `163662832303` cancelled after 15 minutes
  and 1 second with runner ID 0, an empty runner name and no steps. The cause
  is not established; no native product test or build ran.
  Local shared verification also passed.
  **776 XCTest +58 Swift Testing** passed with zero failures/errors in the
  actual parallel build. Source fingerprint remained `2fc85fe4d93c218a9837e80838447357cb780ec955709265f2306550abb7d572`.
  Actual executable checks passed 8 solver and 7 derivation cases per CLI/MCP,
  other shared protocol checks, and 13 CLI recognition validation/host-boundary
  requests. Linux MCP truthfully omits unavailable native recognition; it did
  not perform model inference. `Evidence/Build51-ReferenceResults.json` and its
  unchanged validation ZIP retain original logs/XML and protocol responses.
  Vision now attempts independently labeled fast recognition only after actual
  accurate recovery failures. The same completed fast request supplies both
  primary text and character evidence; language and failure provenance remain.
  Formula handwriting now renders the original PKDrawing into white sRGB using
  the native async drawing API, then invokes the existing offline Core ML image
  engine. UI, CLI/MCP and a separate App Intent share this path. Original
  strokes, native archive identity, bounds and PNG hashes are retained. Existing
  PencilKit text recognition and its failed fixture remain separate and unchanged.
  A new seventh derived-image native test and relocated CLI/MCP checks retain
  raw results and only then compare AST/value with the independent fraction.
  The first fixture preparation caught a unified-diff EOF error that appended a
  patch header to the JSON. Exact 2885 original bytes were restored from the
  SHA-verified Build48 ZIP; all nine applied files were independently compared,
  and the initial failure plus correction are preserved. Expected hash unchanged.
  **Actual Mac rendering/inference, Vision recovery, new Intent metadata,
  signing/relocation and physical acceptance are pending.** No release follows
  from shared tests. Next: inspect the real native CI; review its saved PNG,
  raw LaTeX/token sequence, failure chain and installed bundle behavior.
- Previous implementation: **Build 50**,
  `6a05d5e77d3d742c0791e9f83662c8d4db13ca0b`, based on Build49
  `7c12e21d58511340d5b60eb2d6e86c4b4e2a354b` on `main`.
  [Verification CI 52865416531](https://github.com/airanluo-dot/Axiom/actions/runs/52865416531)
  portable job `163657283181` succeeded: 774 XCTest/55 Swift Testing and all
  executable references. The unchanged 14-member portable artifact and exact
  metadata are retained in `Evidence/Build50-Portable-CI.zip` and
  `Evidence/Build50-CIResults.json`. Native job `163657282653` cancelled after 15 minutes
  and 1 second with runner ID 0, empty runner name and no steps. Its log request
  returned BlobNotFound. The underlying cancellation cause is not established;
  independently queueing the jobs did not produce native execution in this run.
  Shared compilation passed, followed by **774 XCTest +55 Swift Testing** with
  zero failures/errors, including the actual CI parallel mode and XML. The first
  run's two tangent failures exposed lost parentheses around negative power bases;
  the shared serializer is repaired and the unchanged failures plus new regression
  evidence are retained. A separate reference-checker wrapper error was corrected
  without changing the product MCP contract.
  All executable references passed: **95 precision, 51 cross-module boundary and
  12 returned-domain-guard cases per protocol**, plus 8 solver, 7 derivation,
  16 matrix, 30 moment, 10 function-binding and 10 recognized-LaTeX requests.
  Native ABI checks passed: 647 integer, 15 elementary, 6 polynomial, 42 interval
  and 34 rational/binary64 checks. The 16 coverage checks preserve all 358 rows.
  `Evidence/Build50-ReferenceResults.json` indexes original logs/XML/receipts,
  exact binaries and source fingerprint; `Evidence/Build50-Validation.zip` retains
  them unchanged. This is Linux/shared evidence, **not macOS or physical acceptance**.
  Implemented repairs: whole-family original-domain guards, scale-invariant
  tangent membership/normalization, exact shared list moments, GMP/MPFR real
  roots and reciprocal hyperbolics, range-safe exact unit conversions, and
  shared table-header search. See `PrecisionAndUnitBoundaries.md`,
  `ListStatisticsArithmetic.md`, `TangentPlanes.md`, and the system API contract.
  General unresolved domains remain conditional; exact membership does not project
  approximate off-surface coordinates; real precision and resource limits remain.
  Next work is actual native validation and the observed Vision/PencilKit failures.
  Build51 recognition work is tracked separately above; it is not verified
  by the Build50 record. Native and
  portable CI are now independently queued so one job need not wait for the other;
  no claim is made that this repairs the unexplained prior runner cancellation.
- Previous implementation: **Build 49**,
  `7c12e21d58511340d5b60eb2d6e86c4b4e2a354b`, based on
  `607dbbbfc39f52a0c87e8e58d08840061723e14a` on `main`.
  [Build49 verification](https://github.com/airanluo-dot/Axiom/actions/runs/52860377051)
  portable job `163640076996` passed 728 XCTest and 55 Swift Testing; native
  job `163641126308` cancelled after 15 minutes and 1 second with runner ID 0,
  no assigned runner name and no steps. Its log request returned BlobNotFound;
  the underlying scheduling/cancellation cause is not established. No product
  native result is inferred. Separate model probe
  [52860377065](https://github.com/airanluo-dot/Axiom/actions/runs/52860377065),
  job `163640077046`, succeeded for all six original images. Unchanged artifacts
  `Evidence/Build49-Portable-CI.zip` and `Evidence/Build49-CoreML-Probe.zip` are
  retained; `Evidence/Build49-CIResults.json` indexes the exact job metadata,
  original artifacts and actual probe results. No installer or release was published.
  Shared compilation succeeded; **728 XCTest and 55 Swift Testing passed**.
  An initial Linux discovery failure from three synchronous actor-isolated
  XCTest methods was corrected by using the framework's async entry points;
  all assertions remain and the original failure log is retained.
  This build integrates the explicit Core ML formula-image operation, mode and
  review UI, CLI/MCP input contract, separate App Intent, compiled model pack,
  unchanged model-LaTeX parser references, controlled radical layout patches,
  correct installed resource roots, and real App registration before type tests.
  Product macOS model execution, radical raster tests, code signing and both
  relocated-bundle harnesses are **pending**, not inherited from the probe.
  See `FormulaImageRecognition.md`, `CoreMLFormulaRecognition.md`, and
  `NativeRadicalLayout.md`. Native tests use a real built app and verified model;
  all source acquisition occurs at development/build time, not in the product.
  Actual CLI/MCP references also passed: 8 solver, 7 derivation, 57 precision,
  16 matrix, 30 distribution moment and 10 function-binding cases, plus four
  unchanged recognized single-formula outputs with 10 requests per protocol.
  Native ABI and 16 scope-gate checks passed. All original local evidence is
  indexed in `Evidence/Build49-ReferenceResults.json`, including the unchanged
  23-member `Evidence/Build49-Validation.zip` (SHA256
  `f2d5d01db68151ab192ed4e0c444f9727f2001adeeb0b68756cd330184855dba`).
  A separate whole-scope review reproduced real system-domain, tangent scaling,
  unit range, high-precision function, table-header search and list-statistics
  defects. `KnownLimits.md` and three `Evidence/Build49-Scope-Audit-*.json`
  transcripts preserve their original failures. Build50 above implements and
  independently checks bounded corrections; affected rows now have partial
  automated evidence and remain pending complete acceptance.
- Previous implementation: **Build 48**, `a5629aafde2b4f268e07ed038d50521d536dae20`,
  based on `01fef1c49c9308a0d5e11ee7a6a98995edd5373c` on `main`.
  Portable CI passed **717 XCTest +49 Swift Testing**, all 16 coverage checks
  and every actual executable reference suite. Native CI completed **741 XCTest
  with zero failures**, **61/62 App Swift Testing**, **1/1 Document**, and
  **26/29 Recognition**. All four new structural AX tests passed. Remaining
  failures are two Vision images, the PencilKit fraction, and the SwiftPM host's
  unregistered custom UTType. Xcode App compilation and App Intents metadata
  succeeded; packaging then failed at codesign because resource links were
  placed at the bundle root. Relocation and GUI launch did not execute.
  [Verification CI 52854799510](https://github.com/airanluo-dot/Axiom/actions/runs/52854799510),
  native job `163622341661`; unchanged full native evidence ZIP retained locally
  and in this repository, not an installer.
  [Model probe CI 52854799716](https://github.com/airanluo-dot/Axiom/actions/runs/52854799716)
  job `163621195447` **succeeded** on ARM64 macOS 27.0.1: six original images,
  six encoder and 211 decoder calls, all six outputs terminated with EOS.
  `CoreMLFormulaProbeResults.md` retains all raw LaTeX, timings, and reviewed
  images. Four single-formula structures match; original Build48 CLI/MCP
  accepted fraction/matrix but rejected spaced indexed-root and array cases.
  A text control and three separated formulas are not one calculation.
  This isolated probe is not complete product or handwriting acceptance.
  `Evidence/Build48-CIResults.json` indexes the unchanged portable/native/probe
  artifacts and actual failures. `Evidence/Build48-ReferenceResults.json`
  separately indexes local evidence.
- Previous implementation: **Build 47**,
  `25bf16ea327dbb3601a0cb70cd17f28f40bf2966`, based on evidence revision
  `68e4ce37793ac4611a960d98408f964575393432` on `main`.
  [CI 52850198309](https://github.com/airanluo-dot/Axiom/actions/runs/52850198309)
  portable job `163605640129` passed 717 XCTest +49 Swift Testing and every
  actual executable reference suite. Native job `163606790757` cancelled after
  15 minutes and 1 second with runner ID 0, an empty runner name and no steps.
  The underlying reason is not established; no native source result is inferred.
  The completed CI log was inspected; `Evidence/Build47-CIResults.json` preserves
  its result/selected original lines. Actual local results, executable hashes and
  the complete validation archive are indexed by `Evidence/Build47-ReferenceResults.json`.
- Previous implementation: **Build 46**,
  `8d4852983365914b7a448392412654f7dea841c8`.
  [CI 52843701971](https://github.com/airanluo-dot/Axiom/actions/runs/52843701971)
  portable job `163583541935` passed 682 XCTest +49 Swift Testing and all actual
  executable references. Native jobs `163585240263` and retry `163594379275`
  each cancelled after 15 minutes and 1 second with no assigned runner or steps.
  They supply no Build 46 native test/build result. The underlying cancellation
  reason is not established. Retry shared entry `163594381134` reuses the original
  successful job timestamps, not a newly claimed execution. See
  `Evidence/Build46-CIResults.json`.
- Earlier completed native implementation run: **Build 45**,
  `67fbec61a188e167b0658f22d75001e2324423a6`.
  [Build 45 CI 52837681674](https://github.com/airanluo-dot/Axiom/actions/runs/52837681674):
  portable job `163563047029` passed the complete shared suite and actual
  CLI/MCP/reference checks. Native job `163564471107` finished with **677 XCTest
  passed, all 54 App Swift Testing passed, 1 Document Swift Testing passed, and
  26/29 Recognition Swift Testing passed**. Two real image fixtures failed in
  Vision and the real stroke fixture returned no text. App compilation reached
  App Intents metadata extraction, which rejected the custom UTType expression.
  Packaging failed; relocation and GUI launch did not run. The Build 46
  `.json` parent-type filter correction subsequently passed metadata extraction
  in Build48; the separate runtime registration failure is recorded above.
- Previous implementation: Build 44
  `b4f20eaca5204d2a6a2d3a3521371b26e13ef4c9`.
  [Build 44 CI 52832790995](https://github.com/airanluo-dot/Axiom/actions/runs/52832790995):
  portable job `163546473313` passed. Native job `163548220710` passed
  dependency/ABI and actual CLI/MCP checks, including 40 precision and 16 matrix
  references. The raw ARM64 matrix receipt is
  `Evidence/LinearAlgebra-Build44-NativeResults.json`. Its native test/App
  compilation failed on the same two errors as Build 43; relocation and launch
  did not execute. Build 45 subsequently executed the corrected camera and
  typesetter tests; its different recognition/metadata failures remain above.
- Earlier implementation: Build 43
  `f6758c8734336124905c85d224525f78c988925f`.
  [Build 43 CI 52829338484](https://github.com/airanluo-dot/Axiom/actions/runs/52829338484):
  portable job `163534744243` passed. Native job `163537119635` passed locked
  library/ABI and actual CLI/MCP precision checks, but test compilation failed
  on a Swift Testing key-path macro expansion and App compilation failed because
  `SCNNode` has no `userData`. No native test executable or complete App ran.
- Prior Build 42 is `fb7c5be73549d0eba8bec3501849e21e3fd0a34e`; its CI math
  passed but the precision receipt initially hit container ownership checks.
  Build 41 `51a4b30bfd8ae28340aba49ecb0d801c6aaef297` passed portable CI, but
  native downloads timed out. Both actual failures and subsequent corrections
  remain in `Verification-2026-12-31.md`.
- The implementation checkpoint containing this file adds the native dependency
  integration and repairs below. Resolve current source with
  `git log -1 --format='%H %s'` and the latest implementation revision with
  `git log -1 --format='%H %s' -- Sources`.
- Complete scope: **358 preserved requirements** in `Coverage.json`. None has
  been promoted to complete physical/product acceptance by this checkpoint.

## Implemented and actually verified

The pre-existing parser, exact rationals, mathematical/domain semantics, plotting,
geometry, statistics, documents, native editor, sessions and UI/CLI/MCP/Intents
continue to be the project base. No duplicate project or reset to README occurred.

New implementation:

1. **GMP 6.3.0** replaces the original integer implementation behind its existing
   immutable Swift value/C ABI. Exact rational serialization and sign/remainder
   semantics stay intact.
2. **MPFR 4.2.2** supplies sqrt/exp/log/atan/sin/cos/pi inside the existing
   decimal interpreter. **SymEngine 0.16.1** supplies exact rational polynomial
   powers. Axiom retains lexical user functions, domains and extraneous-root
   checks. `axiom capabilities` reports running library versions.
3. Fixed native sources/licenses/build receipts and actually called GMP/MPFR
   libraries. Bundling/relocation scripts, corresponding sources and license
   copies are implemented; the complete relocated App still awaits native
   verification. App/CLI/MCP have no Python or external process calculation dependency.
4. **SwiftMath 1.8.1** calls native Core Text for formula results and note
   attachments, with fixed Latin Modern Math resources. Structural editing and
   its existing IME/selection/undo remain. LaTeX negative-base/nested-power and
   indexed-root grouping is corrected with AST/value roundtrip tests.
5. Native 3D camera document/session consumers, real SceneKit pose/hit-testing
   paths and keyboard actions; coordinate-definition Inspector choice. Their
   portable semantics passed; Build 45 also passed the actual SceneKit camera
   and hit identity tests. Physical trackpad and display acceptance remain.
6. Geometry sampling compiler fix and typed-value regression; corrected geometry
   and MCP fixtures retain strong original assertions and add transport checks.

Build 42 adds propagated real intervals for high precision and an explicit
validated zero-exponent identity before SymEngine polynomial powers. See the
correctness checkpoint below.

Actual Build 47 local tests: **717 XCTest + 49 Swift Testing cases passed** on
Linux Swift 6.2 after **74 targeted cases**. Actual CLI/MCP interoperability,
8 solver regression calls, 7 shared derivations, typed unsupported derivation,
**57 precision**, **16 matrix**, **30 distribution-moment** and **10 formula-binding**
reference cases passed through both executables. Seven formula cases also passed
complete editable LaTeX/MathML export/import, independent presentation identity
checks and recomputation with their original function scope.

The actual native ABI check passed **629 integer, 15 original elementary,
6 polynomial, 21 interval and 34 rational-to-binary64/sqrt checks**. Its source
hashes still match the integrated bridge. GMP upstream: **177 pass / 1 skip**;
MPFR: **198 pass**. SymEngine full upstream tests were not run. SwiftMath's **39
fixed files** retain their pinned hashes and mapped upstream byte comparisons.

These results do not cover every possible expression. The independent numerical
counterexamples below were discovered after the earlier Build 41 suite and are
now preserved as Build 42 regressions. The detailed record is
`Verification-2026-12-31.md`; source-selection details are `NativeMathLibraries.md`
and `FormulaTechnology.md`.

## Build 42 correctness checkpoint

Build 41 compared two fixed-point approximations, which could agree on a rounded
zero before resolving catastrophic cancellation. Its actual CLI and MCP each
failed 24 of 40 independent reference cases. Original failures remain in
`Evidence/HighPrecision-Build41-Counterexamples.json`.

The shared high-precision interpreter now propagates outward-rounded GMP rational
bounds and MPFR elementary bounds. It resolves comparisons, integral predicates
and domains before selecting branches; it increases working precision when a
bound remains ambiguous. It only returns a decimal when both bounds round to the
same requested value. Exact rational/elementary/π provenance retains genuine
zeros, known poles and identities; original definitions and lexical function
scope remain. Unresolved cases at the documented work limit return an explicit
non-convergence error.

The same **40 cases passed through both actual CLI and MCP**, including amplified
small values, cancellation, poles, rounding boundaries, lazy conditionals and
real-domain failures. `Evidence/HighPrecision-Build42-ReferenceResults.json`
records source fingerprint, fixture hash, actual version and every response.
`ValidationCases/HighPrecisionCancellation.json` retains full expected decimals
and analytic/reference provenance. CI runs this same transport check.

Independent native review additionally checked 31 interval values/statuses and
190 polynomial coefficients. Four zero-exponent subprocess checks prevent the
SymEngine 0.16.1 upstream `pow_upoly(..., 0)` nonterminating loop from recurring.
The adapter validates input before returning the constant polynomial one; user
expression `0^0` retains its separate domain error. Reproduction and full results
are in `Evidence/NativeArithmeticIndependentReview.json`.

These fixes close the recorded counterexamples, not the entire mathematical or
native acceptance scope. SCI-007 therefore remains partial and acceptance pending.

## Build 43 build-environment corrections

GMP/MPFR archives now have GNU official HTTPS mirrors with unchanged versions
and SHA256. Real mirror downloads matched the locks; a real HTTP failure fell
through to the next locked source, and an intentionally wrong checksum was
rejected before caching. Each attempt has finite connection/transfer/process
timeouts; the receipt records the actual selected/effective URL and failed
attempts. Existing cache provenance is explicitly unknown. See
`Evidence/NativeSourceMirrorReview.json`.

The precision evidence script now supplies only this selected repository as a
trusted path for its read-only Git metadata commands. It does not edit global
Git configuration or weaken trust for other directories. The source fingerprint,
fixture hash and exact result checks remain mandatory.

## Build 44 linear algebra and deployment checkpoint

The actual symmetric-eigen/least-squares scale failures from Build 42 are
preserved in `Evidence/LinearAlgebraScalingBefore.json`. The repair adds bounded
matrix/response scales, stable binary exponent restoration, dimensionless
residual checks, preserved numerical-rank semantics and original-unit regression
uncertainty. Existing valid diagonal/mixed-response cases remain finite.

macOS non-diagonal symmetric problems now call Apple `DSYEV` by default;
full-rank QR uses `DGEQRF`, `DORMQR` and `DTRTRS`. Explicit `maxIterations` retains
bounded Jacobi through UI/shared API/CLI/MCP. DSYEV does not invent an iteration
count; exact diagonal operations report their actual zero rotations. Portable
paths retain the original algorithms with the scaling corrections. See
`LinearAlgebraTechnology.md` and the updated `AgentAPI.md`.

Actual Linux verification: **90 targeted tests**, then **638 XCTest + 49 Swift
Testing cases**, original CLI/MCP checks, **16/16 independent matrix cases through
each CLI and MCP**, and the existing **40/40 precision cases through each** all
passed. Independent Decimal100 checks recompute eigenvector orthogonality,
scaled residuals and least-squares stationarity; tiny eigenvalues cannot pass
as false zeros. Full reference responses, binary hashes and the source
fingerprint are in `Evidence/LinearAlgebra-Build44-ReferenceResults.json`.
The subsequent Build 44 ARM64 receipt passed all 16 cases through CLI/MCP.
Three non-diagonal symmetric results explicitly identify DSYEV. Non-diagonal
QR results passed their reference checks; their public array response does not
contain a backend trace. See `Evidence/LinearAlgebra-Build44-NativeResults.json`.

`test_native_bundle.py` now copies a real packaged app outside the checkout and
checks actual native helper calculations, signatures, architecture and library
paths. It is wired into verification and publishing; its receipt is uploaded.
Build 45 restricts ordinary verification uploads to test/build evidence;
installers and their checksums are published only by the existing full-acceptance
release workflow. Only its portable mathematical assertions and syntax have been verified so far;
**macOS relocation has not run yet**. See `NativeBundleVerification.md`.

CI now reruns for `Docs/ValidationCases/**` changes, while ordinary documentation
checkpoints remain excluded. The fixtures are also included in the source
fingerprint. No reference-value change can be silently treated as a docs-only
update by the new workflow.

## Build 45 solver and native compilation checkpoint

The equation solver now reuses the existing bounded exact rational-factor
search before its linear/quadratic remainder. Repeated factors such as
`(3*x+1)^3` produce one exact `-1/3` root. Unresolved higher-degree remainders
still report incomplete results; the original coefficient search limit remains.

Independent review and actual CLI calls exposed rounded-coordinate interval
errors for quadratic roots and denominator exclusions. Exact rational/algebraic
comparisons now decide membership before display rounding. The same review
caught a product-scale change that could mask a near-pole residual elsewhere;
scale expansion now requires both whole original sides to be globally defined
polynomials. Original-domain, cancellation and near-pole validation remain.
The original failures are retained in `Evidence/QuadraticInterval-Before.json`
and `Evidence/PolynomialResidualScale-Before.json`.

The final source passed **654 XCTest + 49 Swift Testing**, including all 16 new
solver methods, **8 real solver cases through each CLI/MCP**, all 40 precision
cases and all 16 matrix cases through each. Full solver responses, actual binary
hashes, version and the common source fingerprint are in
`Evidence/Solver-Build45-ReferenceResults.json`. `KnownLimits.md` retains the
remaining unsupported cases rather than treating bounded searches as proofs.

The native SceneKit identity now uses a retained main-actor-associated object,
leaving node role names intact. The Swift Testing assertion uses an equivalent
explicit closure. These corrected the exact Build 43 compiler diagnostics;
Build 45 actually executed the camera, identity and SwiftMath tests successfully.
The workflow saves successfully built
and independently checked dependency caches before UI compilation, preserving
verification even when a later unrelated native step fails.

## Build 46 learning, repeated roots and geometry checkpoint

Learning equation derivations now observe the same shared solver execution:
original-domain exclusions, exact rational divisions, retained zero-product
branches, the remaining linear/quadratic work and unresolved higher-degree
branches. This closes the former mismatch where the solver found an exact cubic
root but the default learning panel rejected the request. For forms with no
verified algebraic trace, the native adapter may return the actual ordinary
solution with a separate explanation-unavailable notice. Domain, resource and
cancellation errors are never converted into that fallback. See
`NativeLearningSolve.md`, `LearningDerivations.md` and the actual before response
`Evidence/LearningSolve-Before.json`.

When the existing bounded rational search stops, the exact solver now reuses
the existing polynomial GCD and verifies division by `gcd(P,P′)`. The quotient
preserves distinct zero sets, not polynomial identity. Repeated irrational
quadratics such as `(x²−2)²` now reach the existing exact quadratic path; original
denominator and zero-power exclusions are applied first. Repeated unresolved
cubics remain incomplete. The unchanged rational search bound still has an
explicit square-free counterexample. See `KnownLimits.md` and the retained
`Evidence/RepeatedQuadratic-Before.json`.

The geometry editor now has actual native controls for parameter expressions,
published names, four conic forms and gliders on lines, segments, circles and
conics. Fixed versus linked fields, document degrees versus conic parameter
radians, and draft conflicts use the existing geometry/workspace APIs. One
submission produces one document source assignment and follows its existing
undo transaction. Eight actual shared-API regression methods passed locally;
SwiftUI execution and physical controls remain pending. See
`NativeGeometryEditing.md`.

The full local suite passed **682 XCTest + 49 Swift Testing**; CLI/MCP matched
for **8 solver cases and 7 derivations**, including independent analytic root
coordinates and original-domain exclusions. Both also retained the explicit
unsupported-derivation error for `sin(x)=0`; only the UI adapter handles the
transparent fallback. Existing **40 precision** and **16 matrix** references
passed again. The receipt records fingerprint
`cc664644fbd8ec6fd1293a2c852d38d995681716f6bb03da34af933c816281c6`.

Build 45 App Intents metadata extraction could not statically resolve
`UTType.axiomWorkspace`. The Build 46 parameter filter uses its framework-defined
`.json` parent while preserving actual `.axiom` schema validation, security-scoped
reading and the custom output type. This is an implementation correction with a
new native UTType conformance test; Xcode metadata extraction, relocated bundle
and launch must still run before claiming it fixed in a packaged application.

## Build 47 formula identity, moments and native import checkpoint

A named user function can override `sqrt`, `root`, `matrix` or `abs`; literal
radical/matrix/bar notation must still select the standard operation. The shared
parser, structural editor, native typesetters, clipboard and document exporters
now carry custom-function identities separately from the set of parseable names.
Native presentation draws a forced builtin only at the current call; nested user
calls keep their context. Interchange preserves explicit builtin/alias ASTs even
when a plain mathematical glyph cannot encode that identity. Sixteen new portable
formula XCTest passed; new native PDF/SwiftMath checks are still pending. See
`FormulaFunctionSemantics.md` and the preserved Build 46 before responses.

Closed-form distribution moments reuse exact GMP rational arithmetic and a
narrow outward-rounded MPFR conversion. Mean, variance and standard deviation
have independent range checks; the deviation is computed before narrowing the
variance. Thirty independent Decimal2400 cases through CLI and MCP cover all
11 affected distribution families, including genuine zeros and omitted moments.
These checks do not validate CDF, quantile, median or weighted-data accumulation.
High precision additionally supports inverse hyperbolic functions and aliases,
with the existing domain, user-function, cancellation and resource semantics.
See `DistributionMomentsAndInverseHyperbolic.md`.

The native import adapter now queues accepted drops instead of silently losing
requests received during an active import. Four portable queue-state tests passed,
including cancellation followed by a new drop. XML-only, namespaced MathML is
routed to the strict shared parser. Actual AppKit pasteboard and physical import
interaction still require the native tests in `NativeImportInteraction.md`.

The verified source fingerprint is
`f64333bd54e1d6f0da2af012aa338fb23adb55d2cda7ba99de3797656c9665f7`.
`Evidence/Build47-Validation.zip` retains all final reference responses, actual
exported files, test XML/logs and the separate corrected build/harness failures;
`Evidence/Build47-ReferenceResults.json` indexes every archive member and hash.
The earlier native recognition/rendering fixtures are also preserved in
`Evidence/Native-Build45-Fixtures.zip`, beyond temporary Actions retention.

## Build 48 accessibility and isolated recognition probe

Whole-formula structure selection now uses AppKit accessibility help, custom
operations and announcements to expose the actual fraction/root/other selected
node. The atomic text field keeps its true text value and selected range.
Copy, Delete and Cancel use the existing structural edit, clipboard and undo
paths; stale selection snapshots and IME composition cannot apply old actions.
Four real AppKit regression tests have been added but **not executed here**.
See `FormulaAccessibility.md`; the local 60 XCTest +24 Swift Testing results
exercise available App/version code, not these macOS-only tests or VoiceOver.

The independent PP-FormulaNet-plus-L Core ML probe now has fixed model/config
URLs, exact licenses, actual model interfaces and an in-process Swift adapter.
All 10 files (184932894 bytes) and six unchanged Build 45 images passed actual
SHA256 verification. A real same-size changed README in a temporary model cache
was rejected by the complete preparation CLI in `--verify-only` mode; the other
nine files and original cache were checked unchanged. The Linux executable
correctly exits 78 because Core ML is unavailable; **this is not native model
compilation or inference**. Its receipt and the original preparation result are
preserved with the Build 48 evidence.

`.github/workflows/formula-model-probe.yml` is a separate, narrowly triggered
native development probe with a finite job deadline and original image/result
artifacts. It is not part of the app, and it does not replace any existing
recognition assertion. Core Graphics resampling has not been established as
pixel-equivalent to upstream Torchvision; actual prepared PNGs and tokens must
be reviewed before judging model quality. See `CoreMLFormulaProbe.md` for the
complete locked sources, six-input command, limitations and output contract.

The complete original 358 identities and requirement descriptions now have a
fixed `CoverageBaseline.json` derived from Build 39. Repository and release
checks share the same original-scope/state validator. Additional rows are
allowed; deleting/replacing original requirements and claiming acceptance over
an explicit automated failure are rejected. This does not invent a requirement
that every physical criterion must have an automated test. The baseline is part
of the source fingerprint and its changes trigger CI. All 16 focused metadata regressions passed; the actual repository check exited
0 and the actual release gate exited 1 for all 358 incomplete requirements.
`Evidence/CoverageGate-Build48-Results.json` preserves those command outputs.

## Historical Build 56 native/remaining blockers

This preserved list describes Build 56 only. Use the current checkpoint and source-specific later evidence for subsequent repairs.

- Run the new Build56 source on the authorized Apple Silicon macOS27/Xcode27
  runner. Its Linux success cannot replace native math, Core ML, PencilKit,
  AppKit, relocated helpers or packaged model execution.
- Original PencilKit fraction, recognition-test signal5 and packaged -5 remain
  distinct open observations. Inspect `artifacts/native-swift-tests.log`,
  `artifacts/recognition-check/`, `artifacts/handwriting-diagnostics/` and final
  crash collection. Retain the first failed stage and debugger stack before any
  cause claim; do not replace the source pen samples or expected assertions.
- Verify stable complex tanh/atanh ranges and signed zeros on Darwin with the
  unchanged77 references plus21 new boundary references, direct libm/C ABI/Swift
  and CLI/MCP evidence. All platform results must match their source fingerprint.
- Recovered arcs need the full shared reference run and native execution. General
  conic intersections and all arc-glider/UI requirements remain scope. A newly
  reproduced circle/general-conic near-coincidence error is retained in
  `Evidence/ConicCoincidence-Build55-Before.json`; a binary64 equality must not
  replace exact coefficient distinctions.
- List-control evaluation keeps its validated unselected-branch laziness.
  Additional nested plot result dimensions and varying component ranks remain
  unfinished; `ListConditionalEvaluation.md` describes the exact current limits.
- Complete higher-degree algebraic root isolation, remaining numerical working
  ranges and the rest of the original mathematical/public-function ledger still
  require actual implementation and individual evidence. No pending row is removed.
- Physical macOS27 acceptance remains: Chinese IME, keyboard/trackpad, VoiceOver,
  document conflicts, autosave, offline operation, recognition corpus, Shortcuts
  and measured display/memory/performance. CI launch does not establish these.
- `AcceptanceEvidence.json` remains absent. `script/release_gate.py` must continue
  to block publication until the entire original scope and real acceptance pass.

## Resume and validate

```bash
git fetch origin main
git status --short --branch
git log -5 --format='%h %ad %s' --date=iso-strict
# Preserve unrelated local work; update by fast-forward only.
python3 script/version.py
python3 script/build_native_math.py --check
python3 script/check_repository.py
python3 script/test_native_math.py
swift test --jobs 2 --parallel --xunit-output artifacts/tests.xml
python3 script/test_interfaces.py
python3 script/test_precision_reference.py
python3 script/test_linear_algebra_reference.py
python3 script/test_distribution_moments_reference.py
python3 script/test_formula_context_reference.py
python3 script/test_recognized_latex_reference.py
python3 script/test_scope_boundary_reference.py
python3 script/test_exact_geometry_reference.py
python3 script/test_complex_hyperbolic_reference.py
python3 script/test_list_control_reference.py
```

`build_native_math.py` accepts `--source-cache PATH` for already obtained locked
archives. It records compiler, SDK, architecture, source hashes and actual output
hashes, verifies the cache identity, and runs GMP/MPFR upstream checks with
`--check`. SwiftMath is fully vendored; `verify_swiftmath.py` verifies its files.
Apple Silicon macOS 27 / Xcode 27 uses `./script/build_and_run.sh` and
`./script/make_distribution.sh`. Publishing additionally requires the complete
`python3 script/release_gate.py` evidence gate.

CI uploads portable/native XML, reference JSON, native build receipts/upstream
logs and actual rendered fixtures. Ordinary verification builds and relocates
the package inside the runner without uploading an unaccepted DMG/ZIP or its
checksums. Inspect `.github/workflows/verify.yml` for current evidence paths.

## Cross-thread persistence

After each verified module, record its real result and any discovered failures,
update affected coverage rows, commit to this repository and inspect CI. Record
implementation commit/run IDs here when available. Keep one coordinated Swift
build when agents share limited memory/temp disk. Module checkpoints do not split
this single full-scope first Beta into phased releases.
