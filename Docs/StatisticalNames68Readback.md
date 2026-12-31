# 统计摘要名称候选的原始 Linux 记录复核

本提交只解包并核对已有证据，不执行产品、Swift、Mac 或新 CI。

`Cloud-StatisticNames68.zip` 的实际字节数为 179,556，独立 SHA256 为 `11034677b1f9ba6382efad9a5c5182b069de2515a088e5e1f2a805689c886be8`。18 个归档成员的字节数与 SHA256 全部和原清单一致。原 ZIP 在 `Evidence/StatisticalNames68-Readback/OriginalEvidence.zip` 复用完全相同 Git blob。

原始 XML 严格解析为 94 项 XCTest 和 6 项 Swift Testing，各项身份唯一，全部无 failure/error/skipped，均有有限非负 time。两份原控制日志分别实际记录 8/8 和 11/11，通过对象是合成证据检查器，明确 `nativeUIExecuted=false`。这些结果不是真实界面通过。

## 记录属于哪个源码状态

原 `Source.json` 的 `sourceCommit` 是 `435b3e1678ec68ed646d153bb47b3f59fe19478d`，不是已提交的 a69。它同时保留 10 个修改/新增文件，指纹为 `68cade03f302efd115a49a379a32b1e2ba73f1253ad02ef01f855c5744a7377c`。

独立比较 a69 的实际变更清单、`release_gate.source_fingerprint()` 的目录规则和 `OfflineLibrary.json`，这 10 个路径正好等于 a69 的全部指纹相关变更；a69 其余更改是指纹范围以外的工程文档/证据。该路径关系支持把记录关联到 a69 提交前的统计名称候选工作区。归档没有完整源码内容清单，本次也没有把完整已提交源码集重新拼接哈希；因此不宣称已独立证明该指纹等于 clean a69，更不能转记为严格整合 3c00c60 的测试结果。

新 `nativeStatisticNameAndSelectableValueUpdateIndependently()` 方法在 `#if os(macOS)` 内，不在这两份 Linux XML 中。实际 AppKit AX 名称、值、可选文本与新学生流程仍须由真正的 Mac 运行给出结果。原 15dd 的统计失败和全部数学期望保留，完整 358 项及物理验收仍 pending。

原始 `Source.json`、两份 XML、两份控制日志和精确来源/路径对照见 [Readback.json](Evidence/StatisticalNames68-Readback/Readback.json)。
