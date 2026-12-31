# 发布检查与版本历史

## 0.1.0 Beta 1 完整验收要求

本次用户指令要求原始 358 项完整目标、原生测试和实体 Apple Silicon Mac 验收全部通过，
才可发布 `v0.1.0-beta.1` 的真实安装包、校验值、标签与准确发行说明。首次 Beta 没有试用豁免。
仓库并行记录曾把逐项与实体 Mac 验收改为可选；该记录不构成本次用户授权，相关绕过已撤销。
所有未通过项目继续保留，不能通过降低范围或更换 Beta 序号绕开。

`python3 script/release_gate.py --policy` 保留兼容接口，只返回 `full-acceptance`。
该查询不执行验收，也不证明可发布。实际门禁逐项验证原始需求、当前源码对应的附件与摘要，
以及原生构建、数学、接口、实体 Mac、辅助功能、性能、快捷指令发现和离线八类验收。

发布作业保留 main/源码身份校验、依赖缓存、实际安装包与签名检查、打包学生文档往返、
受控断网下的助手和识别验证及失败原件。全部原生/参考/UI 检查必须执行并通过。
只有完整门禁通过后才允许创建发行版，之后再核对不带凭据的公开下载。

## 发布前实际读取

发布工作流在发布之前获取 Git 标签和 GitHub Release 的完整分页快照。校验器通过 `git show <tag>:Sources/AxiomVersion/Resources/Version.json` 读取每个已发布版本的实际构建号，不从名称猜测构建号。

- 目标标签或同名 Release 已存在时拒绝重用；同名草稿也不能由该自动流程覆盖。
- Beta/Stable 标签必须与 GitHub prerelease 标志、标签内唯一版本源一致。
- 当前构建号必须大于所有已发布版本的构建号。
- 同一版本 Beta 按数字连续递增；新版本从 Beta 1 开始。该版本已发布 Stable 时，不能再发布同版 Beta。
- Beta 说明比较此前最近发布的 Beta；Stable 说明比较此前最近发布的 Stable。以 published_at 选择，同一时刻按数值版本排序。没有前一同渠道版本时记录初始基线。
- 缺失标签、缺失唯一版本源、混淆渠道、重复历史或无时区的发布时间均保持失败，不能替代成默认成功。

发行说明中的比较基线用唯一隐藏标记声明，例如：

```markdown
<!-- axiom-previous-release: initial -->
```

后续 Beta 使用真实前一 Beta 标签，后续 Stable 使用真实前一 Stable 标签。此标记只核验比较对象，说明正文仍必须准确描述已完成的功能和变化。发布检查拒绝 `UNRELEASED` 草稿，并核对源指纹、安装包字节和签名披露。

## 独立验证

```sh
python3 script/test_release_history.py
python3 script/test_coverage_gate.py
```

规则测试包含明确的合成发布记录及一个临时 Git 仓库，覆盖 Beta 2/10/11、新版本归 1、Stable 和 Beta 的不同说明基线、不可覆盖、构建号递增、源版本不一致和实际标签读取。这些测试不发布软件，也不代表任意功能、签名或实机已经验收。

只读查看实际历史：

```sh
python3 script/release_history.py --capture-from airanluo-dot/Axiom --releases artifacts/release-history.json
```

历史检查单独执行时不代表已可发布。准备好安装包和相应的核验记录后，运行以下命令。

```sh
python3 script/release_gate.py --release-history artifacts/release-history.json
```

完整验收与发行物检查全部通过时，`ReleaseHistoryValidation.json` 才能记录
`releaseGatePassed=true`、`policy=full-acceptance`、`fullReleaseGatePassed=true`
及 `featureAndPhysicalAcceptanceRequired=true`。版本历史测试本身不产生这份验收。
发布前仍须再次防止标签或 Release 冲突。

## 本次合并后的检查

Linux 上的 GitHub CLI 2.46.0 无法识别旧命令的 `--slurp` 选项。当前脚本直接读取 [GitHub CLI 分页响应](https://cli.github.com/manual/gh_api)的每一页，要求进程成功且流中至少有一页完整的 JSON 数组。没有发布记录时 API 仍应返回一个空数组。没有任何响应、截断的第二页、非数组或尾部多余内容都会导致检查失败。

[SemVer 2.0.0](https://semver.org/spec/v2.0.0.html) 的优先级比较和产品更新渠道各自独立。版本解析器可以识别一般的预发行标识，Axiom 的 Beta 更新渠道只推荐更新的正式版和编号为正整数的 `beta.N`，Stable 渠道只推荐更新的正式版。两者都核对 GitHub 的预发行标记。历史构建和当前构建共用一份显式元数据校验，优化模式也会拒绝非法值。版本源只在 `Sources/AxiomVersion/Resources/Version.json`。

## 发行物核验

在授权的 Apple Silicon Mac 上按原说明准备原始模型与依赖，再依次执行以下两条命令。

```sh
./script/make_distribution.sh
python3 script/verify_distribution.py
```

`BuildManifest.json` 记录源提交、源指纹、版本、构建、架构、实际签名类型、已验证票据状态、
原生数学依赖、模型和整个应用文件树的摘要。`SHA256SUMS.txt` 只列出当前版本的 ARM64
DMG 和 ZIP。脚本只读挂载 DMG，检查安装快捷方式并卸载，在另一目录用 ditto 解开
ZIP。它对原始应用和两份解包应用逐一比对所有文件、执行位、符号链接、Info.plist、架构、
深度签名校验、票据、离线资料以及实际 CLI、MCP 版本。结果位于
`artifacts/distribution/Inspection.json`。工作流只上传检查记录与元数据。

签名类型如实记录为 `ad-hoc`、`developer-id` 或 `other-verified-signature`。只有本机
stapler 校验成功才写 `validated-staple`。其余情况写 `no-verified-staple`，不能据此推断服务端
曾拒绝公证。发布说明须包括规范标题、清单中的签名和票据状态，以及同渠道比较标记。
CHANGELOG 也须列出该版本的规范标题。最终验收材料要求见 [Acceptance.md](Acceptance.md)。

在普通 Python 与优化模式下都可执行 `python3 script/test_distribution.py` 的临时字节和
元数据控制。它们不启动签名、不提交公证、不创建版本，也不能证明安装包可用。
现有发布工作流限定在原仓库的 main。所有门禁通过后才会选择两个规范文件名、清单和
校验表。发布后 `verify_published_release.py` 检查标签指向、说明、预发行标记和精确资产清单，
再用不带凭据的 HTTPS 请求读取四份公开文件并核对字节。若下载或校验失败应保留失败记录，
不得覆盖既有标签或替换其资产。

## 原生应用图标

`Sources/AxiomApp/AppIcon.icon` 包含三个原创 SVG 图层。抛物线与割线构成 A，
圆点位于它们的右侧交点。按照 [Apple 图标设计指南](https://developer.apple.com/design/human-interface-guidelines/app-icons)
和 [Icon Composer 的 Xcode 接入说明](https://developer.apple.com/documentation/xcode/creating-your-app-icon-using-icon-composer)，
图层保留矢量轮廓，由系统绘制材质、遮罩和外观变化。两个 Xcode 构建配置选择同一资源。
SwiftPM 命令行测试目标不打包这个应用专用资源。

`python3 script/app_icon.py` 检查源文件和项目引用。Mac 上的 `verify_distribution.py`
读取三份应用的图标标识并比较编译产物，在 `artifacts/distribution/` 保存系统从应用读取的
`AppIcon-32.png` 和 `AppIcon-256.png`。人工检查可辨识度时使用这两份图片与实际 Dock 截图。
