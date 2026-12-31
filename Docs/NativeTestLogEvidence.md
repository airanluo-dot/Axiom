# 原生测试原件的工作流日志导出

## 目的和范围

`script/emit_native_test_evidence.py` 默认 `mathematical` profile 只读取已有的 `artifacts/native-tests.xml`、`artifacts/native-tests-swift-testing.xml` 和 `artifacts/NativeMethods.json`。它不启动测试，不生成测试 XML，不筛除失败，不重写输入文件，也不修改原测试步骤的退出码。

完整 Verify 工作流在「Mathematical and document correctness」之后、早期原件上传之前，用单独的 `always()` 步骤调用它。原数学测试命令、`pipefail`、`check_native_methods.py` 和上传的原 XML/日志保持不变；早期与最终 artifact 另加 `NativeTestEvidence.json`。修改基准为严格验收分支提交 `b651889655d0ca8c34f992bbf9abd34218410c48`，没有接入 Beta 范围或 physical Mac 豁免规则。

## 原始字节与边界

每个输入对应三个明确前缀：

- `AXIOM_NATIVE_TEST_EVIDENCE_BEGIN`：文件名、状态、原始 byte 数、SHA256、base64 字符数、块数及当前源码 commit/fingerprint。
- `AXIOM_NATIVE_TEST_EVIDENCE_DATA`：文件名、从 0 开始的连续块序号、最多 4096 字符的 base64 数据。
- `AXIOM_NATIVE_TEST_EVIDENCE_END`：与 BEGIN 相同的身份、长度、摘要与块数。

存在但 XML/JSON 解析失败的文件仍导出完整原字节。文件不存在则明确记为 missing，读取错误记为 read-error，不补造内容。两者的 bytes 和 sha256 为 null，不会伪装为空结果文件。存在的空文件有其真实空字节摘要，并保留解析失败。

恢复时必须同时找到匹配的 BEGIN 与 END，检查所有序号连续且不重复、实际 base64 长度等于声明值，严格解码后重新核对 byte 数和 SHA256。任一条件不符就将日志视为不完整原件；不能仅凭部分块、成功的导出步骤或 SUMMARY 声称已经取得 XML。GitHub 日志若遭截断，也不能据此重建缺失部分。

## 诊断 JSON

`NativeTestEvidence.json` 记录工作区实际 Git commit、既有 `release_gate.source_fingerprint()` 的计算结果、GitHub run/job/attempt/SHA，以及两者 SHA 是否一致。任一身份读取失败均以 null 和明确 error 保留，不用环境值代替实际 Git HEAD。

XML 观察值分别记录 testcase、failure、error、skipped 元素的确切数量；按原有 classname/name 二元组统计唯一身份、重复身份和缺少字段的条目，同时保留各 testsuite 的原始属性。断言元素数量可能多于失败方法数量，两者不混用，也不从“没有 failure 元素”推断原生通过或实机验收。NativeMethods.json 若存在，保留其原 JSON 内容与原 bytes；它若未生成，也不会补写该文件。

日志最后的 SUMMARY 与新诊断 JSON 内容一致。写诊断 JSON 使用临时文件和原子替换，避免跟随已有诊断文件符号链接覆盖被观察的输入。脚本返回值仅表示导出动作是否完成，不代表数学、原生、覆盖或发布门禁通过。

## 当前实际验证

本次开发环境没有可执行 Python 的本地执行器，没有为此新建 CI 或 Mac 任务。Python 脚本和工作流的实际执行仍待下一次统一完整运行，不能写成已经通过原生测试。

已用 V8 对 [Build 67 原 Linux artifact 的两份原 XML](https://github.com/airanluo-dot/Axiom/tree/4ecf65b0bf5f076cfc6270d18ae87810f8b6030f/Docs/Evidence/Build67-167527a/Linux) 执行 4096 字符 base64 分块与恢复控制：

| 原件 | bytes | 数据块 | 恢复后原 bytes/SHA256 |
| --- | ---: | ---: | --- |
| portable-tests.xml | 220494 | 72 | 完全一致 |
| portable-tests-swift-testing.xml | 10491 | 4 | 完全一致 |

[V8WireFormatControl.json](Evidence/NativeTestLogEmission/V8WireFormatControl.json) 保留原件来源、摘要、实际块数以及一次调用提取器参数类型错误；更正的只是控制调用参数，原 ZIP 与解压实现均未改变。该控制验证日志载荷规格，不等于执行了新 Python 脚本，不产生任何产品或原生验收成绩。

## 学生 UI 的原始输出

严格集成另加 `--profile student-ui --artifacts artifacts/native-student-ui`。完整与专项学生工作流在原 UI 步骤之后独立 `always()` 导出；原测试命令、断言、退出结果和原文件均不改。此项针对运行 52961519887 的实际问题：工作流只显示事件合成超时，具体动作和失败阶段仍在单独的 UI 回执与命令日志里。

该 profile 只观察明确列出的现有学生、统计设置、点坐标复制、只读读回和自动保存 JSON，以及 `Logs/test-without-building.log`、`Logs/xcresult-summary.log`、`Logs/read-only-cli-mcp.log`。嵌套相对路径完整保留；不存在的成员明确记为 missing。文本日志按原字节导出，标记 raw-log，不将其解析成 JSON 或推断测试结果。诊断文件位于该输出目录下的 `NativeTestEvidence.json`，原来的数学 profile 及三份输入保持不变。

新增 profile 尚未执行 Python 或 Mac；下一次实际统一验证才能提供执行结果。已有 V8 控制只证明共享分块载荷规格，不能冒充这项执行。

## 完整 Linux 运行的原件

统一 Build 68 工作流另用 `--profile portable` 观察已有 `portable-tests.xml`、`portable-tests-swift-testing.xml` 与 `protocol/ReferenceSuiteResults.json`。它在原实际测试及接口步骤后独立运行，避免只能下载整个归档后才能复核原 XML。三份原件沿用同一完整字节框架、SHA256、Git 身份及缺失/解析错误规则；不产生新的测试结果，也不把运行导出器的成功视为测试通过。首次 Python 执行仍以本轮统一 CI 的实际日志为准。
