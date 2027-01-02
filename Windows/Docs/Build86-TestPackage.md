# Axiom Windows x64 Build 86 测试包

这是 Windows 分支的**未发布开发测试包**，版本元数据为 `0.1.0-beta.2`、Build **86**。
没有创建 Beta 2 标签或发行版，也没有替换 Windows / Mac Beta 1 的任何附件。

## 下载与身份

- [下载 Actions 测试产物 ZIP](https://github.com/airanluo-dot/Axiom/actions/runs/53295013882/artifacts/18465122038)
  （GitHub 可能要求登录；保留至 **2027-01-16 20:24，北京时间**）。
- ZIP 约 994 MB，包含 `distribution/` 安装包、摘要、原生数学库对应源码，以及 `reports/installer.json`。
- 安装文件：`Axiom-0.1.0-beta.2-Windows-x64-86.msi`，**801,095,680 字节**。
- 实际构建源码：[`f6ac730cc0ed1905b5ed4cccadd1e5118930a4e4`](https://github.com/airanluo-dot/Axiom/commit/f6ac730cc0ed1905b5ed4cccadd1e5118930a4e4)。
- [原生 x64 构建及安装测试](https://github.com/airanluo-dot/Axiom/actions/runs/53295013882/job/165047733725)通过。

MSI SHA256：

```text
b8a5fefcdc044223a45b6c964d23bb3104b1cdce05e02d006b20903d2061fc5e
```

在 PowerShell 中进入解压后的 `distribution` 文件夹，核对：

```powershell
Get-FileHash -Algorithm SHA256 .\Axiom-0.1.0-beta.2-Windows-x64-86.msi
```

此摘要由打包、安装前检查和安装清单交叉核对；安装后还逐一核验了全部 **426 个文件**。
本次编辑环境已完整下载并校验报告 ZIP。近 1 GB 安装产物 ZIP 的连接器下载返回 `UNKNOWN`，
没有将它写成另一次独立下载核验成功；上方链接是 GitHub 已完成上传的原始产物。

## 安装和使用

1. 保存现有文档并关闭 Axiom。
2. 解压产物 ZIP，双击其中的 MSI，按安装界面完成安装。
3. 从开始菜单打开 **Axiom**。按当前 Windows 账户安装，默认目录为：

   ```text
   %LOCALAPPDATA%\Programs\Axiom
   ```

4. 运行不需要另装 Swift、Python、数学库或识别模型，也不需要账号；这些运行组件均在安装包内。
5. `.axiom` 文档仍使用共享格式。安装器添加打开方式选项，不强制改变现有默认应用。
6. 卸载可使用 Windows 设置中的已安装应用列表。本轮实际卸载已检查文件和注册项清理，同时核对文档未被删除。

这是 **x64** 安装包。此次验证为全新临时账户中的安装/卸载；**已安装 Build 85 到 Build 86 的就地升级序列未实测**。
版本与 MSI 升级标识保留原规范，不应把全新安装通过等同于已验证所有升级状态。

## 签名与离线实测

MSI 与安装后的 `Axiom.exe` 均为 **NotSigned**，没有 Authenticode 发布者签名或签名时间戳。
准确原件见 [Installation.json](Evidence/Reliability86/FifthWindowsRun/Installation.json)。

实际环境为 GitHub Actions **Windows Server 2025 Datacenter 10.0.26100、原生 AMD64/X64**，
有交互式 1024×768 桌面。安装退出码 **0**，卸载退出码 **0**。
离线运行检查对安装后的桌面程序、CLI、MCP 设置并确认了有效的 Windows 防火墙出站阻断，
在阻断期间运行共享计算、文档、识别、导出和窗口检查，完成后移除了这些临时规则。
这证明该范围的离线运行，没有将它称为拔网线安装或雷蛇灵刃实机结果。

## 本轮实测与已知边界

完整证据见 [Build 86 索引](Evidence/Reliability86/README.md)及
[第五轮原始结果摘要](Evidence/Reliability86/FifthWindowsRun/Result.json)。

- 草稿窗口检查 **49/49**、手写窗口检查 **17/17**，包括统计均值 4、直方图与重开保留 9、
  重复提交/排队保存、明确导出对象、恢复副本、取消重启和占用文件失败保护。
- 原生传输/原子文件 **24/24**，实际字形/数值/刻度/PNG 检查 **122/122**。
- 安装前识别 **88/88**；安装后识别 **9/9**、原有窗口操作 **45 个事件、零问题**；
  共享 studio 在安装前后各 **120 个事件**通过。新增完整草稿/手写套件在构建目录执行，
  安装后通过逐文件摘要确认同一二进制，并独立执行原有安装版检查，没有把两个执行范围混称。
- 识别核对与修改后，原候选 `2/3`、完整 27 点笔迹、校正 `2/4` 均保留，重开精确结果为 `1/2`。
- [Mac Build 79 读取检查](https://github.com/airanluo-dot/Axiom/actions/runs/53295013882/job/165054126217)
  已通过：macOS 27.0.1 arm64 上，原版已发布 CLI/MCP 读取、编辑并保存本轮 Windows 写出的 **10 份文档**，
  原笔迹、校正记录和 `1/2` 保留。Mac 写回件在本轮原生 Windows x64 上没有重跑；Arm 上同一 x64 二进制的返回检查另计。
- 正常取消和明确重启已实测；临时移走引擎程序造成启动失败的完整 UI 注入序列仍未执行。
- 已有目标的最后一次身份检查与路径替换之间仍有一个外部重命名竞争窗口，不能宣称是按文件 ID 条件替换。
- PDF 当前使用无损栅格页面，不提供可选择的数学文本。
- Windows 11 Arm 的 x64 模拟结果单独记录，不代替原生 x64，也不阻止本测试包交付。
  [本轮 Arm 作业](https://github.com/airanluo-dot/Axiom/actions/runs/53295013882/job/165056236282)整体失败：
  Windows 11 Enterprise 10.0.26200 上安装、426 文件、后台引擎、120 个 studio 事件、9 项识别、5 个导出和卸载通过，
  但真实截图仍被 Windows 首次隐私设置页遮挡，深色快捷键检查失败，安装版交互及 Mac 返回件检查未执行。
  因此整条 workflow 显示失败，**原生 x64 主作业和 Mac 读取作业均通过**；没有放宽 Arm 断言来改成绿色。
  雷蛇实机、物理笔、高 DPI/多显示器和长期大型文档运行不在本次云端实测范围内。

![实际草稿均值为 4](Evidence/Reliability86/FifthWindowsRun/LatestDraftMean.png)

![实际校正保存重开显示 1/2](Evidence/Reliability86/FifthWindowsRun/CorrectedInkReopened.png)
