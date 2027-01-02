# Axiom 0.1.0 Beta 1 · Windows x64 · Build 85

原生 Windows 桌面试用版。使用 WinUI 3、C++/WinRT、XAML 与 Axiom 的共享数学内核；计算、绘图、文件、图片与笔迹公式识别在本机运行。

## 下载什么

从本仓库独立的 [Windows 发行页](https://github.com/airanluo-dot/Axiom/releases/tag/windows-v0.1.0-beta.1) 下载：

- `Axiom-0.1.0-beta.1-Windows-x64-85.msi`：实际安装包，含桌面、CLI、MCP、本地识别模型及运行时。
- `SHA256SUMS.txt`：发行文件的 SHA256，核对安装包后使用。
- `BuildManifest.json`：源码提交、构建号、安装包摘要、依赖与测试环境。
- 同版 `MathSources.zip`：随包数值依赖的对应源码、构建脚本和许可证说明；正常使用不必下载。
- 真实截图与证据归档：来自标明操作系统和架构的托管运行器。

目标平台为 Windows 11 x64，包括雷蛇灵刃的 x64 Windows 11 系统。ARM64 系统上若运行此包，使用的是 Windows 的 x64 兼容运行，不是原生 ARM64 版本。Windows Server x64 的原生执行和 Windows 11 Arm 的兼容执行分别记录，不代表已在某台雷蛇笔记本实测。

## 安装和首次打开

1. 将 MSI 下载到本地。在该文件夹打开 PowerShell，执行：

   ```powershell
   Get-FileHash -Algorithm SHA256 .\Axiom-0.1.0-beta.1-Windows-x64-85.msi
   ```

   输出应与同一发行页的 `SHA256SUMS.txt` 完全一致。校验对象是 MSI 文件本身。

2. 双击 MSI，选择 **Install**。这是按当前 Windows 账户安装的包，默认位置为：

   ```text
   %LOCALAPPDATA%\Programs\Axiom
   ```

3. 从开始菜单打开 **Axiom**。安装包已携带 Windows App SDK、VC 运行时、Swift 运行时、数学 DLL 和公式模型；使用时不需要安装 Python、Swift、MSYS2，也不需要登录账户或首次下载模型。

4. 在窗口中输入算式，按 Enter 或“应用”。`1/3+1/6` 在学习模式下给出精确 `1/2`。保存为 `.axiom` 后可以继续编辑，并可交给 Mac 版打开。

5. 需要迁移到完全离线的电脑时，只需提前复制 MSI。查看更新是“帮助”菜单中的手动操作；断网不会影响本地计算与文件操作。

本版没有使用开发者代码签名证书。实际 Authenticode 状态随安装记录交付；SHA256 用于核对发行文件，不等同于发布者签名。Windows 可能显示发布者未知或信誉提示。请核对本仓库、文件名和摘要，不需要安装自签根证书，也不需要关闭系统防护。如果设备的组织策略禁止未签名应用，应遵守设备策略。

## 日常使用

| 操作 | 入口 |
| --- | --- |
| 打开、保存 | `Ctrl+O`、`Ctrl+S`，或“文件”菜单 |
| 撤销、重做 | `Ctrl+Z`、`Ctrl+Y` |
| 新建一行 | `Ctrl+Enter` |
| 二维曲线、三维曲面、表格、几何 | “插入”菜单和输入类型 |
| 计算、微积分、统计、回归、矩阵、换算 | “工具”菜单 |
| 图片、笔迹识别 | 识别入口；查看原件并确认或校正后加入工作表 |
| 导出 | 导出按钮，选择 PNG、PDF 或可用文本格式 |
| 自动恢复副本 | “文件 → 打开自动恢复副本…” |
| 手动检查更新 | “帮助 → 检查 Windows 更新…” |

笔迹或图片识别是候选结果，不会自动替用户确认。测试使用原始手写 `2/3`，显式把分母改为 `4` 后加入算式，要求精确结果为 `1/2`；`.axiom` 内同时保留原始笔迹、模型原始输出与校正记录。请保存 `.axiom` 作为可编辑原件。

自动恢复副本位于 `%LOCALAPPDATA%\Axiom\Recovery`。恢复副本不等同于正式保存。正常保存后，应用会清理属于该窗口的临时恢复记录；外部修改过的副本不会被静默删除。

文件关联只加入 Windows 的“打开方式”列表，不强制替换现有默认应用。若双击 `.axiom` 打开了其他应用，可右键选择“打开方式 → Axiom”。

## 命令行与 MCP

两个辅助程序位于安装目录的 `bin`，与窗口使用同一套计算内核和文档格式。安装器不会全局修改 PATH。

```powershell
$axiom = "$env:LOCALAPPDATA\Programs\Axiom\bin\axiom.exe"
& $axiom --version
& $axiom evaluate '1/3+1/6'
```

将 `bin\axiom-mcp.exe` 作为本地 stdio MCP 服务使用时，`--root` 可限制文件作用域。MCP 本身不提供远程计算服务，也不需要账户。

## 卸载、修复与升级

在 **设置 → 应用 → 安装的应用 → Axiom → 卸载** 中移除程序，或再次打开同一 MSI 选择 Remove。再次打开 MSI 也可以选择 Repair 修复包内文件。

卸载会移除包内程序、开始菜单快捷方式和属于安装器的文件关联注册值；保存在其他目录的 `.axiom` 文档保留。个人主题偏好和自动恢复目录不作为程序文件强制清空。

后续 Windows 包沿用 `windows-v…` 标签与递增构建号。不要用 Mac 安装文件替换 Windows 程序，也不要覆盖或复用已经公开的标签和文件。此 Windows 发行不修改 Mac 的 `v0.1.0-beta.1`。

## 已知限制和真实测试边界

- 这是 Beta 试用版，完整产品功能参考表继续保留；发布不表示所有参考功能均已完成或验收。
- PDF 当前为按页无损压缩的图像，支持多页，但正文和公式不能像矢量文字那样选择或搜索。继续编辑请保留 `.axiom`。部分 SVG 附件需要先转为 PNG 才能加入 PDF。
- 公式识别使用本机 CPU。复杂布局、模糊图片及多区域公式仍需用户选择或校正，不能将候选当作正确答案。普通文字 OCR 取决于 Windows 已安装的语言支持。
- 尚未在用户的雷蛇灵刃上完成物理设备测试；触控笔压力、摄像头、中文输入法、高 DPI、多显示器、屏幕阅读器和长时间大文档性能的全面实测仍待积累。
- 签名状态、具体运行器、出站阻断测试、Mac 双向读写以及 Windows 11 Arm 的实际结果以本次 `BuildManifest.json` 和原始报告为准；不将未执行项目写成通过。

如安装失败，可先保留标准 Windows Installer 日志，再据日志定位：

```powershell
msiexec.exe /i .\Axiom-0.1.0-beta.1-Windows-x64-85.msi /L*v "$env:USERPROFILE\Desktop\Axiom-install.log"
```

应用自身的错误、原始输入、文件及复现步骤比单一“打不开”描述更有帮助。请先备份相关 `.axiom` 原件。
