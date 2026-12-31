# Axiom · Windows 11 x64 接续

基线是同一仓库的 [main 4c5e0af](https://github.com/airanluo-dot/Axiom/commit/4c5e0af50eed439592ee0cb5a8891155c7195f30)。
[Build 79](../../Docs/Evidence/Release-0.1.0-beta.1/README.md) 为已发布的 Mac 预发行。
[Build 82](../../Docs/Evidence/MacWindow82/Integrated/README.md) 为已验证的 Mac 源码，含后续画布与检查器修复。
Windows 仅使用现有仓库分支 `codex/windows-11-x64-20270101`，不改写 Mac 标签和安装文件。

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
