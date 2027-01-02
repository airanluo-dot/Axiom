# Axiom · Windows 11 x64 接续

基线是同一仓库的 [main 4c5e0af](https://github.com/airanluo-dot/Axiom/commit/4c5e0af50eed439592ee0cb5a8891155c7195f30)。
[Build 79](../../Docs/Evidence/Release-0.1.0-beta.1/README.md) 为已发布的 Mac 预发行。
[Build 82](../../Docs/Evidence/MacWindow82/Integrated/README.md) 为已验证的 Mac 源码，含后续画布与检查器修复。
Windows 仅使用现有仓库分支 `codex/windows-11-x64-20270101`，不改写 Mac 标签和安装文件。

## 当前开发：Build 86 原生 x64 回归与安装通过，未发布

[`f6ac730`](https://github.com/airanluo-dot/Axiom/commit/f6ac730cc0ed1905b5ed4cccadd1e5118930a4e4) 的
[第五轮原生 x64 作业](https://github.com/airanluo-dot/Axiom/actions/runs/53295013882/job/165047733725)已全部通过。
源码继续保留在 `codex/windows-11-x64-20270101`；当前仅交付
[Actions 测试包及安装说明](Build86-TestPackage.md)，不创建发行版、标签或合并。
完整前后对照、真实截图及未验证边界见 [Reliability86](Evidence/Reliability86/README.md)。
Mac / Arm 后续作业的状态与 x64 主作业分别记录，不用其他架构代替 x64 实测。

## 已发布基线：Windows x64 Build 85

[Windows 发行页](https://github.com/airanluo-dot/Axiom/releases/tag/windows-v0.1.0-beta.1)与
[原始发布/下载回执](Evidence/Release-Build85/README.md)已就绪。安装包 801,030,144 字节，
SHA256 `768ef21278a80015aa8ae0ad68ecbdea12eb70043b9cb55df68096da7694a140`。
2027-01-02 17:39（北京时间）完成全部 12 个附件的匿名完整下载核验。
x64 安装、窗口、数学/识别/导出、卸载和 Mac 十文档往返通过；Arm 窗口与历史 Build 84 挂起仍按下文边界保留。
该 MSI 与安装版主程序均未签名，未声称雷蛇实机测试。

## 原生技术决策

- 共享 Swift 的 AxiomMath、AxiomNumerics、AxiomPlot、AxiomGeometry、AxiomDocument、AxiomAutomation 及 CLI 和 MCP。
  在 Windows 上用 MSVC ABI 的 Swift 工具链，GMP、MPFR、FLINT 和静态 SymEngine 通过同一套 C 接口导出。
  Windows 的写锁使用 CreateFileW 和 LockFileEx，保留修订冲突检查。
- [Swift 6.4.4](https://www.swift.org/install/windows/)、
  [Windows App SDK 2.7.2](https://www.nuget.org/packages/Microsoft.WindowsAppSDK/2.7.2)
  在开始时按稳定渠道核对。工具链与原生数值包的来源、版本及摘要见
  [Native.lock.json](../Build/Native.lock.json) 和已有的 [数学锁文件](../../ThirdParty/native-math.lock.json)。
- 按 [Windows 设计指南](https://learn.microsoft.com/en-us/windows/apps/design/)、
  [材质说明](https://learn.microsoft.com/en-us/windows/apps/design/signature-experiences/materials)、
  [原生标题栏示例](https://learn.microsoft.com/en-us/windows/apps/develop/ui/controls/title-bar)
  和 [WinUI 3 Gallery](https://github.com/microsoft/WinUI-Gallery) 设计专用的 C++/WinRT 和 XAML 界面。
  Mica 放在窗口底层，原生菜单和临时浮层使用系统材质。公式、读数和绘图区域优先保证对比度。

## 首次移植检查

先在真实 Windows x64 作业上探测宿主、Swift 共享模块编译、原生库链接和 64 位整数边界。
在 Linux 检查了 SwiftPM 清单、锁定包摘要、DLL 导入关系和 CI YAML。此处不声称 Windows 编译或界面已通过。
运行入口为 `.github/workflows/windows.yml`。查看各作业的 `Axiom-win-*-<SHA>` 原件。

## Windows 端首次真实执行

[运行 53054278817](https://github.com/airanluo-dot/Axiom/actions/runs/53054278817) 对应
`0dbab3662afd30aa0746b6a253e365c5bf1b0d0a`。
[宿主](Evidence/Port1/host.json)是带交互式桌面的 Windows Server 2025 x64，系统版本 10.0.26100，
Visual Studio 18.13.12503.80，屏幕 1024 × 768。没有声称在用户的 Windows 11 笔记本上运行。

- Windows 原生桥接已构建，实际加载 50 个 C ABI 符号并完成 4 个有符号整数边界往返，见
  [真实 DLL 摘要与符号](Evidence/Port1/math.json)及[原始构建记录](Evidence/Port1/native.zip)。
- Swift 6.4.4 实际编译 AxiomAutomation 及其依赖，首次链接时由于两个作业为不同运行器，
  找不到 `AxiomNative.lib`。[原始编译与链接记录](Evidence/Port1/swift.zip)已保留。
  已合并构建目录并显式传递导入库路径。下一次重跑两种程序，复核文件移动后的 DLL 和 Mac 文档。
- 共享 Linux 上 1,628 项 XCTest、75 项 Swift Testing 通过，首次 Windows 程序冒烟脚本也用 Linux 版本独立检查。
  不把此结果作为 Windows 运行成绩。

## 盘符路径和联接点

[第二次运行](https://github.com/airanluo-dot/Axiom/actions/runs/53055222208) 对应
5489124f。两个程序链接、复制到中文路径后从精简 PATH 启动，版本和 CLI、MCP 计算都通过。
文档被 POSIX 路径判断误拒，测试日志也遇到 CP1252 输出错误，见[原始检查](Evidence/Port1/relocation.zip)。
改用 Win32 规范路径和文件句柄解析现存父目录，检查绝对和相对路径、同名目录前缀、上层目录、联接点、流名和设备路径。
用 UTF-8 保留所有后续失败。下一步复查五份 Mac 保存的文档及 Windows 保存结果。

## Windows 路径修复通过，接通桌面会话

[运行 53055971548](https://github.com/airanluo-dot/Axiom/actions/runs/53055971548) 对应
[bd4a1b7](https://github.com/airanluo-dot/Axiom/commit/bd4a1b7a98159ac2de1debcfc379ef0d31c3c01b)。
[Windows 原始记录](Evidence/Port1/paths-verified.zip) 中 EngineResults.json 记录 CLI、MCP 从新路径运行。
5 份 Mac UI 保存的文件原件不变，曲线、交点、双方另存和对端打开均通过。两个接口均拒绝父目录、同前缀相邻目录、
目录联接逃逸、流名和设备路径。此轮为 Windows Debug 共享引擎验证。

Build 83 的窗口通过私有 stdin/stdout 启动同包的 bin/axiom.exe studio。每个窗口独立一个进程，
数学、图形采样、自动交点、几何依赖、相机、滑块、计时器、撤销和带版本冲突检查的文件保存都由原 Swift 模块完成。
视角变化复用已有网格，修改定义和范围时重新采样。原件、附件、精确值和样式由共享文档保存，界面只传递编辑意图。
新窗口会话已在 Linux Debug 通过 50 次往返，涵盖外部并发修改、表格、点拖动、动态圆和三维曲面相机。
运行 python3 Windows/Tests/studio.py --bin .build/debug --out .windows/reports 可重现。
下一次在 Windows Release 产物上重复，再验证原生窗口与此通道的交互。

## Release 引擎与首次窗口编译

[Windows x64 Release 53056772552](https://github.com/airanluo-dot/Axiom/actions/runs/53056772552)
对应 [9ff20dd](https://github.com/airanluo-dot/Axiom/commit/9ff20dd41f32c1fc04f7b748a75942d699703501)。
[原件](Evidence/Port1/studio83.zip) 中 EngineResults、StudioResults 的 passed 都为 true。
StudioResults 记录 50 次请求，包括预期被拒的操作。三维曲面生成 1331.70 ms，相机旋转 8.14 ms，
保存 13.62 ms。这些数据来自一轮 Windows 运行器上的进程通道，不含渲染，不能作为用户电脑的性能承诺。

Windows/Desktop 在 Visual Studio MSBuild 下编译 WinUI 3 C++/WinRT 项目，Windows App SDK 以
[自包含](https://learn.microsoft.com/en-us/windows/apps/package-and-deploy/self-contained-deploy/deploy-self-contained-apps)
方式部署。Windows/Build/Desktop.ps1 校验依赖和 PE 版本，Assemble.ps1 将两个 Swift 工具放入 bin，
Windows/Tests/Window.ps1 从真实桌面捕获窗口。初次窗口提交前仅验证了 XAML、项目 XML、CI 定义和
Windows/Examples/prepare.py 生成的 5 份可编辑示例。窗口是否通过以对应 Windows 构建、截图和操作为准。

[首次 MSBuild](https://github.com/airanluo-dot/Axiom/actions/runs/53058423169) 已实际生成 XAML 和 C++/WinRT 头文件。
编译在 DirectWrite 工厂的 COM 输出指针和 XAML 控件访问器的 const 限定处失败，未启动窗口。
保留本次 NuGet 解析出的直接与间接依赖、内容摘要及锁定模式。修正这两处和 GetCurrentTime 宏冲突。
公式预览和行内排版读取 Swift 返回的 AST，以 DirectWrite 和 Direct2D 绘制根号、分数、上下标、矩阵和分段结构。
源文本在可编辑的 TextBox 中保留，图像的辅助功能名称也包含原公式。

[第二次 MSBuild](https://github.com/airanluo-dot/Axiom/actions/runs/53058705362) 已消除上一轮错误，
发现 Windows SDK 的 small 宏与脚本字号函数重名，以及滑块发送者的静态类型为 IInspectable。
已将字号函数改名，滑块取值改用 RangeBaseValueChangedEventArgs.NewValue。
新增单用户 x64 MSI 构建和一次性 Windows 运行器的安装、逐文件摘要、启动、读写、卸载检查。
安装路径为当前账户的 LocalAppData\Programs\Axiom，使用开始菜单和 .axiom 的打开方式列表，不强制更换默认应用。
待实际 MSI 和窗口作业出结果。

## 首次桌面启动与关闭缺陷

[eebb3e1 的真实 Windows 运行](https://github.com/airanluo-dot/Axiom/actions/runs/53059072680) 成功编译
[WinUI x64 程序](Evidence/Window83/desktop.json)、构建 MSI，安装到当前用户，并核对
[367 份文件、快捷方式、打开方式与卸载](Evidence/Window83/installation.json)。
安装前和安装后均返回两条曲线和两个正确交点，随后关闭超时，整体检查失败。记录里的 launched 只有正常退出后才写 true。
[窗口记录](Evidence/Window83/window.log) 显示没有人工输入却执行了 preview，标题也有未保存标记。
TextChanged 延迟到属性设置返回后触发。改为比较控件的实际输入及类型与最后一次展示的源文本。
下一轮直接检查正常退出，额外通过系统键盘切换深色和缩小原窗口，采集 DWM 可见窗口边界内的真实屏幕内容。

更正提交边界：44ae6bc 仅记录前一轮失败证据，写入脚本语法错误导致代码与证据分开提交。
实际改动在紧随其后的代码提交。仅 Windows/Docs 的记录变化不再触发桌面构建。

[032843d 的编译记录](https://github.com/airanluo-dot/Axiom/actions/runs/53059895908) 发现新增配色快捷键使用了
不存在的 VirtualKeyModifiers::Alt。改用 Ctrl+Shift+D 切换深色、Ctrl+Shift+L 切换浅色，同步键盘实测。

## Windows x64 安装后窗口首次通过

[运行 53060223841](https://github.com/airanluo-dot/Axiom/actions/runs/53060223841) 对应
[3320f9a](https://github.com/airanluo-dot/Axiom/commit/3320f9acdb3993c42876a34e94dd53b29eaa5413)。
[程序安装和卸载记录](Evidence/Window83/Verified/installation.json) 显示已验证 367 个文件，安装前后正常启动和退出。
[窗口记录](Evidence/Window83/Verified/window.log) 显示未产生编辑、未保存或待处理标记。实际截图见
[浅色](Evidence/Window83/Verified/Intersections.png)、[深色](Evidence/Window83/Verified/Dark.png)、
[窄窗口](Evidence/Window83/Verified/Narrow.png)。已确认窄窗口表达式仅部分可见，深色标题按钮仍需提高对比度。
此 MSI 为未公开的开发检查，未含下列识别模型。用户的雷蛇灵刃、物理触控笔和多显示器尚未实测。

## 本地数学识别

Windows 采用 [PaddlePaddle 的 PP-FormulaNet_plus-L](https://huggingface.co/PaddlePaddle/PP-FormulaNet_plus-L)
和 [m92 的 ONNX 导出](https://huggingface.co/m92/pp-formulanet-plus-l-onnx/tree/cc13d801744c827713cd8c1aa8d5b2ff5d57e1e1)，
用 [ONNX Runtime 原生 C++](https://onnxruntime.ai/docs/get-started/with-cpp.html) 在本机 CPU 推理。
来源、版本、许可证及校验值见 [Vision.lock.json](../Build/Vision.lock.json)。
由词表按 id 生成的 50,000 个原始词元与 Mac 版 SHA256 完全相同。推理前检查实际加载的字节。
Windows WIC 处理原图，Direct2D 栅格化真实笔迹。原始样本、笔迹标识、推理终止原因、候选和模型来源分开保存。
普通图片文字由 Windows.Media.Ocr 处理，受系统已安装语言包限制。识别输出须由用户检查后再录入。

本地用 g++ 编译 Windows/Vision/Model.cpp，在 Linux ONNX Runtime 1.32.0 上重放历史原生预处理的六个输入。
[实际模型输出](Evidence/Window83/ModelReference-Linux.json) 中四个单公式与 Mac 存档的原始 LaTeX 相同。
共享识别筛选测试通过 14 项 XCTest 和 46 项 Swift Testing，桌面会话另测 50 次请求。
Windows 原图、手写和安装后验证以新作业为准，命令见 Windows/Tests/recognition.py。

## 书写区和实窗交互

- 从 Windows 指针事件保留每笔的 ID、点、时间与压力。可单独导出原始笔迹。WIC 图片预览、拖放和本地识别共用同一通道。
  用户检查后，校正内容作为可编辑行写入，原始结构化结果及校正保存在该行的标准 DocumentAsset。
  旧的观察 ID、未确认的结果、未修改的多区域或截断结果不能静默写入。
- 根据第一次实拍调整深色标题按钮。在 530 到 799 DIP 宽度下，下方列表和输入改为并排，更窄时提供显式切换。
- Windows/Tests/Interaction.ps1 在一次性 Windows 账号通过 UI Automation 修改第一行、检查交点、保存、撤销重做、
  重开和恢复原式，还会使用真实窗口打开三维、分布、分数和滑块示例。通过与否须检查脚本的 UI.json 和对应原始截图。
- x64 原生安装和交互成功后，再将同一 MSI 交给
  [GitHub 的 Windows 11 Arm 标准运行器](https://docs.github.com/en/actions/reference/runners/github-hosted-runners)，
  通过 [Windows 的 x64 兼容运行](https://learn.microsoft.com/en-us/windows/arm/apps-on-arm-x86-emulation)
  复核实际 Windows 11 桌面。两个作业分别记录 OS、架构、提交和安装包摘要。
- 新功能提交前 Linux 端重新构建 axiom，50 次基础会话往返和工程 XML、工作流校验通过。先看
  [8e7aac5 的 Windows 识别作业](https://github.com/airanluo-dot/Axiom/actions/runs/53060790911)，
  再核对本次 UI 作业的编译、识别、安装、截图和保存结果。

[8e7aac5 的 Windows 编译](https://github.com/airanluo-dot/Axiom/actions/runs/53060790911) 已产出
[本地识别 DLL 和完整模型摘要](Evidence/Window83/RecognitionBuild/vision-files.json)，
[用例前置检查失败](Evidence/Window83/RecognitionBuild/recognition.log)，尚未执行推理。
同一 Windows 检出的模型锁摘要为 4a1b6267…，与 CRLF 转换精确一致。用 .gitattributes 固定笔迹和模型锁的 LF。
在 Linux 强制 core.autocrlf=true 后用 git cat-file --filters 验证笔迹仍为 1d6d0394…，模型锁为 fab66793…。
没有更改原始笔迹、预期公式和检查值。

## 发行元数据、源码和互通验证

- Windows 发布标签采用 windows-v0.1.0-beta.1。保留现有 Mac 标签。各自比较同平台同渠道记录，
  构建号必须超过两平台所有已发布版本。18 个版本历史控制通过，实际只读查询确认当前公开记录只有 Build 79。
- 验证 [Source.lock.json](../Build/Source.lock.json) 的 6 个 MSYS2 源码包中的 PKGBUILD 与已使用 10 个二进制包
  内 .BUILDINFO 记录的 SHA256 一致，另附 SymEngine 源码。Windows/Build/sources.py 创建独立的 MathSources.zip，
  读回每项核对 SHA256。安装目录附 Swift、数值依赖及模型许可与替换说明。
- Windows/Tests/interop.py 用两个实际程序检查打开、重命名、保存和只读重开。9 份测试输入在 Linux 做过协议自检。
  正式 Windows 作业以安装后实际保存的 UI、曲线、相机、统计、滑块和几何文件为输入。
  Mac 作业只读下载原版 Build 79、校验原 ZIP 与应用签名，用已发布 CLI/MCP 编辑回存。
  Windows 11 作业再用同一 x64 MSI 的程序打开 Mac 写回件。不得把本地自检当成操作系统之间的实测。

## 补充数值对照

853e987 的 Linux 实际程序已通过接口互操作和学生双向重开检查，复数原生 98/98、ABI 防错 11/11、
CLI 和 MCP 各 94/94，另有高精度 95、列表 32、矩阵 16 个独立用例。
Windows/Tests/references.py 复用上述四套固定输入与参考比较函数，矩阵使用 Decimal100。
本地运行了每接口 237 个用例，修正新脚本将 MCP 最小二乘向量误当标量的拆包错误后全部通过。
Windows 作业将额外加载实际 x64 AxiomNative.dll 测试 98 个双曲函数输入。

[0bc826c 的 Windows 构建](https://github.com/airanluo-dot/Axiom/actions/runs/53061836780) 已通过共享引擎、
两种外部接口和桌面会话。Windows SDK 会展开旧宏 near，导致 Ink.cpp 橡皮擦命中测试的局部变量声明失败。
改为 touchesPen，并拆开识别验证和桌面编译的结果记账。即使界面构建失败，也继续用实际程序推理，作业保持失败。

[329db53](https://github.com/airanluo-dot/Axiom/actions/runs/53063363659) 保留相同编译错误，
并暴露 10 个不同复数输入的错误。[原始数值和编译日志](Evidence/Window83/Numerics/UCRT-Before.zip) 同时记录
Windows DLL 的十六进制分量和两个接口的原始结果。原生 88/98，两个接口各有 10 项复数失败，其余三组通过。
该轮在界面编译失败后未运行公式推理，下次将独立执行。

## 复数边界修正

Windows 调用 GNU MPC 1.4.1 处理原 C 接口中的复数超越函数和非坐标轴倒数。Axiom 共用的定义域、
主值选择、范围归约和错误码仍在 Sources/CNativeMath/Complex.c。输入由两个原始 binary64 分量直接构造，
结果以 160 位计算，实部、虚部分别用 MPFR 最近舍入。原有 Mac 和 Linux 构建仍使用各自系统 C99 函数。
[GNU MPC](https://www.multiprecision.org/mpc/) 和 [MSYS2 UCRT 包](https://packages.msys2.org/packages/mingw-w64-ucrt-x86_64-mpc)
的原件摘要和源码映射已登记，动态库随包可替换。

- 从匹配的源码包在 Linux 上构建 MPC，原库 75/75 通过。单独编译带 AXIOM_USE_MPC 的
  [共享 C 桥](Evidence/Window83/Numerics/Linux-MPC.json)，98 项复数双曲、140 项复数初等函数和 8 项带符号零检查通过。
- 默认 Linux C99 两套原生对照分别通过 98+11 和 140+11。现有 Linux 两个辅助程序各通过 377 个参考用例。
  需在 Windows 上检查真实链接、CLI、MCP 和同一 DLL，继续保留 UCRT 失败样本和原容差。

## 原生编辑器回读和统计图边界

[62eac10 的 Windows 窗口](https://github.com/airanluo-dot/Axiom/actions/runs/53064037164) 通过了 UI Automation。
[38 个事件、可访问性树、9 份文件和原图](Evidence/Window83/Editor/Window.zip) 中，输入 y=x^2-4 后，
[另一个交点变为 (3,5)](Evidence/Window83/Editor/EditedReopened.png)，撤销和重做都保持正确。
还原原式后[重开得到 (4,6)](Evidence/Window83/Editor/RestoredReopened.png)。
[三维曲面](Evidence/Window83/Editor/Waves.png)、[精确计算](Evidence/Window83/Editor/Exact.png)
和[滑块示例](Evidence/Window83/Editor/Motion.png)来自同一桌面。该轮操作使用暂存目录的程序。
[Linux 读回](Evidence/Window83/Editor/Linux-Readback.json) 使用上述真正由 Windows 保存的 9 个文件。

该轮完整作业仍失败。统计示例的箱线图高度为 2，中心在 -3，原示例 yMin=-1，已将示例范围改成 [-5,5]，
增加每个标记均在范围内的检查。保留 Mac 原始配置和原始失败截图。识别脚本把 Windows 的环境变量复制成了
大小写敏感的字典，在取 SystemRoot 时报错，未进行推理。现从 os.environ 读取 SYSTEMROOT 后再设置最小 PATH。
已在共享环境用真实程序重跑桌面会话和新的坐标断言。

## Windows 文档输出

新增 Windows/Export、CWindowsCanvas 与共享 PlotRendering 的 Windows 分支。WinUI 和文件输出共用
Drawing.cpp、Formula.cpp、Swift AST、分段几何、网格和相机。文件写入仍由共享的 export 服务处理。
[libHaru 2.4.6](https://github.com/libharu/libharu/releases/tag/v2.4.6) 和
[zlib 1.4](https://github.com/madler/zlib/releases/tag/v1.4) 的源码和摘要见
[Render.lock.json](../Build/Render.lock.json)。目前 PDF 为按页无损压缩的位图，不能直接选择公式或正文。
单页 PNG 超出范围会提示改用 PDF。编辑时请保留 .axiom。内嵌 SVG 仍需先转为 PNG 才能加入 PDF。

- Linux 用锁定源码构建了两个静态库。单独编译 Paper.cpp 输出双页文件，pdfinfo 检查为 2 页、PDF 1.3。
  界面、Direct2D、Windows 成品输出另由 Windows/Tests/export.py 调用实际辅助程序验证。
- 共享 CLI、MCP 各复核 377 个数学输入，通过。另一个直接编译的 Linux MPC 桥通过 246 项检查，
  Linux 系统复数初等函数的实际回归为原生 140、ABI 11、CLI 140、MCP 140 全通过。

## 修订号未更新的外部编辑

工作区会话额外保留最近读入或保存的原始文档。在同一个写锁内比较明确修订号及解码后的内容。
外部编辑器只改公式却保留修订号时，拒绝覆盖并允许另存副本。仅改变 JSON 排版不会制造冲突。
共享环境的 4 项会话测试和实际 studio 往返均通过，包括原修订号有变和无变两种外部写入。

## 首次 Windows 原图与笔迹结果

[57a5dd7 的原生数值修复](https://github.com/airanluo-dot/Axiom/actions/runs/53064344861) 在 Windows 原生
x64 上已实际链接 libmpc-3.dll，两个辅助程序各 377 个数学用例、DLL 246 项检查均通过。
[Windows DLL、引用与两个接口的原始输出](Evidence/Window83/Numerics/MPC-Windows.zip) 同时保留当次
旧识别脚本环境变量错误。此结论只适用于数值和已观察的窗口步骤。

[70ef98d 作业](https://github.com/airanluo-dot/Axiom/actions/runs/53065123402) 的
[图像、原始识别结果、PDF 和失败记录](Evidence/Window83/Review/BeforeReview.zip) 显示：
- Windows.Media.Ocr 识别普通文本，数学模型在两接口都实际读出原始笔迹 2/3。
  旧 Windows 检查误把单独将分母 3 改成 4 后的值 1/2 当成原始值。对照既有的
  script/test_formula_recognition_bundle.py 第 540 至 620 行，恢复原始 2/3 的结构、精确值和独立校正检查。
- MCP 并发结果必须按 ID 关联。首次检查器错配了返回顺序，重读原件时按 ID 取出的四个单公式
  原始 LaTeX 与 Mac 存档一致。增加缺失、重复、协议号和文本与结构不符的检查。
- 同一图片的三个分离公式确实被模型输出成一个序列。增加原始像素空白带检测，将相互分离的区间随
  预处理记录返回。对多区域输出拒绝自动候选，必须选取或校正。Linux 使用 C++ 检测器重放六张原图，
  组合图找到 3 个区间，单公式和文字对照均未切割。此规则不会找到所有布局。
- Windows 实际生成 1836 × 2376 PNG、单页 PDF 和三页 PDF，导出检查通过。窗口操作及两个接口
  数学对照均通过。整轮由于识别项失败，未生成该提交的 MSI，下一轮重验。

## Build 84 · Windows 11 x64 候选

在同一 Windows 分支保留 Mac 标签与 Beta 序号。新增原生微积分、表格统计、回归、矩阵、单位换算、
推导报告与加入笔记，手势旋转预览只在结束时提交。几何可选取边和曲线，提供三角形与外接圆示例。
窗口开启后不会主动联系更新服务。手动检查只读取公开的 GitHub Windows 发行记录，遵守 Stable 或 Beta 渠道，
只允许跳转到本仓库的规范标签，不下载或执行代码。恢复副本位于当前账户 LocalAppData\Axiom\Recovery，
未提交的输入另作草稿笔记，恢复副本不会清除原文档未保存状态。

提交前本地验证包括 69 次桌面会话请求、9 项版本相关测试，以及版本、覆盖元数据和工作流检查。
会话验证包含表格回归、精确矩阵、推导、仅预览相机、更新渠道和恢复副本修订号。尚需验证候选窗口、
模型校正、MSI 生命周期、Windows 11 兼容运行和跨端回写。发布前继续核对实际候选的 SHA 与原件。


## 2027-01-02 · 恢复 Build 84，定位安装后校正通道

重新核对远端仍为 `a00e5bd0ab1fe519a715456177d13bf3c46e41b1`，比 main 多 23 个提交，
没有回退或重做移植。[原运行 53067073946](https://github.com/airanluo-dot/Axiom/actions/runs/53067073946/job/164325577818)
安装了 426 个文件的 Build 84 x64 MSI。安装前 88 项识别检查、原生窗口、PNG/多页 PDF 与数值对照通过；
安装后识别出原笔迹 `2/3`，约 200 秒后在 `review()` 报 JSONDecodeError，安装版窗口和后续跨端作业没有完成。

Build 85 保留同一分支与首个 Windows Beta 序号。本轮先在同一真实 Windows 进程中诊断原 stderr 管道，
逐命令保留输入、原始响应、阶段耗时、进程退出和超时记录。对照组沿用已通过的 `studio.py` 的最小 PATH，
stderr 写文件；不延长 200 秒保护，不跳过用户确认、精确值、保存及原笔迹校验。
只有观察到同一进程恢复等证据后才将管道背压写为根因。

同时修正跨端 MCP 回复按 ID 关联、安装/启动/卸载分别记账及识别核对框的窄窗滚动。
将经过校正的 `InkEdited.axiom` 纳入双方必须读写的原件。
构建继续采用 WinUI 3、C++/WinRT、XAML 和共享数学内核；安装包携带运行时、模型与许可证，
另保存与数值 DLL 匹配的可再分发源码。此处为候选说明，实际测试、签名及交付摘要等待同源作业记录。


### Build 85 首轮原生诊断工具回归

[首轮 e590258](https://github.com/airanluo-dot/Axiom/actions/runs/53271734826) 的 7 项通道回归中，
6 项通过，旧故障模拟的最后一个断言失败。Windows 杀死子进程后没有保留该未完成大段 stderr 写入的数据，
所以不能依据终止后再读到的字节数判断活进程是否曾被管道阻塞。
[原始失败摘录](Evidence/Build85/WindowsTransportFirst.json)保留退出位置；独立的“同一活进程恢复 stderr”检查通过。
改为在终止前调用 PeekNamedPipe 记录缓冲区，不放宽空 stdout、进程存活、超时或 JSONDecodeError 的原断言。
本轮窗口和模型 DLL 编译通过，安装后的原故障复现未执行，仍待下一轮。

追加用真实安装窗口打开 `InkEdited.axiom` 的 UI 回读：检查实际显示 `1/2`、编辑框与保存的校正源一致，
捕获 `InkEditedReopened.png`，正常关闭后校验原文档字节不变。该图片待实际执行后归档。

### Build 85 原生 x64 安装验证与未证实的旧超时

[10c6e06 的运行 53272392420](https://github.com/airanluo-dot/Axiom/actions/runs/53272392420/job/164975916124)
在 Microsoft Windows Server 2025 Datacenter 10.0.26100、原生 X64、4 核和 16 GiB 运行器上通过。
安装前 88 项识别、安装后 9 项识别、45 个实际 UI 事件、PNG/多页 PDF、数值对照与卸载均完成。
426 个安装后文件与 MSI 清单一致，卸载后保留实际保存的文档。

- MSI：`Axiom-0.1.0-beta.1-Windows-x64-85.msi`，801,030,144 字节。
- SHA256：`768ef21278a80015aa8ae0ad68ecbdea12eb70043b9cb55df68096da7694a140`。
- MSI 和 Axiom.exe Authenticode 都为 `NotSigned`。安装目录三个可执行文件的出站防火墙阻断生效期间，
  会话、识别、导出和窗口检查通过，规则已移除。临时中文目录的 CLI/MCP 重定位副本不受这三条路径规则覆盖。
- 实际安装窗口重开 `InkEdited.axiom` 显示 `2/4 = 1/2`，精确值为 `1/2`。
  文档 SHA256 为 `c9051a0c59759786ab637a0e47507ab9c51da92f45f24673093c788b0380bd41`，
  原始笔迹、模型原始 `2/3` 与确认的校正均保留。

本轮没有证明 stderr 背压是历史根因。继承 PATH、延后读取 stderr 的诊断会话在 6,318.994 ms 正常完成，
关机时提前结束 20 秒观察期，`PeekNamedPipe` 和最终 stderr 都是 0 字节。最小 PATH、stderr 写文件组
在 36,220.980 ms 完成，其中实际识别 35,897.100 ms，模型内部初始化 31,966.121 ms；
通道等待与模型内部计时一致，校正、保存和打开均在毫秒级完成。两组退出码 0，全部回复为有效 JSON。

恢复的 Build 84 报告没有保留失败 review 进程的原始响应、stderr、退出码、CPU/内存或转储，
不能从另一进程的成功推理日志推导其失败命令。旧、新版模型、词表、ONNX Runtime 摘要一致；
共享引擎与识别源码仅版本资源变化。继续复用本次 MSI 做原流程、全会话不读取 stderr 的有限复现，
不增加 200 秒保护，不跳过确认和保存检查。Mac 回写、Windows 11 Arm 及公开发行状态待后续记录。

### 误发任务恢复与最新同源结果

2027-01-02 误收到 Mac PR #9 修复指令后，只读取了远端 main/PR/评审、获取提交，
并创建了本地隔离工作树 `Axiom-PR9`（HEAD `21ecb73`）。该工作树保持干净；
没有修改 Mac 文件、创建 Mac 提交、推送 Mac 分支或合并 PR。用户随后明确撤销该指令，
继续本 Windows 任务；Windows 工作树的未提交成果和 `10c6e06` 保存点均保留，没有重置或覆盖。

原运行 `53272392420` 的原生 x64 作业与 Mac Build 79 文档读写作业均已成功。
Windows 11 Arm 作业 `164988294699` 在 `Window.ps1` 的深色快捷键检查失败；
原始截图实际是 Windows 首次登录隐私设置页，不能作为 Axiom 窗口截图交付。
其后台已完成安装、共享内核、会话、导出和安装后 9 项识别。正单独核对运行器桌面初始化，
不重跑已通过且未受改动影响的 x64 构建，也不让 Arm 单独阻止 x64 交付。

### 原版 review 的独立复现结果

[独立运行 53276883681](https://github.com/airanluo-dot/Axiom/actions/runs/53276883681)
在新的 Windows Server 2025 x64 运行器上安装同一 MSI，重新核对 426 个文件。
从 `a00e5bd` 的固定 Git blob 提取原始 `review()`，保持原八步、继承环境和 200 秒保护，
两次新进程在整个请求会话中均不读取 stderr；采样仅使用非消费式 `PeekNamedPipe` 和 CPU/内存接口。

- 旧流程两次总时长约 6.925 秒、5.961 秒，当前最小 PATH/文件 stderr 对照约 5.856 秒。
- 三次进程均退出 0，stderr 为 0 字节，没有触发 watchdog；旧流程存活期每个 stderr 快照均为 0 字节。
- 三次模型初始化约 1.956 秒、2.082 秒、1.956 秒，八步/九步实际回复均为有效 JSON。
- 原始笔迹 `2/3`、确认的 `2/4`、精确 `1/2`、保存重开与证据保留再次通过，安装和卸载均返回 0。

这排除了“当前 MSI 在该原始流程下必然失败”的判断，仍不能追溯证明已经丢失运行状态的 Build 84
失败进程究竟卡在哪里。历史根因保持未证实，不将模拟满管道或单次模型初始化变慢写成事实根因。
原始日志、请求、响应和每秒采样随发行证据归档；artifact `18457402142`，197,321 字节，
SHA256 `b3422d6f8684aa73129d9dc45e8b19905e58212e1ddf4734c747c4f57cd58a41`。

### Mac 已发布 Build 79 的真实接收与回写

[Mac 作业 164984648975](https://github.com/airanluo-dot/Axiom/actions/runs/53272392420/job/164984648975)
在 macOS 27.0.1（26A434）、arm64 上运行原已发布 Build 79 的 CLI/MCP；原 ZIP 摘要与应用签名验证通过。
10 份 Windows 生成的文档经打开、保存、编辑和重开，除标题及修订号的明确改变外，所有字段完整保留。
`InkEdited.axiom` 的全部 3 条原始笔画、原始 `2/3`、首次校正 `2/4` 和证据附件保持一致；
两个接口分别重算原式及校正式，精确值为 `2/3` 和 `1/2`。
该结果验证的是实际 Mac CLI/MCP，不是 Mac 窗口。Mac 回写件重返 Windows 将由独立补充作业完成。

### Mac 回程已在原生 Windows x64 完成

[独立回程作业 164994606810](https://github.com/airanluo-dot/Axiom/actions/runs/53278214422/job/164994606810)
使用控制提交 `bb45f54`，复用 `10c6e06` 的原 MSI。Windows Server 2025 Datacenter 10.0.26100、
X64 OS/进程上实际安装约 23.879 秒，426 个文件身份一致；10 份 Mac Build 79 回写原件通过真实 CLI/MCP
打开、保存、编辑、重开，回程约 2.908 秒。卸载约 3.782 秒，两个 MSI 操作均退出 0，文档保持不变。
`InkEdited.axiom` 的原始笔画、`2/3` 和确认的 `2/4` 校正完整保留，再次计算得到精确 `1/2`。
回程输入 SHA256 `7636e3bf188daed10e98f880b70def48d4f67b547b713f0884d2e31feddb5bab`，
输出 SHA256 `9effaa2929caf0430e7f397d16fb6552586a2e205072545e708ef1b5593454ff`。
原始 artifact `18456824422`，906,233 字节，
SHA256 `f0cd547e9c4d555acb600ed9a49c886a2983df6418477059e26185d7468e136d`。

### Arm 独立补查的 PowerShell 兼容错误

同轮 Arm 作业 `164994606496` 在桌面初始化前以 `Unable to find type [ushort]` 退出，耗时 5.214 秒。
这是 Windows PowerShell 5.1 的类型别名差异；本次尚未安装、操作产品窗口或产生新的 UI 树/截图，不能写成产品验证失败。
原始 artifact `18457842532`，769,581 字节，
SHA256 `9a56bd8510571d78b3982cfeed150e8390c5df4a72911656300474866142ad78`，失败证据保留。
将两处 PowerShell 类型声明改为完整的 `System.UInt16`，保留内嵌 C# 原声明。
完整双作业工作流改为手动触发，新增仅 Arm 的补查工作流，避免重跑本节已通过的 x64 回程。
MSI 和原 UI/文档测试不变，后续 Arm 状态与 x64 交付分开记录。

### Arm 专用补查的当前边界与 x64 发行准备

[Arm 专用作业 164996060803](https://github.com/airanluo-dot/Axiom/actions/runs/53278659139/job/164996060803)
使用 `d241962`，已越过 `UInt16` 类型错误。7.929 秒后在保存截图摘要时因 Windows PowerShell
找不到 `Get-FileHash` 退出 1，尚未安装本轮 MSI，也未操作产品窗口或回读 Mac 文档。
原始 artifact `18457812281`，1,112,435 字节，
SHA256 `8b3ec58ccffe807ed426da60e2e32ab93e50d7586d5d750e5d81d309d231ef00`。

本次确实取得了原始屏幕与 UIA 树：屏幕仍为首次隐私设置页，顶层代理为 `Microsoft account` /
`Shell_OOBEProxy`，UIA 只提供 6 个顶层节点，没有标题、开关或 Next 后代。没有执行任何隐私操作。
仅补齐 PowerShell 命令不能解决这一独立的可访问性障碍；后续应先核对旧 PowerShell 的模块环境及
运行器 OOBE 代理的 UIA 状态，不能猜坐标、修改安全策略或把代理页当作正常 Axiom 桌面。
两张原图 SHA256 均为 `893bdce8528fe6ecf6d57e662c4873c993b4a5f4e234e2a64c3deae02a919ae5`，
只进入失败证据，不作产品截图。

x64 发行以已完成的主运行 `53272392420`、原版 review 补实验 `53276883681` 和原生 x64 Mac 回程
`53278214422` 为依据。独立 Arm 结果按实际失败保留，不阻止 x64 交付。发行控制仅复制已校验的原 MSI，
创建独立 `windows-v0.1.0-beta.1`，并将主运行失败、两次 Arm 补查和历史 Build 84/85 失败分别归档。
公开后需逐个匿名下载完整附件、核对字节数与 SHA256，再记录实际发行链接和 Mac 资产前后快照。

### 发行前日志保存修正

[首次发行控制运行 53279122776](https://github.com/airanluo-dot/Axiom/actions/runs/53279122776)
在下载原生 x64 作业的完整日志时停止：GitHub CLI 要求对含 ANSI 控制序列的原日志显式使用
`--allow-escape-sequences`。此时未进入标签创建或发布，MSI 没有变化，Windows 标签和发行均不存在。
仅在两处写入专用文件的 job-log 命令中加入该选项；原始字节不会输出到交互终端，其他 API 读取不受影响。
失败原件保留，下一次仍使用相同四个测试/诊断来源，不重建程序或重跑已通过的测试。

### Windows 预发行已公开并核验

[第二次发行控制运行 53279396562](https://github.com/airanluo-dot/Axiom/actions/runs/53279396562)
使用控制提交 `5976851`，成功创建独立 Windows 预发行 `507451077`，标签精确指向测试提交 `10c6e06`。
12 个附件公开后逐个无令牌下载完整文件，合计 1,000,873,429 字节，全部大小与 SHA256 一致；
其中原 MSI 为 801,030,144 字节，没有重编或改包。原始成功 artifact `18459010316`，141,764 字节，
SHA256 `84de84889a52ce75f6e26324fa4a87cd376f03fd6be685744ec0500f1081db77`。
回执已在[Release-Build85](Evidence/Release-Build85/README.md)归档，首次发布前失败也保留。
Mac 标签及四个资产的 ID、摘要、大小与更新时间前后均相同。

后续不要再次执行同一发布候选；发布器会拒绝覆盖已有标签/发行。下一版需使用递增版本与构建号。
保留当前 MSI 作为可下载的 x64 离线试用版，Arm 图形界面环境初始化和历史未复现挂起分别继续记录。

## Build 86 — Windows reliability work, not a release

Resumed from clean local/remote `68392fb9e619c49550d0fcc84bab7cf10560dfd7` on the existing
`codex/windows-11-x64-20270101` branch. The current instruction is to fix and push this branch only:
no merge, tag, release, Mac branch or PR #9 changes. The immutable Windows Build 85 / Beta 1 assets
and Mac Beta 1 remain untouched. Version.json advances to **0.1.0 Beta 2, Build 86 (unreleased)**.

### Changes awaiting Windows CI

- A draft submission has an editor/document identity and a receipt. Repeated Apply/Enter while its
  reply is delayed sends one mutation. A queued Save waits for later typing to be committed; a
  returned new row ID binds that same draft without replacing current text. Deliberate new equal
  rows remain possible. Table statistics/regression/chart, action execution and geometry commands
  apply current drafts before acting. Cancelled or invalid tool parameters do not discard input.
- Local selection now updates editor identity immediately. Peer styles carry the UI selection
  separately from the mutation target; CSV/TSV/SVG exports always send the visible selected ID.
- Strict full numeric/integer parsing rejects truncated expressions, mixed signs, non-finite/out-of-range
  values and fractional integers. Editable doubles use shortest round-trip formatting; axis labels
  derive precision from tick spacing. Postfix operators and Parser precedence preserve actual glyph
  order/grouping, including imported negative numeric atoms used as power bases.
- Recognition captures original pixels/strokes at dispatch and binds its review to a document/request.
  Image OCR reloads the selected attachment, document switches preserve/export/cancel dirty ink, and
  late replies cannot adopt into a different document. Canvas input pauses while opening a document.
- Overlapped Win32 pipes have separate read/write/exit/protocol diagnostics, cancellation and deadlines.
  A failed generation completes each queued request once without replay. The window retains the last
  complete canonical document plus live draft locally, independently of the engine queue. Explicit
  restart restores that snapshot, keeps newer typing, and requires a new save path.
- Ink/PNG export encodes and writes a private same-directory file, checks write/flush/close, then commits.
  Failures leave old bytes/dirty flags intact. A newly appeared destination is not replaced. Existing
  targets are identity-checked; the final path-based replacement has a narrow external-rename race
  and is not claimed as a file-ID compare-and-swap primitive.

### Evidence already executed in this Linux cloud workspace

- Locked GMP/MPFR/FLINT native dependency checks and SwiftMath integrity verification passed.
- Swift 6.2 shared regression: **1,147 XCTest + 1 Swift Testing passed**, zero failures.
- Current real `axiom studio` replay passed, including mean 4, 9 retained after chart/save/reopen,
  explicit table/plot export IDs, latest action execution and lossless confirmed-document restore.
- Production formula/numeric layout: **81/81 passed**, including 13 actual shared-parser requests;
  deterministic Linux font metrics are explicitly not a Windows rendering claim.
- Production DraftCoordinator operation-order test and InkSession **21/21** passed.
- Before evidence is in [Reliability86](Evidence/Reliability86/): original numeric truncation,
  postfix/grouper failures, indistinguishable double defaults and seven identical axis labels.

### Windows checks still pending at this checkpoint

The existing Windows workflow now compiles the real Engine.cpp into a native failure-path harness,
checks DirectWrite glyph geometry/PNG, and runs UI automation against both immutable Build 85
(expected failures, separately labelled) and the fixed build (strict assertions). It retains actual
logs/screenshots for delayed Apply/Save, drafts, explicit exports, recognition originals, cancellation/
restart and occupied targets. The job budget increases from 60 to 90 minutes for these added suites;
no product failure timeout was lengthened and no existing assertion removed. Existing MSI installation/
uninstallation and published Mac document checks remain. Windows build/UI outcomes and run links
will be appended only after inspecting their actual logs. No physical machine is required or claimed.

The historical roughly 200-second Build 84 recognition failure remains unproven as to root cause.
The independently reproducible original pipe waits in this change must not be labelled that same cause.

### First actual Windows run and follow-up

Commit `a163818d780946093c75876ecc75fc6bf97ebda2` ran in
[Actions 53283739748](https://github.com/airanluo-dot/Axiom/actions/runs/53283739748),
on Windows Server 2025 Datacenter 10.0.26100, AMD64, with an interactive 1024×768 desktop.
The shared engine built and passed its CLI/MCP checks, all **99 studio requests**, and **88 recognition
checks**. The actual Win32 harness passed **24/24 cases**: three original-failure reproductions and
21 repaired-path checks. Its real blocked read/write deadlines, cancellation, process exit, invalid
JSON, stale response, stderr burst and atomic-file results are preserved in
[FirstWindowsRun](Evidence/Reliability86/FirstWindowsRun/Result.json).

The WinUI build failed at `Engine.cpp(11,1): C1020 unexpected #endif`: MSVC's precompiled-header
resume skipped a conditional include prefix. The standalone harness did not use that PCH. The
follow-up disables PCH only for that translation unit and preserves the actual shared Engine code.
The fixed window, DirectWrite presentation and MSI checks did **not** run in this first attempt.
The unchanged Build 85 replay already showed wrong-object writes after a delayed selection,
wrong review originals, failed selected-image OCR after Clear and stale ink across documents.
Some newly added file-dialog/context-menu test-driver interactions stopped early; those are
recorded as incomplete scenarios, not as evidence of a product failure.

Follow-up also preserves typing begun while recognition is pending when the user later adopts its
correction, and lets an explicitly confirmed draft discard update the editor after undo/delete.
An actual-dialog test now checks untouched coordinate/style binary64 values after Save, using raw
JSON fixtures and exact bit comparisons. Latest Linux shared automation tests were rerun after the
selection change: **548 passed**, zero failures. Windows follow-up outcomes remain to be recorded.

### Second actual Windows run: compilation fixed, UI driver blocked

[Actions 53286771993](https://github.com/airanluo-dot/Axiom/actions/runs/53286771993), source
`4b6c5ec3cafe65e9edaf4f242471beaa56b0dddf`, successfully built the WinUI executable. Its real
DirectWrite/Direct2D/WIC presentation report passed **111/111**, including actual postfix/grouping
glyph geometry and narrow-range axis labels. The native transport/atomic-file harness remained
**24/24**; shared studio **99 requests**, recognition **88 checks**, existing PNG/PDF exports and
the original window interaction report (**41 recorded events, zero issues**) also passed.

The added draft and ink suites both recorded **zero product assertions**: every scenario stopped
inside the test driver's `GetClickablePoint` prerequisite. The unchanged Build 85 baseline stopped
at the same place. This is an incomplete UI run, not a passing repair or a reproduced product
regression. The old driver swallowed the API exception, so its precise cause is not yet established.
The follow-up clicks the stable, visible, finite control rectangle and records full API exceptions
without using that API as a gate. Five local tests executing the actual old/new helper functions
passed; Windows mouse behavior still requires the next actual run.

A visual audit of the earlier handwriting input found only the press/release endpoints of each
stroke: the screenshot was three chords, not the complete `2/3` fixture. The test now injects
`SendInput` MOVE events, waits for each real canvas point, compares the actual screenshot with the
independent full-stroke shape, and verifies all **27 landmarks (12/2/13)** in the saved recognition
receipt. The prior wrong-original reproduction still demonstrates that arbitrary dispatched ink
was replaced by the new active canvas; it does not establish a complete fraction recognition test.
Raw recognition output is retained before manual correction, and no expected formula is injected
into inference. All correction, exact `1/2`, reopen and original-preservation assertions remain.

Eight additional checks call the real `Surface::save` under a handle that permits writes but denies
replacement, compare every original byte on failure, then unlock and decode the complete successful
PNG. They are added to the next Windows presentation run; Linux cannot execute these Win32 checks.
The workflow now uploads failed UI sequence artifacts immediately. No failed gate was bypassed;
MSI installation/uninstallation and downstream Mac/Arm jobs were skipped in this second attempt.
The original report artifact is `18461258231`, SHA256
`8fb260e207a624be6353248cf7e6095629ba4dcd7e3b809e5db24e2c45e8e90f`.

### Third actual Windows run: full fraction receipt verified; remaining interaction failures retained

[Actions 53288710491](https://github.com/airanluo-dot/Axiom/actions/runs/53288710491), source
`0196834f80a3215c36d53d46bfbdda510750cec4`, passed compilation, the 24 native failure cases, 99 studio
requests and 88 recognition checks. The fixed window executed **14 draft assertions and 12 ink
assertions successfully**, with five draft scenarios and two ink scenarios still interrupted. The
full original results are in [ThirdWindowsRun](Evidence/Reliability86/ThirdWindowsRun/Result.json).

The real mouse input now produces all fraction curves (image coverage 1/1), and inference returned
`\\frac { 2 } { 3 }` without an expected transcript. Switching to 2D retained the dispatch original;
adoption preserved the later `7+8` draft. Saving/reopening preserved all **27 original points**, the
unaltered recognition result and reviewed source `2/4`, and displayed exact **1/2**. Clear followed
by selected-image text OCR returned `ORANGE LEMON`. Delayed duplicate Apply/Save produced one
updated row, intentional equal rows stayed distinct, delayed B selection edited only B, and actual
untouched coordinate dialogs preserved `1.0000000000000002` and `1.0000000000000004` bit for bit.
Cancel stopped the suspended real engine in **1,400 ms** and retained both the confirmed row and draft.

The remaining UI evidence distinguishes causes: some mouse clicks only hovered a menu item;
native overwrite buttons use `CommandButton_6/7`; short formula rows had blank Grid space without
a hit-test background. The next change uses the already verified SendInput movement/button path,
recognizes the observed native button IDs, and gives the entire worksheet row a transparent hit area.
No result assertion is removed. `GetClickablePoint` diagnostics now identify the original exception
as `NoClickablePointException`; it is not used as a click prerequisite.

Native presentation completed **119 checks, one failure**. All eight production PNG cases ran:
seven passed, including byte preservation, cleanup and successful complete PNG retry. The remaining
assertion incorrectly expected DELETE-open error 32 from a rename that actually returns error 5.
An independent same-directory Win32 rename with the identical occupied-handle conditions now
provides the exact error-code control; the data-preservation and retry assertions remain.

The existing Interaction script also recorded a real permission error on its second Save after
undo/redo while polling the same destination with Get-Content. The original file and screenshot
are retained. The observer is changed to wait for the actual successful engine receipt before
reading that target; a separate PowerShell 5.1 sharing probe will establish whether the observer's
read handle denied replacement. This cause is not claimed proven before that control runs.
MSI and downstream jobs did not run because the Windows gates failed. Artifact `18462471872` has
SHA256 `eac33756af477f83637d5b3ff86493e1a7d2ec19b1836439e338f4d17f95cd40`.

### Additional loss/wrong-target paths reproduced and repaired locally

- Opening an automatic recovery file previously used the ordinary example route, returned
  `dirty=false`, and could delete this window's only recovery copy. A dedicated `recover` route
  retains the original file, opens detached/unsaved, and requires a new save path. Ordinary examples
  remain clean. New recovery tests first had **two failures and one passing control**.
- A queued selection could change `editing` before a queued tool/export ran. The production draft
  coordinator now delivers one immutable confirmed ID to every waiting intention. Its old C++
  replay targeted B from A's form; the fixed replay targets A, including a new row's returned ID.
- Table forms obtain current column names/order through the shared parser without committing the
  draft. Cancel/invalid parameters do not apply it. Context changes explicitly cancel the stale
  form. Canvas click/drag actions also wait for current input: actual old studio order produced
  `b=2` and `(7,1)` with a visible `a=9` draft; applying it first produces `b=10` and `(7,9)`.
- A Save reply cannot auto-close or clear recovery while later requests, typing or new ink remain.
  A later close cancellation revokes the old close intention. Failed engine startup rejects Apply
  through its failure callback instead of leaving an in-flight draft forever.

The latest shared run passed **554/554 AxiomAutomationTests**; the new recovery/table tests passed
**6/6** and actual stdio integration passed **120 events**. The coordinator and portable presentation
remain green (81 presentation checks). New Windows recovery, menu, pointer, save-observer and
close-race paths still await the next actual Actions run. Build 86 remains unreleased; no Mac branch,
PR #9, release tag or published asset is changed.


### Fourth actual Windows run: more complete window evidence; diagnostic and native-dialog driver corrections

[Actions 53291258102](https://github.com/airanluo-dot/Axiom/actions/runs/53291258102), source
`4ccf3851f5c46f3b5dc04c38f8d2318757a890c7`, passed WinUI compilation, all **24 native failure cases**,
**120 studio events**, **88 recognition checks**, and the original interaction suite (**41 events,
zero issues**). The added window suites executed **33 passing draft assertions** and **14 passing ink
assertions**. The entire workflow did not pass; [the original results](Evidence/Reliability86/FourthWindowsRun/Result.json)
retain the remaining failures and incomplete operations. The complete artifact is `18463529019`, SHA256
`bf1db09f6d3fff92d36063d1687ce5fbc1843a2f69902372c84333b33d86165d`.

New actual window evidence now confirms CSV **and TSV** export A after styling B; SVG exports A's
diagonal; untouched line width and opacity retain their binary64 values; changed table column names
and order are previewed without applying on Cancel, then real summary yields mean 13 / sum 26.
Saving while a later coordinate setting is pending keeps the window and recovery copy alive, then
a second confirmed save closes with both edits. Cancelling the suspended engine returned in **1,553 ms**;
explicit restart restored the confirmed snapshot without replaying the unconfirmed write, preserved
newer typing, and allowed a single-row update/save. Saving ink before switching exported every original
landmark and then cleared the old canvas. Full 2/3 recognition, user correction to 2/4, exact 1/2 on
reopen, raw candidate and 27 source points remained correct.

The combined native step failed only in the added PowerShell sharing control: its positive-control
assumption required ordinary MoveFileExW to replace an open target merely because the reader allowed
Delete sharing. Actual Windows PowerShell 5.1 returned code 5 and preserved all bytes. The independent
Get-Content control also returned 5 while its callback was active, then the identical rename succeeded
after reading ended. This establishes observer interference in that control; it does not prove the
unrecorded timing of the third-run permission error or the historical 200-second failure. The corrected
control requires the observed refusal, complete old/held/candidate bytes, and an identical successful
retry after closing the reader. Microsoft's separate open-target POSIX rename contract is documented
[in FILE_RENAME_INFORMATION](https://learn.microsoft.com/en-us/windows-hardware/drivers/ddi/ntifs/ns-ntifs-_file_rename_information).
Production write/flush/close and preservation assertions are unchanged.

The remaining UI reports stopped on observed native-dialog variants. The invalid-column and occupied
ink-write error dialogs really appeared, but their confirmation controls were not found by the driver.
The recovery picker actually opened with a classic filename Edit `1148`, without FileNameControlHost;
its `1001` was an address toolbar, not the filename. Follow-up fixes only the observed control-role/ID
matching and retains every result/data assertion. Native startup-failure injection remains unexecuted.
The workflow now retains native failures immediately and allows independent assembly/rendering checks
to continue; MSI creation and upload still require all prior gates to succeed. No MSI or downstream
Mac/Arm result is claimed from this failed fourth run. No product-source change was needed for these
diagnostic/driver corrections, and Build 86 remains unreleased.

The follow-up native-dialog selector replay executes the production helper functions against the
actual fourth-run UI trees and first-run Save As tree: **20/20 local checks passed**, including old
lookup failures, wrong-process exclusion, Cancel preservation and filename-role collisions. This
is a portable provider replay, not Windows input execution. PowerShell AST/BOM and YAML checks passed.

### Fifth actual Windows run: complete x64 gate, installation and retained test package

The [f6ac730 x64 job](https://github.com/airanluo-dot/Axiom/actions/runs/53295013882/job/165047733725)
passed every prerequisite, built the MSI, installed it, verified all **426 files**, exercised the installed
program under active app/CLI/MCP outbound firewall blocks, and uninstalled with documents preserved.
Installation and uninstallation exit codes are both **0**. MSI and desktop executable are **NotSigned**.
The machine was Windows Server 2025 Datacenter 10.0.26100, native AMD64/X64, with an interactive
1024×768 desktop. [Installer and run evidence](Evidence/Reliability86/FifthWindowsRun/Result.json).

Actual test counts: **49/49 draft UI**, **17/17 ink UI**, **24/24 native transport/file cases**, **122/122
native presentation/PNG checks**, shared studio **120 events before and after installation**, recognition
**88/88 before / 9/9 after**, installed original Interaction **45 events / zero issues**, and references
**377 per CLI/MCP plus 246 native DLL checks**. No added UI scenario was interrupted. The native-dialog
and sharing-control corrections did not change product sources after `4ccf385` or bypass any MSI gate.

The same-run immutable Build 85 replay now directly demonstrates old mean **2** versus fixed mean **4**
for an unapplied `1,2,9` draft; old histogram/save/reopen loses 9, while fixed retains 9 throughout.
CSV and TSV use explicit A after B styling. Both distinct coordinate minima and unchanged style fields
retain their actual binary64 values. Native rendered formula glyphs preserve postfix/grouping; the
800-pixel narrow axis has seven distinct labels from 1.0000005 through 1.0000035.

Recovered documents now survive opening their own recovery source and the next auto-checkpoint;
Cancel preserves the original recovery SHA256, and Save As retains document/block identities and the
changed first row while the formal original remains byte-identical. The old binary deleted its recovery
source and closed without a save choice. Another old sequence closed on a stale Save reply before a
new setting was saved; fixed remains open with recovery intact, and closes only after the later save.
Cancellation of the suspended engine took **1420 ms**; explicit restart restored the confirmed snapshot
in **47 ms** and did not replay the unconfirmed write.

The full mouse fixture produced `2/3`; review after switching to 2D used the captured original. Later
typing `7+8` remained separate. Correction to `2/4`, raw candidate and all 27 source points survived
save/reopen with exact **1/2**. This correction/receipt capability already passed in Build 85; the new
fixes cover wrong originals, overwritten later typing, Clear/selected-image OCR, dirty switching and
write-failure preservation. Occupied ink export now reports access denied and retains the original
28 bytes and dirty prompt. Actual Surface::save retains all old bytes on failure, then produces a
complete decodable PNG after the same occupied handle is released.

The [test MSI](https://github.com/airanluo-dot/Axiom/actions/runs/53295013882/artifacts/18465122038)
is **801,095,680 bytes**, SHA256
`b8a5fefcdc044223a45b6c964d23bb3104b1cdce05e02d006b20903d2061fc5e`.
It remains an **unreleased** `0.1.0-beta.2`, Build 86 Actions artifact; retention is until 2027-01-16.
[Installation guide](Build86-TestPackage.md) documents the exact source, signatures and practical scope.
The reports ZIP was independently downloaded and matched
`3b3c0de3e6a3e7d131a6dbe4341cf353e6ae6fb3c17920f26c699e271c36c042`.
Original PNG bytes and semantically identical JSON mirrors are retained in the repository.

Still unverified: executable-startup failure UI injection, installed Build 85→86 upgrade, physical
Razer/pen/high-DPI and long-document operation. Existing-target final inspection and path replacement
still have a narrow external rename race, not file-ID conditional replacement. Historical Build 84
200-second failure remains unproven. Downstream Mac/Arm states are separate from the passing x64 job.
No tags, releases, merges, Mac PR #9 operations or Beta 1 asset changes were made.

The downstream [Mac Build 79 job](https://github.com/airanluo-dot/Axiom/actions/runs/53295013882/job/165054126217)
also passed: immutable published CLI and MCP on macOS 27.0.1 arm64 opened, edited and saved all ten
documents produced by the installed Build 86, retaining original ink, correction and exact 1/2.
The downloaded Mac artifact matched SHA256
`807589a1761a6b6e96a883ba517504e73a8e7804f9d05d6898df992b86434c59`; all ten input and output file hashes
were cross-checked. This is Mac-side read/write evidence. Current native x64 return was not repeated;
the Windows 11 Arm job is separately attempting the return with the same x64 binary under emulation.

The Arm follow-on subsequently completed with **failure at the installed window gate**. Actual OS was
Windows 11 Enterprise 10.0.26200 / ARM64; payload was the same x64 MSI and SHA256. Installation, all
426 payload hashes, 16 CLI/MCP engine checks, 120 studio events, 9 recognition checks, five exports and
uninstallation passed. The captured pixels show the system's first-run privacy page covering the
desktop; Axiom's background log reached Workspace ready, but no dark-theme keyboard receipt followed.
Installed Interaction and Mac return were not reached. Original reports and the real privacy-page
screenshot are retained in [Windows11Arm evidence](Evidence/Reliability86/FifthWindowsRun/Windows11Arm/).
The full workflow is red because of this separate Arm gate; native x64 and the Mac reader are green.
No assertion was bypassed, and Arm does not block delivery of the verified x64 Actions artifact.
