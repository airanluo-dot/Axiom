# a69 原生文件管理：只读原件核验

本次读取 [run 52971447946](https://github.com/airanluo-dot/Axiom/actions/runs/52971447946) 的现存 [Cloud-Early-a69bcfd.zip](https://github.com/airanluo-dot/Axiom/blob/91436f020721b4501ebf97203dd367407fec47cb/Docs/Evidence/Cloud-Early-a69bcfd.zip)，没有执行新产品测试或新 CI。

ZIP 的 **138,261 字节 / SHA-256 `6721693313598a4d86fba6f5c77baa5e4efd4d60be8c968f7f30e77002157f79`** 与 GitHub 官方 artifact **18332798442** 一致，读取全部 58 个成员。实际源码是 `a69bcfdc99dcaf49ec16880004b7a2e6daa4f4a3`，指纹 `68cade03f302efd115a49a379a32b1e2ba73f1253ad02ef01f855c5744a7377c`，Build 68 / macOS 27.0.1 arm64；helpers SHA 与同次学生 UI 记录一致。

原 `native-list/tests.xml` 含 **31 条独立 XCTest**，零失败、错误、跳过，时间字段有效。内容包括 Darwin 文件协调、presenter move 通知、复制/移动的原字节和 revision、目标不覆盖、目录/符号链接/选定路径拼写、作用域与取消等。伴随的 Swift Testing XML 是零用例，不作为额外通过套件计数。

原 `FileResults.json` 中 CLI 与 MCP 分别 **36/36**；`ListingResults.json` 分别 **14/14**。逐条原结果 passed/issue 与实际执行 exitCode/stderr 均核对；所有 verificationIssues 为空，进程均 exit 0 且 stderr 为空。额外 scopedAliases、selectedRootAliases 的 CLI/MCP 控制也均通过。

真实 `document.trash` 在两个接口均返回 `trashed=true`，原源文件确实消失，系统目标是 `/Users/runner/.Trash/trash.axiom`。每次记录均保留该临时文件的原 436 字节/hash、目标 device/inode。两个独立 cleanup 都 `restored=true`，只把各自 synthetic 文件恢复至原临时目录，没有将成功恢复推断为其他文件或用户 Finder 操作已验证。详情见 [回执](Evidence/NativeFileManagementA69-Readback.json)。

该实际结果足以支持 **AGENT-012 automatedVerification=partial_pass**；本提交不修改 Coverage。旧 798 的失败原件必须保留，完整 file-management 需求仍 acceptance=pending。Finder 原生 UI、全部 358 项和实体使用验收不因这些局部结果而通过。
