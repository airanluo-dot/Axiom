# Axiom · 公理

A native macOS 27 mathematical computing, graphing and Agent workspace for Apple
Silicon. The single full-scope delivery target is **Axiom 0.1.0 Beta 1**
(`v0.1.0-beta.1`). This tree is **unreleased development source**. No complete
Desmos replacement, validated installer or physical Mac acceptance is claimed
until the coverage and release gates pass.

## 实际原生界面记录

新建空白工作区，点击「试试抛物线与直线」，右侧可查看交点 **(−2, 0)** 和 **(4, 6)**。可以把 `y=x+2` 改为 `y=x+3`，按 ⌘Z 撤销并保存；[示例文档](Examples/ParabolaAndLine.axiom)与[入门手册](Docs/OfflineGuide.md)随应用安装。

以下图片来自 [a69 的实际原生测试](https://github.com/airanluo-dot/Axiom/actions/runs/52971447946/job/164008168893)，分别是重开的学生文档、空白工作区与重开的统计文档。它们对应当次 Apple Silicon 虚拟 Mac 的源码和界面；后续集成、实体设备及完整目标仍需各自验收。

![原生抛物线与直线，检查器列出两个交点](Docs/Evidence/Cloud-UI-a69bcfd-05-reopened-curves-and-intersections.png)

<details>
<summary>查看同一次运行的空白工作区与统计图</summary>

![空白工作区中的表达式、图形、导入及示例入口](Docs/Evidence/Cloud-UI-a69bcfd-00-empty-workspace.png)

![重开的直方图、点图和箱线图工作区](Docs/Evidence/Cloud-UI-a69bcfd-settings15-reopened-1.png)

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

The coverage ledger retains every requirement for the same complete first Beta.
It distinguishes partial/source implementation from automated verification and
acceptance. Generic OCR is not claimed to recognize arbitrary 2D handwritten
math. Numerical candidates are not advertised as global symbolic proofs.
Release automation refuses incomplete scope or missing native/physical evidence.

## Versions

`Sources/AxiomVersion/Resources/Version.json` is the single version source.
Generated Xcode/bundle versions remain numeric, while Beta metadata is separate.
SemVer comparison is numeric, Stable follows same-version Betas, and update
selection never downgrades. Beta accepts Beta/Stable; Stable defaults to Stable.
Published tags are immutable. Releases need real DMG/ZIP files, SHA256 checksums,
complete acceptance and accurate release notes.
