# Axiom · 公理

**[Axiom 0.1.0 Beta 2](https://github.com/airanluo-dot/Axiom/releases/tag/v0.1.0-beta.2)** · Apple Silicon · macOS 27 · Build 87

[下载 DMG](https://github.com/airanluo-dot/Axiom/releases/download/v0.1.0-beta.2/Axiom-0.1.0-beta.2-macos-arm64.dmg) · [下载 ZIP](https://github.com/airanluo-dot/Axiom/releases/download/v0.1.0-beta.2/Axiom-0.1.0-beta.2-macos-arm64.zip) · [SHA256](https://github.com/airanluo-dot/Axiom/releases/download/v0.1.0-beta.2/SHA256SUMS.txt) · [构建清单](https://github.com/airanluo-dot/Axiom/releases/download/v0.1.0-beta.2/BuildManifest.json)

[Mac Beta 2 更新说明](Docs/ReleaseNotes/v0.1.0-beta.2.md) · [Mac Beta 1 下载](https://github.com/airanluo-dot/Axiom/releases/tag/v0.1.0-beta.1)

公理是原生的离线数学工作区。输入或校正公式，绘制二维、三维图形，保存可编辑的数学文档，
也可通过随附的 CLI 和 MCP 使用同一计算引擎。

A native macOS 27 workspace for offline mathematics, plotting, documents and automation.
[Mac release history](https://github.com/airanluo-dot/Axiom/releases) · [Windows x64 Beta 1](https://github.com/airanluo-dot/Axiom/releases/tag/windows-v0.1.0-beta.1)

## 开始试用

下载一种格式即可。打开 DMG 后把 Axiom 拖到「应用程序」，或解压 ZIP 后移动 Axiom.app。
本版使用 ad-hoc 本地签名，没有 Developer ID 签名和已验证的随包公证票据，
macOS 可能会阻止首次启动。请核对文件摘要并参考 [Apple 的安全说明](https://support.apple.com/zh-cn/102445)。
试用时请保留重要文档的备份。有多个副本时，可先启动目标版本再按 ⌘O 打开文档。

新建空白工作区，点击「试试抛物线与直线」。选中图线，右侧会列出交点
**(−2, 0)** 和 **(4, 6)**。把 `y=x+2` 改为 `y=x+3` 观察变化，
按 ⌘Z 撤销，再按 ⌘S 保存。重开文档后仍可编辑两条曲线。
[示例文档](Examples/ParabolaAndLine.axiom)和[入门手册](Docs/OfflineGuide.md)都随应用安装。

[发布后源码修复与原生截图](Docs/Evidence/MacWindow82/Integrated/README.md)记录了 Build 82 的检查器和画布改进。
[Beta 1 的原始安装包和校验信息](https://github.com/airanluo-dot/Axiom/releases/tag/v0.1.0-beta.1)保持原样。

下图来自 [Build 79 的原生界面测试](https://github.com/airanluo-dot/Axiom/actions/runs/53010824772/job/164139939035)。
学生示例保存重开和 Finder 双击都已通过。在测试机的 1024 × 768 屏幕上，
统计检查器底边超出可用区域 3 点，统计设置的后续步骤未完成。
若读数显示不全，请适当降低窗口高度。

![公理中的抛物线和直线，右侧检查器列出两个已证明的交点](Docs/Evidence/Main-8b0f7b6/StudentReopened.png)

<details>
<summary>查看此前 Build 68 的空白工作区和统计图</summary>

可以直接输入公式，也可以载入示例。

![空白文档中的新建表达式、绘制图像、导入和示例入口](Docs/Evidence/Cloud-UI-a69bcfd-00-empty-workspace.png)

对同一组数据改变分组对齐方式或纵轴，再把图形设置和数据一起保存。

![重开的统计工作区中同时显示直方图、点图和箱线图](Docs/Evidence/Cloud-UI-a69bcfd-settings15-reopened-1.png)

</details>

## Build and run

Use an Apple Silicon Mac, macOS 27 and Xcode 27:

```bash
python3 script/version.py
python3 script/build_native_math.py --check
python3 script/verify_swiftmath.py
python3 script/prepare_formula_model_probe.py
python3 script/prepare_handwriting_formula_fixture.py --output artifacts/formula-model-probe/fixtures
python3 script/bundle_formula_model.py --output artifacts/formula-model/compiled
./script/package_app.sh debug
AXIOM_NATIVE_APP_BUNDLE=dist/Axiom.app \
AXIOM_FORMULA_MODEL_DIRECTORY=artifacts/formula-model/compiled \
AXIOM_FORMULA_FIXTURE_DIRECTORY=artifacts/formula-model-probe/fixtures \
AXIOM_FORMULA_RESULT_OUTPUT=artifacts/formula-recognition \
AXIOM_RECOGNITION_FIXTURE_OUTPUT=artifacts/recognition \
AXIOM_RENDER_FIXTURE_OUTPUT=artifacts/rendering \
python3 script/native_swift_test.py --parallel
python3 script/test_native_math.py
python3 script/test_polynomial_factor_candidate.py --installed
python3 script/test_polynomial_real_root_count.py
python3 script/test_normal_tail_native.py
python3 script/test_native_flint_functions.py
python3 script/run_reference_checks.py
./script/build_and_run.sh
```

Native Swift Testing uses the identified development host described in
[NativeTestHost.md](Docs/NativeTestHost.md), preserving the original test bundles
and arguments. Shared Linux verification continues to use `swift test --parallel`.

Open `Axiom.xcodeproj` and select the `AxiomMac` scheme for the native app target.
The Codex Run action uses the same build-and-run script. The package also produces
`axiom` and `axiom-mcp`, sharing all computation and document semantics. Native
distribution builds use `./script/make_distribution.sh`; artifacts in `dist/`
are not automatically published as Releases.

## Project map

| Module | Responsibility |
|---|---|
| AxiomMath | Parsing, exact arithmetic, complex numbers, high precision, symbolic/numerical calculus |
| AxiomNumerics | Matrices, native Accelerate decompositions, statistics, distributions and regression |
| AxiomPlot / AxiomGeometry | Shared curve/mesh sampling and dynamic constructions |
| AxiomDocument | Open versioned JSON, file revisions, CSV/TSV and history |
| AxiomRecognition | Offline native image/stroke recognition and portable correction data |
| AxiomAutomation | One dispatcher for UI, CLI, structured API, MCP and App Intents |
| AxiomApp | Native document windows, formula editing, graphics, recognition and optional local explanations |

Core calculations are offline. Optional localhost AI explains computed results;
it is never the mathematical oracle. Optional update checks query public GitHub
release metadata. No Desmos API, account requirement or embedded browser is used.

## Requirements and evidence

- [Full product requirement](Docs/ProductRequirements.md)
- [Machine-readable coverage ledger](Docs/Coverage.json)
- [Acceptance and physical Mac procedures](Docs/Acceptance.md)
- [Agent API and MCP](Docs/AgentAPI.md)
- [Shared architecture](Docs/Architecture.md)
- [Latest development continuation](Docs/DevelopmentProgress.md)
- [Native math dependencies and actual verification](Docs/NativeMathLibraries.md)
- [Native complex hyperbolic functions and independent references](Docs/ComplexHyperbolic.md)
- [Native formula typesetting and fixed sources](Docs/FormulaTechnology.md)
- [Offline formula-image recognition and native verification](Docs/FormulaImageRecognition.md)
- [File formats and preservation](Docs/FileFormats.md)
- [Open document schema](Schema/workspace.schema.json)
- [Contributor/Agent instructions](AGENTS.md)

Development notes are independent of publishing. Generic OCR is not claimed to recognize arbitrary 2D handwritten
math. Numerical candidates are not advertised as global symbolic proofs.

## Versions

`Sources/AxiomVersion/Resources/Version.json` is the single version source.
Generated Xcode/bundle versions remain numeric, while Beta metadata is separate.
SemVer comparison is numeric, Stable follows same-version Betas, and update
selection never downgrades. Beta accepts Beta/Stable; Stable defaults to Stable.
Published tags are immutable. Releases need real DMG/ZIP files, SHA256 checksums,
a source-bound manifest and accurate release notes.
