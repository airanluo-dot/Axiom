# 发布历史与说明基线检查

本模块只使用既有唯一版本源 `Sources/AxiomVersion/Resources/Version.json`。不更改版本，不创建标签、Release 或安装包，不将规则测试当作真实发布验收。

## 发布前实际读取

发布工作流在完整验收门禁之前获取 Git 标签和 GitHub Release 的完整分页快照。校验器通过 `git show <tag>:Sources/AxiomVersion/Resources/Version.json` 读取每个已发布版本的实际构建号，不从名称猜测构建号。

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

后续 Beta 使用真实前一 Beta 标签，后续 Stable 使用真实前一 Stable 标签。此标记只核验比较对象，说明正文仍必须准确描述已完成的功能和变化。`UNRELEASED` 草稿、全部 358 项要求、源指纹、原生/实机证据及安装包字节校验继续由原来的完整门禁约束。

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

该命令会明确输出 `fullReleaseGatePassed: false`。只有完整验收材料齐全后才执行：

```sh
python3 script/release_gate.py --release-history artifacts/release-history.json
```

发布工作流保留最后的标签和 Release 冲突检查，并在门禁之后才调用既有的实际资产发布步骤。首次目标仍为 `v0.1.0-beta.1`，本次没有新增发布对象。

## 本次合并后的检查

Linux 上的 GitHub CLI 2.46.0 无法识别旧命令的 `--slurp` 选项。当前脚本直接读取 [GitHub CLI 分页响应](https://cli.github.com/manual/gh_api)的每一页，要求进程成功且流中至少有一页完整的 JSON 数组。没有发布记录时 API 仍应返回一个空数组。没有任何响应、截断的第二页、非数组或尾部多余内容都会导致检查失败。

[SemVer 2.0.0](https://semver.org/spec/v2.0.0.html) 的优先级比较和产品更新渠道各自独立。版本解析器可以识别一般的预发行标识，Axiom 的 Beta 更新渠道只推荐更新的正式版和编号为正整数的 `beta.N`，Stable 渠道只推荐更新的正式版。两者都核对 GitHub 的预发行标记。历史构建和当前构建共用一份显式元数据校验，优化模式也会拒绝非法值。版本源只在 `Sources/AxiomVersion/Resources/Version.json`。
