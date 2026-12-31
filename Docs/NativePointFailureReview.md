# 原生点追踪：原始失败与独立复核

原生源码 `92d1709695eb16faadb61fb6d9ad1d68a7c61653` 的
[52936835735](https://github.com/airanluo-dot/Axiom/actions/runs/52936835735)
实际失败在首个点坐标追踪断言。拖动、点文档保存和新增自动保存尚未执行。

[独立只读核对52943315668](https://github.com/airanluo-dot/Axiom/actions/runs/52943315668)
从仓库保留的原始ZIP读取字节，验证其长度及原产物SHA256。
它不运行产品、原生测试或合成替代截图。下载API读取任务的状态不代替这次已完成的核对。

![原始失败截图](Evidence/NativePoint-92d1709-Failure.png)

截图和原AX树都已读取：窗口显示真实点及“交互点 (1, 2)”。
但 `workspace.plot2d.canvas` 是只有label、没有坐标value的AX Other节点。
因此原始“交互点，x 等于 1，y 等于 2”断言失败；当前证据不支持把它归因于数学错误或hover渲染时序。

原source/appearance XML确有3项执行并通过；原音频XML确有5项执行并通过，
另一个空的SwiftTesting音频XML不计作测试。原学生曲线和独立窗口分段已完成，
但整体XCUITest仍是1项执行、1项失败。原文件的两helper只读回读通过，不能替代失败的界面验收。

原生PNG/PDF原ZIP也通过了独立整包SHA256校验，其聚合JSON为61,646,484字节，
本次读取器按已设的8MiB单文件预算保留而未解析。
原source job明确报告12/12交换通过；现有
[Cloud-NativeRun-92d1709.json](Evidence/Cloud-NativeRun-92d1709.json)
另记录18项真实检查器结果。本文件不把未解析的聚合内容声称为独立逐项复核。

并行修复 `506b355e` 用AppKit提供实际坐标AXValue及最新文档动作，
并明确将键盘焦点送到原Canvas；原严格断言保留。
[对应原生复验52941743467](https://github.com/airanluo-dot/Axiom/actions/runs/52941743467)
现已实际成功：学生UI驱动返回 passed=true、uiTestExecution=passed、verificationIssues=[]；
5项原生组件测试、5项音频测试进度及12/12格式交换检查通过。
[506b355收据](Evidence/NativePoint-506b355-Completion.json)及完整日志保留；
详细产物尚须独立解析，物理Mac验收仍待完成。

[完整解析复核记录](Evidence/NativePoint-92d1709-Reviewed.json)、
[原AX树](Evidence/NativePoint-92d1709-Failure-AX.txt)和
[原事件日志](Evidence/NativePoint-92d1709-XCUITest.log)与原ZIP同时保留。
该JSON是对已校验原件的解析说明，并未冒充原序列化字节。
