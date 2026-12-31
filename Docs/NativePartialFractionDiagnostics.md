# Native partial-fraction transport diagnostics

This isolated checkpoint preserves a real Mac failure before changing the product.

The original Build 70 source `cde98ecb453e29a3ab4c62e6c4ac1a24d56a7ce8`
reported an incomplete CLI response batch in its 20-case partial-fractions reference
during [run 52980778444](https://github.com/airanluo-dot/Axiom/actions/runs/52980778444).
The complete official early archive and all 73 suite-log hashes were verified by
the read-only reader `52987295709`; the source-bound original record is at
`d7c932c65e102fd31fe6627e9374e0e3180c5b26`, described in
`Docs/NativeInterfacesBuild70Readback.md`.

The old factor-named error was reused for integration, differentiation of the
returned primitive, and evaluation. It does not identify the failing phase.
Its shared invoker discarded the local process record before the caller could
persist it. No exit code, timeout or mathematical root cause is inferred from
the zero passing counters.

## Diagnostic-only change

The shared `invoke` accepts an optional original-record callback. It calls that
callback immediately after the subprocess returns, before parsing or reply-count
validation. Existing callers retain the same default behavior.

The partial-fraction checker writes each real command's exact captured stdin,
stdout, stderr, exit status or timeout together with request identities and
source/helper hashes before checking its replies. The three phases remain
integration, differentiating the actual returned primitive, and evaluating the
actual returned expressions. It also checkpoints its top-level receipt.
CLI and MCP verification have independent exception boundaries. An incomplete
protocol reports a null passing count and an explicit incomplete status; the
overall result remains failed. No missing mathematical observation is fabricated.

The original 20-case fixture, all mathematical assertions and tolerances,
`Sources/`, and the shared 180-second per-process budget remain unchanged in
this first diagnostic checkpoint. The five synthetic callback controls only
test preservation and failure propagation; they execute no Axiom helper and
are not mathematical verification.

## Focused native execution

The independent workflow requires the authorized `xcode-27` runner and records
actual ARM64, macOS, Xcode, SDK, Swift, checkout and source fingerprint. It runs
the existing locked dependency check and SwiftMath source verification, builds
both real debug helpers and executes the original reference. There is no model
preparation, UI run, full product rerun or release action.

```sh
python3 script/build_native_math.py --check
python3 script/verify_swiftmath.py
swift build --product axiom
swift build --product axiom-mcp
python3 script/test_rational_partial_fractions_reference.py --binary-dir .build/debug --output artifacts/native-partial-fractions/ReferenceResults.json
```

Every original exception still fails the required reference step. Its always-run
observer retains the raw receipts, stage transcripts, dependency/build logs and
source metadata in `artifacts/native-partial-fractions/`, with a bounded ZIP
and complete recoverable log frames. Collector success never changes the test
outcome. The diagnostic source is `8afa81fd7ce75a7e6f72168a9f76b1aefac0fa9f`.
Its run `52988935905` ended with workflow conclusion `failure`; the only job
`164066312556` ended `cancelled`, with `steps=[]` and `runner_id=0` in the
original API response. No product/test execution was observed and this is not a
mathematical reproduction or a passing diagnostic control. No retry was requested.

All 358 final requirements and release conditions remain pending.

## 已核对的 Parser 修复与严格接续

原故障已由独立 clean 8c 的真实 Debug 输入和 LLDB 栈定位为 Parser 调用栈失败；同源旧 Release 通过结果独立保留。随后 clean c215 在真实 Darwin arm64 的 Debug、Release 均完成原 20/20、每接口 303 请求，15 个聚焦 XCTest 无失败或跳过。完整官方归档、逐条请求与回复核对、工作区来源区别及审查见 [NativeParserStack.md](NativeParserStack.md) 和 `Evidence/NativeParserStack-c215/Audit.json`。

此严格分支仅选择 c215 的 `Parser.swift`（blob `1eea947efe439214701ec725163208a800890875`）和原 `ParserStackTests.swift`（blob `f848b4a612da1b3f77e8dc6b719b46ea9456c587`）。本分支的逐阶段提前落盘和独立 MCP 诊断保持不变。其五项 synthetic 控制尚未实际执行；应纳入下一次现有轻量控制或完整验证，不把外部检查器成绩移作本诊断器成绩。此次保存不触发新的 focused Mac，组合源码继续由严格完整 CI 验证。
