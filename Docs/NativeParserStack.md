# 原生部分分式回读失败与 Parser 栈修复

本记录保存真实输入、两次原生源码身份和原始产物。修复选择外部已实际通过的 `c215854b9d8c836cfa8c5af4889bb52398f31cb8` 中的 Parser 与原回归测试；严格分支的组合尚待下一次完整 CI，不发布，也不改变原 358 项最终验收状态。

## 实际失败和来源

完整 Build 70 的 [run 52980778444](https://github.com/airanluo-dot/Axiom/actions/runs/52980778444) 只留下不完整 CLI 回复摘要；原件见 [d7 保存的核验记录](https://github.com/airanluo-dot/Axiom/blob/d7c932c65e102fd31fe6627e9374e0e3180c5b26/Docs/NativeInterfacesBuild70Readback.md)，不能由摘要断言所有 20 项数学检查均失败。

后续独立诊断 [run 52986739076](https://github.com/airanluo-dot/Axiom/actions/runs/52986739076)，实际 clean 源码为 `8c0f3145bb37a741d34f03bbc6dff908b4db3605`，Build 71，源码指纹 `a6206c37ff6bfc9e5a997e2bba57535b78d058705ca289b6772e46474e34cf0b`。Darwin arm64 Debug 的 integrate、differentiate 批次均完成；evaluate 批次 CLI 只回 89/264，MCP 原批次 60/265，均退出 -10、stderr 为空。MCP 并发回复顺序不能用来定位最先失败的输入。

CLI 第一条未回复输入是 `linear-numerator-squared-quadratic/derivative/0`，来自实际积分 `(2*x+3)/(x^2+1)^2` 返回表达式，再调用实际求导，再以 `x=-2` 回读。原请求 843 字节、SHA256 `ce9c376afb07ff2794937e32b04d8b4cedc8e767b074c1e7533a7c01a4519f33`，完整字节保存在 `Evidence/NativeParserStack-c215/Before-CLI-FirstRequest.jsonl`。原单条重放也退出 -10。两个原 LLDB 日志停于 `___chkstk_darwin`、`PrattParser.prefix()` 与反复的 `expression` 调用，EXC_BAD_ACCESS code=2。这是实际解析调用栈失败的证据，不是超时猜测。

同一 clean 8c 源码的 Release 则 CLI、MCP 各 20/20、各 303 个实际业务请求通过；Debug 和 Release 成绩始终分开。

## 修复与逐段审查

仅选择以下原 Git blob，不合入外部分支的 trial 发布政策、版本、ComponentPlanner 或 GeometryDocument：

| 文件 | 原提交中的 blob |
| --- | --- |
| `Sources/AxiomMath/Parser.swift` | `1eea947efe439214701ec725163208a800890875` |
| `Tests/AxiomMathTests/ParserStackTests.swift` | `f848b4a612da1b3f77e8dc6b719b46ea9456c587` |

Parser 以显式 `Context` / `Resume` 保存等待子表达式的语法状态，消除 `expression` / `prefix` 的宿主调用栈依赖，仍保持原 256 层逻辑嵌套预算。逐段对照了优先级、幂的右结合、负号、隐式乘法、比较链、函数和方法参数、矩阵选择、开放范围、for/with、分段和限制条件、绝对值、用户函数及 builtin 保护。原 tokenizer、规范化和源位置映射没有改写；取消错误不被吞掉。没有发现静态阻断，不把审查代替运行。

四个原 ParserStackTests 保持原样：实际 512 KiB Thread 上回读真实导数；255 对括号可接受、再加一层仍按原限制拒绝；4096 个浅层列表项和 145 层函数参数；Unicode 源位置与幂优先级。两个原积分测试类共 11 方法也未改。

## 原生 after 原件核验

[run 52988233315](https://github.com/airanluo-dot/Axiom/actions/runs/52988233315/job/164063982492) 的实际 clean 源码是 c215，Build 71，源码指纹前后均 `fcfe1474b3c5bad892f284399416abddbd0bb22c5a158b0f10646359a0661206`，工作区无改动。原日志记录 xcode-27 runner、Darwin 27 arm64、Apple Swift 6.4、arm64-apple-macosx27.0.0 target。

| 实际产物 | CLI | MCP | 原始业务请求 | 结果 |
| --- | --- | --- | --- | --- |
| Debug | 20/20 | 20/20 | 各 303 | 六批完整、exit 0、无 verificationIssues |
| Release | 20/20 | 20/20 | 各 303 | 六批完整、exit 0、无 verificationIssues |
| 聚焦 XCTest | 15 唯一方法 | — | 4 ParserStack + 9 积分 + 2 二次 | 0 failure/error/skipped，时间字段均有限 |

逐条核对了原固定 20 条 fixture、真实 stdin、reply ID、原回复和回执派生结果；数学预期与原 fixture 相同。MCP 每批额外 initialize 回复不算业务请求。XML 的 Swift Testing 文件本次 0 case，不将其当额外通过项。

官方三个原 ZIP 的 bytes/SHA 和 7 个成员均独立核验；全部完整 ZIP 与原日志保存于 `Evidence/NativeParserStack-c215/`。唯一的 [Ubuntu reader 52990494230](https://github.com/airanluo-dot/Axiom/actions/runs/52990494230) 只下载、核验、导出原件，没有运行 Swift 或产品。原 receipt 的 `nativeExecuted:false` 为原检查器固定字段，保持原字节；真实平台依据原日志及进程回执单独列明。

## Linux 工作区证据边界

`Cloud-ParsingStack71.zip` 保存的 Linux 记录，其 HEAD 是 8c，Parser、ParserStackTests 和工作流明确有未提交改动；其指纹也为 fcfe，不能称作 clean c215 原生结果。原 Linux 15 方法、20/20 接口、18 个限定栈批次分别保留。对归档中 53 批共 6736 个原请求和新旧原回复逐条比对，3248 合法、3488 非法，0 差异；这是读取既有记录，没有重跑产品。

## 严格诊断和下一步

首个严格诊断提交 `8afa81fd7ce75a7e6f72168a9f76b1aefac0fa9f` 仅改诊断工具：在解码或回复完整性报错前立即保存每批 stdin/stdout/stderr/exit/timeout、请求身份、源码和二进制 hash；CLI 异常后仍独立执行 MCP。未完成协议使用 incomplete 和 null 通过数，不写成数学 0/20。原 20 fixture、数学断言和 180 秒进程预算不变。五个 synthetic 控制只验证诊断运输，不冒充数学或原生验收。

严格基线 [run 52988935905](https://github.com/airanluo-dot/Axiom/actions/runs/52988935905) 在原证据检查点保存时为 queued，后续真实终态是 workflow failure、唯一 job 164066312556 cancelled；原 API 明确 steps=[]、runner_id=0。未分配 runner，没有产品执行或数学复现成绩；终态原件另存，未重试。此次选择 Parser 后不重复触发同一 after Mac，下一严格完整候选运行原 full Swift tests、原 20/303 接口及其余全部门禁。组合源码尚未完整验证，实体 UI、全部 358 项最终验收和发布门槛仍待完成。

重现命令保留：

```sh
python3 script/build_native_math.py --check
python3 script/verify_swiftmath.py
swift build -c debug --product axiom
swift build -c debug --product axiom-mcp
python3 script/test_rational_partial_fractions_reference.py --binary-dir .build/debug --output artifacts/native-partial-fractions/ReferenceResults.json
python3 script/native_swift_test.py --parallel --filter 'ParserStackTests|RationalPartialFractionIntegrationTests|RationalPartialFractionQuadraticTests' --xunit-output artifacts/native-partial-fractions/tests.xml
```
