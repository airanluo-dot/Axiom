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

## 首轮真实共享结果及原生后续

共享源码 497c6702ec2ed8fc04e3ecda60a2075189ab935b 的
[run 52932430677](https://github.com/airanluo-dot/Axiom/actions/runs/52932430677)
实际编译了两个助手，39/39 固定参考各自在 CLI、MCP 通过，4 个验证器控制通过。
选定 XCTest 尚未执行：测试误引用仅 macOS 可用的 MathTypesetting，编译失败；
将该排版断言移至 NativeToneTests，保留全部共享断言，不能把该轮说成单测通过。
[原始收据索引](Evidence/Tone-InitialCI.json) 与两个完整 job 日志保留此区别。

原生增量使用 [AVAudioSourceNode](https://developer.apple.com/documentation/avfaudio/avaudiosourcenode)
和 [AVAudioEngine](https://developer.apple.com/documentation/avfaudio/avaudioengine)；
不依赖网络、文件音轨或外部进程。64 个声部的控制发布用 Swift
[Synchronization.Atomic](https://developer.apple.com/documentation/synchronization/atomic)，
每个回调只尝试读取一次完整发布，不等待锁、不自旋或分配。相位和工作缓冲由单一
渲染回调拥有。音频格式为 48000 Hz、双声道非交错 Float32；系统引擎负责设备格式转换。
连续变量更新沿用正在运行的源节点。增益平滑用最长五毫秒的斜坡，共同余量归一化
保持声部相对增益并把混合峰值限制在 0.1；单声部 gain=1 的标称峰值为 0.01。
这不是声压、设备响度或听力保护的实机测量。

WorkspaceTonePlayback 只读已经返回的 typed value，不再次求值公式。每个窗口单独
保存瞬时授权，初始/重开为全局静音，播放许可不进入 Codable、自动保存或动作记录。
点击单项播放会只启用该项；全局与单项静音分别控制。正在播放的表达式报错后停止并撤销
授权，修好公式不会自行恢复。关闭窗口、切换文件或出现外部修改冲突时停止。禁用或删除
项目移除对应声部。选择超过 64 个同时声部时明确报资源错误，不丢掉多余声部假装播放完整列表。

原生测试只使用固定非音乐正弦信号，通过 Apple 的
[offline manual rendering](https://developer.apple.com/documentation/avfaudio/avaudioengine/enablemanualrenderingmode(_:format:maximumframecount:))
实际渲染，独立测量双声道、RMS、目标频率相关幅度、混合相对增益、更新和静音后的零样本。
排版断言也在该原生组。该组尚未在 macOS 编译或运行，供下一次统一 Apple Silicon /
macOS 27 / Xcode 27 验证，不另行重复整套 Mac 构建。真实扬声器、设备切换和用户手动
播放/静音交互仍需实机验收；既有音频图形探索也仍按其自身证据验收。

## 会话中的静音范围

窗口更新只允许仍然有效、上次已经启用的内容块继续发声。修改滑块仍能更新该项的频率。
播放期间新建、复制或重新启用的内容块默认静音。移除最后一个正在播放的项或将其改为普通数值会恢复全局静音。
若所有项都静音，再次明确选择全局播放会启用当前各项。单个项的播放操作只启用相应的项。
原生渲染器在声部移除时沿用原频率淡出。旧文档或旧修订的异步求值结果不会送给新的活动会话。

[控制状态与共享结果](Evidence/Cloud-ToneSessions65.json)记录 2 个新增回归方法的原始失败及修复。
原生窗口生命周期、离线渲染和设备切换须在 Apple 平台实测。
