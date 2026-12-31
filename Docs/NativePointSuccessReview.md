# 原生学生流程成功产物：独立核对

源码 `506b355e1633a115a0a245347672065078fb8020` 的[实际Mac运行52941743467](https://github.com/airanluo-dot/Axiom/actions/runs/52941743467)通过。
根线程通过[只读任务52945302821](https://github.com/airanluo-dot/Axiom/actions/runs/52945302821)重新校验仓库原ZIP长度和SHA256，读取原JSON、XML、AX树与截图；该任务没有运行产品测试。

![原始曲线与交点截图](Evidence/NativePoint-506b355-Curves.png)

原始1项XCUITest执行通过、无跳过或预期失败。输入的两式仍是 `y=(x²−4)/2` 和 `y=x+2`，界面列出交点(-2,0)、(4,6)。系统保存重开后的文档字节相同。Canvas PNG摘要不同，不宣称像素完全一致；原始57个探针与三张实际Canvas尺寸/摘要由读取结果保留。

点流程执行鼠标拖动、方向键追踪、Option-方向键移动、两次撤销/重做和系统保存重开。保存位置约为(3.199999541,4.000000311)，原值(1,2)能够撤销恢复。这个结果保留像素投影误差，没有把预设(3,4)冒充实际坐标。

打开文档时的禁用与Undo确由系统自动保存：首次保存后无Command-S、窗口未提前关闭。磁盘观测延迟分别为12.219869秒与15.808885秒。四份原始文件字节、摘要、revision、mtime和事件时间保存在原AutosaveResults中；实际CLI/MCP读回相同。

![原始点重开截图](Evidence/NativePoint-506b355-Reopened.png)

截图和AX也暴露未完问题：追踪值已存在但AX节点仍为Disabled；鼠标坐标变为长分数；点检查器出现不适用的符号导数错误。这些不因本次自动流程通过而被隐藏。物理触控板、VoiceOver、实际听感及完整目标仍待验收。

原XML独立解析得到5项原生组件、5项音频测试通过，无跳过。61,646,484字节的格式聚合JSON现已实际解析，绑定同一源码和指纹，记录12/12交换通过。两份ZIP中的聚合字节摘要相同。

同一次只读任务还核对Build66的Linux原件：实际checkout为`d47f6f677b335a8c57b00918d9ad853a11a9e798`，与PR2头`2348378`的整个Git tree一致。XML为1286项XCTest、73项SwiftTesting、0失败/0跳过；54个真实参考脚本全过。该ZIP中的旧原生截图回放只是运输校验，不属于本次原生执行。

**完整Build66 Mac运行仍失败**：[52940573415/job163905473966](https://github.com/airanluo-dot/Axiom/actions/runs/52940573415/job/163905473966)在原点追踪断言失败，54个独立参考脚本及前面的校准断网检查通过。该源码早于506修复，不能用专项成功覆盖其失败。

[独立复核记录](Evidence/NativePoint-506b355-Reviewed.json)、[完整Build66 Mac结论](Evidence/Build66-Native-Summary.json)和[原始Mac日志](Evidence/Build66-Native-Job.log)均已保存。全部358项最终验收仍为pending。
