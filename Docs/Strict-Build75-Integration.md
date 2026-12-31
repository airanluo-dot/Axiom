# 历史记录 · Axiom 0.1.0 Beta 1 — 严格 Build 75 组合

> 下文记录 Build 75 当时的操作。项目所有者更新了首次试用要求，
> 当前以[发布条件变更](ContinuationAuthority-2026-12-31.md)为准。
> 发布作业 52995052748 的两次尝试均已确认取消。

## 状态与源码

当前目标仍为唯一 `0.1.0 Beta 1 / v0.1.0-beta.1`，未发布。基于现有 main `1d0745ae81c70933db1561661dfa92bdc8ed5745` 的既有历史，从严格保存点 `2806df84f4e310ca1812f36e0b350550067ad2f0` 接续。再次核对并行分支已到 `689b6c5a` Build 74，故本组合仅将 canonical `Version.json` 的 build 递增至 75；其他版本产物由实际 `python3 script/version.py` 生成。

这个源码保存点尚未执行完整验证。已有 PR #1 的原 head `fe7709d2` 对应 Build 72；在核对组合树后只普通快进一次，不强推，不改 main，不发标签或安装包。完整原 358 个 ID/requirement 文本逐项保留，最终验收仍全部 pending。Finder 已有真实原生失败，Coverage 如实记 failed，而非继续写 not_run。

## 实际纳入的修复与原有证据

| 内容 | 纳入来源 | 已有实际成绩及边界 |
| --- | --- | --- |
| Parser 显式 continuation 与逐阶段原请求/回复诊断 | `512ae807` | clean `c215854b` 的 Darwin Debug、Release 各 CLI/MCP 20/20、各 303 个业务请求；15 个唯一聚焦 XCTest。旧 Debug 原输入和两份 LLDB 保留。严格诊断基线未分配 runner，不能算数学失败或通过。 |
| 复数矩阵 RREF | `8f95e2a1` | 被测 `88bc23c4` 的 Linux 62 XCTest、CLI/MCP 各 31/31、26 ABI 控制；最初数学失败及随后 ABI 验证器读取版本数组失败均保留。复用固定 FLINT QQ(i) 约简及原输入残差检查。 |
| 椭圆/一般圆锥曲线面积 | `7e5d5de1`，加并行 `feaca9d7` 的比例保真增量 | 原 `1f931083` 的 191 XCTest、36/36、15 ABI、40 controls 独立保留；后续工作区记录 `166d97c1…` 的 192 XCTest、38/38、15 ABI、42 controls 区分精确比例图像与显式近似系数。没有改写旧 oracle 修订或原失败。 |
| 原生窗口恢复与工具条宽度 | `63ea8c18`、`a2670074` | 四项窗口矩形逻辑仅有 Linux 成绩。AppKit 观察器、可压缩提示和 12 次实际统计读回的显示边界检查仍待 Mac。所有原数值、hittable、绘图和保存/重开断言保留。布局观察进入原统计回执，附件白名单不变。 |
| Finder 原生路由与 file-reference URL 校验 | `8ff9373c` | 被测 `499e36de` 的 51 个 Linux 控制、原 16 scope/status 控制通过。真实 Swift CFURL 解析、处理程序/PID 观察待 Mac。保留实际双击、30 秒等待、原文件身份和全部旧步骤；激活失败根因尚未确定。 |

严格几何合并仅取 `projectedImage` 的系数比例分支；保留当前 `preservingZeroSignsOf` 与精确偏移来源保护。保留当前 ComponentPlanner 的已验证代码。并行分支降低发布门槛的内容不进入此树。

## 统一验证

完整参考注册从 73 增至 75，加入 RREF 与面积的固定输入。两个平台分别执行原有依赖检查、全部 Swift 测试和所有独立参考；新增 native RREF/area ABI 检查不因另一独立步骤失败而被跳过。Linux 实际 Release helpers 另跑 Parser/积分、RREF 和面积参考；Mac 的移动后与隔离网络环境下的真实 app helpers 同样跑这三套，分别要求 20/31/38 项。

原部分分式诊断会在解析或完整性检查失败前保存每阶段 stdin/stdout/stderr/退出/超时、源码和 helper 身份，MCP 在 CLI 失败后仍独立执行。所有原始阶段文件加入 CI artifact，未完成协议用 incomplete 和 null 通过数表示。

原 CI 命令由工作流执行：`build_native_math.py --check`、`verify_swiftmath.py`、完整 `swift test --parallel` / `native_swift_test.py`、`run_reference_checks.py`、构建/打包、移动离线 helper、公式识别、实际学生和 Finder UI。实际环境与源码 fingerprint 以新 run 的原件为准。根执行器不可用，没有本地 Swift 或 Mac 成绩。

## 已结束的旧原生 run

[Build 71 run 52983806686](https://github.com/airanluo-dot/Axiom/actions/runs/52983806686) 已结束 failure。实际 checkout `3bb243b2` 与 PR head `e2874523` 同树 `33934040…`；源指纹 `132f9b87…`，工作区干净。原 XML 独立回读为 1578 XCTest、137 Swift Testing，均零失败/错误/跳过；两个真实学生 UI 流程及其统计设置、原文件读回通过。部分分式接口和 Finder 激活仍失败。完整 decoded job log、14 个逐字节/哈希验证的原成员在 `Docs/Evidence/NativeBuild71-3bb243/Originals.zip`，它是明确标注的选定原件归档，不是官方 artifact ZIP。不能把此旧成绩算作 Build 75。

Build 72 的 Linux 完整原成绩见 `Docs/StrictBuild72PortableReadback.md`。其 Mac 在本保存点仍执行学生步骤，并已报告旧 Parser 接口失败；原完整 run 结果后续记录，不把尚未结束写成成功。

## 继续工作与发布边界

- 独立分支继续验证复数 rank/nullspace/rowspace/columnspace/leftnullspace、椭圆周长，以及 Student t 窄区间概率；这些尚未纳入本保存点，不宣称完成。
- 下一原生失败若仍为 Finder，直接检查新 handler/default bundle/PID/前台观察及原双击后截图。不能用设置默认关联或程序化打开替代真实 Finder 验收。
- 如统计检查器仍失败，读取原两统计回执的 `inspectorLayouts`，区分屏幕边界、恢复后的尺寸与实际可见性；不得放松原数值或图像检查。
- 最终全量 358 项、完整原生 UI 与实体机验收及严格 release_gate 均通过之前不发布；4 项未运行和 1 项真实失败也不是其余 353 项已完成，后者仅有部分自动证据。
