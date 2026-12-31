# Axiom 0.1.0 Beta 1 · 正式预发行记录

[GitHub 发行页](https://github.com/airanluo-dot/Axiom/releases/tag/v0.1.0-beta.1)已于 2026-12-31 18:15:55 UTC 公开。
适用于 Apple Silicon 和 macOS 27。内部构建号 79。
[源码](https://github.com/airanluo-dot/Axiom/commit/8b0f7b661115c3edeaa414a35258e39d5206b66d)与标签 `v0.1.0-beta.1` 完全一致。
此版本使用 ad-hoc 本地签名，没有 Developer ID 签名和已验证的随包公证票据。
首次启动可能被系统拦截，参见 [Apple 的安全说明](https://support.apple.com/zh-cn/102445)。

## 安装文件

[下载 DMG](https://github.com/airanluo-dot/Axiom/releases/download/v0.1.0-beta.1/Axiom-0.1.0-beta.1-macos-arm64.dmg) · [下载 ZIP](https://github.com/airanluo-dot/Axiom/releases/download/v0.1.0-beta.1/Axiom-0.1.0-beta.1-macos-arm64.zip) · [校验清单](https://github.com/airanluo-dot/Axiom/releases/download/v0.1.0-beta.1/SHA256SUMS.txt) · [构建清单](https://github.com/airanluo-dot/Axiom/releases/download/v0.1.0-beta.1/BuildManifest.json)

```text
d811c7a6f5e6c2908451c9dc95c2f3ad08cd6e89097cf8a8946dcaf8374dc604  Axiom-0.1.0-beta.1-macos-arm64.dmg
ccc91fa882821ac44559900ff0f6a4a3397ee82f6d8c053d1241e20e5249067d  Axiom-0.1.0-beta.1-macos-arm64.zip
```

选择一种格式即可。下载后在所在文件夹执行 `shasum -a 256 文件名`，逐字核对摘要。
[原始发行记录](PublishedMetadata.json)保留了四个公开下载地址、字节数、GitHub 摘要及预发行状态。

## 核对方法

- [发布工作流](https://github.com/airanluo-dot/Axiom/actions/runs/53012295730)在 arm64 macOS 上生成两种格式，
  以只读方式挂载 DMG，解压 ZIP，验证代码签名、应用树、文档角色和随附程序。
  [原始回执](ReleaseChecks.zip)与[复核结果](CheckedRelease.json)记录了同源学生文档互读、
  禁止网络访问条件下移动后的每端 560 项数学参考、6 个图片样本的双接口调用和手写纠错。
  样本只能说明这些输入的结果。没有对任意手写或通用 OCR 作准确率保证。
- 发布作业匿名下载四个文件。随后又在独立 Linux 环境执行
  [公开下载检查](PublicReadback79.py)，与发行端的字节数和 SHA256 比对，
  检查 DMG 尾部结构、ZIP 内全部 134 个应用条目、应用及两个辅助程序的 arm64 Mach-O 头。
  [下载复核](PublicReadback.json)和[构建清单](BuildManifest.json)记录相同应用树。
- [资源核对](PublicResources.json)直接从公开 ZIP 读取 40 个离线文件、14 个模型资源和
  3 个动态库。使用发布源码构建的 Linux CLI 和 MCP 另外读取实际打包的
  `Examples/ParabolaAndLine.axiom`，每条曲线的 65 个采样点均与独立公式一致，
  两个交点均为 `(-2, 0)` 和 `(4, 6)`，原文件未变化。原始请求和响应见
  [ExampleReadback.zip](ExampleReadback.zip)。
- [公共更新列表](Feed.json)与 ZIP 内的 [Version.json](ZipVersion.json)
  交给实际 Swift `UpdateSelector`。检查旧版本、当前版本和更高版本三类比较输入，
  [渠道结果](ChannelReadback.json)确认正式渠道排除此 Beta，Beta 渠道向旧版本提供更新，
  不重复推荐也不降级。发布后的只读检查[拒绝再次使用当前版本](PostPublicationGuard.log)。
- 两份独立复核脚本运行时的当前工作目录是干净的发行标签检出目录。
  下载脚本接收提交 SHA 和输出目录，资源脚本接收同一输出目录和已构建的 helper 目录。
  Python 仅供开发验证使用。原始工作流归档与各复核文件的摘要见 [Readback.json](Readback.json)。

[后续界面及验收记录](../../DevelopmentProgress.md)包含两次实际 Mac 学生文档和 Finder 通过的记录。
统计图检查器底边在测试屏幕上超出可用区域 3 点，两次综合作业均未完全通过。
发布试用版不会把 358 项功能标记为已验收，也没有代替实体 Mac 人工体验检查。
