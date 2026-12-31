# Tone 的共享数学值与原生播放

## 范围和依据

原覆盖项 AUDIO-001 要求 tone frequency/gain 与音频图形探索。现有 TraceTonePlayer
只负责图形坐标的短提示音，不能据此把 tone 计算、持续播放、静音和文档生命周期标为完成。
本增量沿用现有共享引擎、文档和原生应用，不增加音乐素材、外部音频服务或运行时进程。

公开功能依据是 [Desmos Tone 文档](https://help.desmos.com/hc/en-us/articles/21373904717197-Tone)
（本轮读取页面更新日期 2026-07-23）：20...20000 Hz、gain 与频率相关上限
min(10,660/frequency)、初始静音、全局和单项静音。其文字没有明确承诺超限输入的裁切行为。
Axiom 在本增量中明确采用：显式 gain 超界返回 domain_error；单参数默认
min(1,maximumGain)。不把这一选择描述成对第三方未公开边界的复刻。

## 纯计算契约

tone(frequency,gain) 返回 MathValue.tone，单参数省略 gain；列表沿用共享广播，
变量、用户函数覆盖、显式 builtin 和惰性分支使用原求值器。tone 不是实数、矩阵元
或算术替代值。解析、计算、CLI、MCP、解码文档均不创建音频设备。

先把确切有理数或实际 binary64 输入转换成 GMP Rational，再检查频率和增益定义域，
最后调用现有受检 MPFR binary64 投影。20-10^-30、20000+10^-30 和略超上限的 gain
不能因舍入落到边界而被接受。合法但低于 binary64 的非零 gain 报 resource_limit，
不改成静音。现有 5000 位合法比值保持可用。数学上的零 gain 表示静音，负零不具有
独立音频含义。

结构化字段为 frequencySource、gainSource（规范有理数字符串），frequency、gain、
maximumGain（音频可用的有限 binary64 投影）。解码重验源值，重新计算派生字段；
伪造缓存不能绕过边界。isExact 为 false，避免把音频描述说成精确标量结果。
动作保存 qualified builtin(tone,...)，后续同名用户函数不能改写已经赋值的描述。
播放授权不写入文档。

## 固定参考与证据

独立分支 codex/tone-20261231 基于 0c95514467c5926b4df7116ace1d86fc16a6c19c。
首先提交仅含验证器和 39 个固定输入的 7e074dc5e31e1b023dc884fcd1393f77586fafe1，
由 [baseline run 52931639568](https://github.com/airanluo-dot/Axiom/actions/runs/52931639568)
实际构建助手、记录请求响应。该历史提交没有产品实现、也没有 ToneTests；
不能称 XCTest 已通过。

首次验证器把现有 exact enum 的有理数对象当作字符串，静态检查发现后只修正其解码，
并添加四项验证器拒绝控制。39 个参考输入、预期和投影比较不改；旧运行完整输出会保留，
其中两个普通 exact 控制的验证器错误须与真正缺少 tone 入口区分。

现有通用接口验证器保存源码提交、源指纹、fixture/checker/助手/相邻资源校验值和原始
CLI/MCP 报文，并检查测试期间身份未变。固定 39 项每接口，不合并计数成 78 个不同输入。

编译实际助手后执行：

~~~sh
python3 script/test_tone_reference_checker.py
python3 script/test_tone_reference.py --binary-dir .build/debug --output artifacts/tone/ReferenceResults.json
swift test --parallel --filter 'ToneTests|WorkspaceToneTests'
~~~

当前源码提交前尚无新产品执行结果。后续真实收据单独补充，不用源审查代替运行。
原生 AVAudioEngine、初始静音/单项控制、关闭及错误停止、离线渲染和实机交互仍需本模块
后续代码与统一 macOS 验证；不把共享描述单独标成 AUDIO-001 验收。
原始 358 项整体范围、原生 UI 与完整 Beta 发行验收仍未完成。

## 合并后共享验证

[497c670 的 CI](https://github.com/airanluo-dot/Axiom/actions/runs/52932430677)
和本地从头构建都暴露了共享测试不应直接依赖仅在 macOS 构建的 Core Text 布局器。
共享层现在实际调用工作区、排版上下文与服务，验证同一结构化结果。原生测试
`testNativeToneLayoutHasVisibleWidthAndHeight` 继续验证原来的宽度断言，并要求高度和宽高有限。
[共享结果](Evidence/Cloud-SharedTone65.json)包含旧助手 2/39 与当前助手 39/39 两份原始记录。
纯音描述、图形坐标提示和用户主动开启听觉输出分别验收。
