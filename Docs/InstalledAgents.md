# 在本机使用 Axiom

应用内的 `Contents/Helpers/axiom` 和 `Contents/Helpers/axiom-mcp` 共享图形界面的数学引擎和文档格式。在 Finder 中选择 Axiom，使用「显示包内容」即可找到这两个程序。本页中的路径以应用安装在「应用程序」目录为例。

## 发现可用功能

```sh
AXIOM="/Applications/Axiom.app/Contents/Helpers/axiom"
"$AXIOM" --version
"$AXIOM" capabilities
"$AXIOM" evaluate '1/3 + 1/6'
"$AXIOM" request '{"operation":"schema","arguments":{"name":"workspace"}}'
"$AXIOM" request '{"operation":"learning.terms","arguments":{"query":"驻点"}}'
```

批量请求可使用 `axiom serve`，每行输入一个 JSON 请求，每行读取一个响应。遇到失败，读取 error 并保留原始请求。用 MCP 时，将客户端的命令设置为 `axiom-mcp` 的完整路径，参数为 `--root` 和选定工作区目录的绝对路径。通过标准输入输出初始化会话并调用 `tools/list`。

## 打开示例

```sh
AXIOM="/Applications/Axiom.app/Contents/Helpers/axiom"
"$AXIOM" --root "/Applications/Axiom.app/Contents/Resources/Examples" document.open '{"path":"ParabolaAndLine.axiom"}'
```

如需修改示例，请通过离线帮助把独立副本保存到工作区。读写操作限定在用户选定的目录，避免把生成文件保存到应用包。编辑前用 `document.open` 读取当前内容和 revision。提交时沿用文档标识并提供操作所需的预期版本。冲突时重新读取并核对差异，保留用户更改。预览导出与可编辑文档应分别保存。

## 进一步查阅

在 `Contents/Resources` 可直接阅读 [完整接口](AgentAPI.md)、[文件格式](FileFormats.md) 和 [工作区 Schema](../Schema/workspace.schema.json)。另有几何、笔画、图形序列与本地扩展的 Schema。具体操作及其输入输出以本机版本的能力清单为准。
