# Axiom Windows x64 Build 85 publication

2027-01-02 17:39（北京时间），[Windows 预发行](https://github.com/airanluo-dot/Axiom/releases/tag/windows-v0.1.0-beta.1)
公开及完整匿名下载校验完成。发行 ID `507451077`，`draft=false`、`prerelease=true`；发布命令使用 `latest=false`。

## 安装包与身份

- [Axiom-0.1.0-beta.1-Windows-x64-85.msi](https://github.com/airanluo-dot/Axiom/releases/download/windows-v0.1.0-beta.1/Axiom-0.1.0-beta.1-Windows-x64-85.msi)，801,030,144 字节。
- MSI SHA256：`768ef21278a80015aa8ae0ad68ecbdea12eb70043b9cb55df68096da7694a140`。
- Windows 标签 `windows-v0.1.0-beta.1` 指向实际测试提交 `10c6e06f08e0a13b44e702c32a72dfeb7b549093`，tree `6fbb1cb2efbc8173f79afe0e4de8898d651a2825`。
- 发布控制提交 `597685137f7df0b6db584b4cf961e635d350fb30`；[真实发布运行](https://github.com/airanluo-dot/Axiom/actions/runs/53279396562)成功。
- 发布时直接复制已验证的 MSI，没有重建或修改程序字节。
- [安装说明](https://github.com/airanluo-dot/Axiom/releases/download/windows-v0.1.0-beta.1/Axiom-Windows-Installation.md)、[全部摘要](https://github.com/airanluo-dot/Axiom/releases/download/windows-v0.1.0-beta.1/SHA256SUMS.txt)、[构建清单](https://github.com/airanluo-dot/Axiom/releases/download/windows-v0.1.0-beta.1/BuildManifest.json)。

## 实际验证范围

原生 x64 使用 Windows Server 2025 Datacenter 10.0.26100 的 GitHub 托管运行器。
实际 MSI 安装、426 个包内文件身份、原生窗口、数学回归、PNG/多页 PDF、识别确认、编辑保存重开及卸载通过。
安装后的窗口、会话、识别和导出在三条安装程序路径的出站阻断规则下通过；临时中文目录的 CLI/MCP 重定位检查另记，
不把路径规则等同于整机断网，也不把云端运行器等同于用户雷蛇实机。

已发布 Mac Build 79 在 macOS 27.0.1 arm64 的真实 CLI/MCP 中读写 10 份 Windows 文档，再由同一 MSI
安装后的原生 Windows x64 读写这 10 份 Mac 返回原件。原始笔迹 `2/3`、明确改为 `2/4` 的校正、精确 `1/2`
和证据附件经过整个往返仍保留。此项不是 Mac GUI 验收。

Build 84 的一次约 200 秒 review 挂起仍未复现、根因未确认。补实验保留原八步函数、继承 PATH、
不消费 stderr 和原 200 秒保护，两次约 6.925 / 5.961 秒成功；当前对照约 5.856 秒，均退出 0、stderr 为零。
不以随后成功或模拟满管道倒推历史根因。完整原始请求、响应、指标与历史失败日志保留。

Windows 11 Arm 的同一 x64 MSI 后台计算、识别、导出、安装与卸载已有通过记录，窗口和 Mac 回程尚未完成验证。
初次隐私页遮挡窗口；补查先遇到 PowerShell 类型别名问题，修正后取得真实系统页，但其 UIA 不暴露可操作控件，
截图摘要命令也不可用。全部真实失败另存，不发布这些系统页为产品截图，不让 Arm 单独阻止已验证的 x64 发行。

MSI 与 `Axiom.exe` 的 Authenticode 均为 `NotSigned`。尚无用户雷蛇的实体设备结果；识别速度、触控笔、摄像头、
高 DPI、输入法和辅助功能的全面设备测试不从本次发行推断。PDF 为逐页无损位图。

## 公开下载与原始回执

[PublicDownloads.json](PublicDownloads.json)记录 12 个公开附件、合计 1,000,873,429 字节，均通过无令牌、无 cookie
的普通公开链接下载到 EOF 后重新计算完整 SHA256。MSI 的实际下载约 19.338 秒；这不是用户网络速度承诺。
[IndependentVerification.json](IndependentVerification.json)逐项对比下载、准备资产和公开元数据。
[ReceiptFiles.json](ReceiptFiles.json)记录本目录原始 JSON 回执的字节身份。

[完整发行证据 ZIP](https://github.com/airanluo-dot/Axiom/releases/download/windows-v0.1.0-beta.1/Axiom-Windows-Evidence.zip)
保留原 x64、Mac、Arm、原版 review 补实验、真实 Mac 回程、两次 Arm 补查、四份诊断记录及 Build 84/85 历史失败完整日志。
6 张单独提供的产品 PNG 均来自成功的原生 x64 安装版。

首次发布控制运行 `53279122776` 在保存含 ANSI 的原 job 日志时停止，未进行标签/发行写入。
`First-*` 回执保留其失败及当时远端不存在 Windows 标签和发行的确认。修复只作用于将原日志写入专用文件的 CLI 参数。

## Mac 与接续

[MacReleaseBefore.json](MacReleaseBefore.json) 与 [MacReleaseAfter.json](MacReleaseAfter.json) 完全一致：
原 Mac 标签 `v0.1.0-beta.1`、提交 `8b0f7b661115c3edeaa414a35258e39d5206b66d` 和四个已发布资产均未变化。
本聊天未修改、推送或合并误发任务中的 Mac PR #9，留下的隔离工作树保持干净。

继续工作请读取 [Windows/Docs/Progress.md](../../Progress.md)。不要重复发布、覆盖本标签/附件、重建同名 MSI，
也不要把 Arm 的环境失败或尚未证实的历史超时根因写成已解决。
