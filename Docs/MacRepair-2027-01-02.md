# Mac 修复接续记录 · 2027-01-02

## 范围与基线

- 分支：`codex/mac-reliability-20270102`；起点为当时最新 `main`：`4c5e0af50eed439592ee0cb5a8891155c7195f30`。
- 保留 Build 82 的小窗口、画布和检查器布局修复。版本元数据、发布标签、工作流及 Windows 文件均未修改；本次为源码 PR，不包含安装包发布。
- [Validation.json](Evidence/MacReliability-20270102/Validation.json) 给出最终源指纹、命令、结果、二进制摘要和验证范围；[RawLogs.zip](Evidence/MacReliability-20270102/RawLogs.zip) 保留完整 XCTest/Swift Testing XML、控制台日志、原生依赖回执及 9 套接口参考原始结果。早期通过的测试记录也保留，并明确标为已被最终运行替代。

## 已修复

1. **数学工具输入隔离**：每个高级运算保存自己的 JSON 草稿，普通计算不解析隐藏参数。改变有效输入、开始新请求或参数解析失败时，旧结果不再允许插入；迟到请求不能接管新结果。
2. **原生方程组表单**：逐行公式编辑、增删、自动或手动未知数、可选非线性初值与独立高级 JSON。复用现有 `solve.system`，精确得到 `x=4/15, y=1/15`，保留无解、无穷多解、带条件解集与局部数值候选的区别。只展示引擎实际返回的 RREF、残差和说明，没有补造完整推导。
3. **识别生命周期**：清空、重写、换图、导入笔迹、切换识别上下文或取消后，旧候选不能插入；迟到回调被输入 ID 和请求 ID 拒绝。保留的手动校正稿显示来源，须对当前输入重新确认。
4. **完整内容刷新**：二维图形、交点、追踪、三维几何、动态笔记和滑块范围按实际输入验证结果。同 revision 将 `y=x` 改为 `y=2x`，与 `y=4` 的交点由 `(4,4)` 更新为 `(2,4)`。异步图形操作、定时器、动画及空文档导入提交前也比对完整原文档。
5. **独立精度偏好**：保留 `settings.precision` 的专业模式值，新增可选 `learningPrecision` 与有效显示精度。专业 50 位经过学习模式和保存重开仍为 50 位；旧文件缺少新字段时正常读取。
6. **编辑与数据保护**：方程行和检查器控件按固定 UUID 写回，删除/重排后旧回调不会越界或写到另一对象；笔记弹窗应用前比对整篇 UTF-16 来源，阻止空选区和重复公式处的迟到修改。滑块刷新期间保留原控件，仅最新范围授权新写入。
7. **重载与导出**：已解决的外部冲突会清除旧提示；取消导出在提交前停止写盘；导出请求在保存面板打开前固定文档、格式和选择。`overwrite=false` 采用完整临时文件与排他发布，保留序列化期间新出现的同名文件或符号链接。

## 实际验证

云端 Linux 上先安装 Swift 6.2、CMake 和 m4，并构建真实 GMP 6.3.0、MPFR 4.2.2、FLINT 3.6.0、SymEngine 0.16.1，再运行：

| 检查 | 结果 |
| --- | --- |
| 最终完整 Swift 测试 | 1,702 XCTest + 76 Swift Testing；0 失败、0 错误、0 跳过 |
| 本次新增回归 | 74 XCTest + 1 Swift Testing，包含在最终完整运行中 |
| 独立精度边界 / 自然语言精度 | CLI 和 MCP 各 95 / 9 个用例通过 |
| 文件操作 / 历史文档兼容 | CLI 和 MCP 各 36 / 18 个用例通过 |
| 完整格式往返 | 60 个用例通过 |
| 定义域排除 / 多项式原始约束 / 初等图形边界 | CLI 和 MCP 各 255 / 39 / 77 个用例通过 |
| 学生输入—交点—绘图—保存—新进程重开—SVG | CLI→MCP 与 MCP→CLI 两个方向通过 |
| 原生数学 ABI 独立参考 | Python 整数、Fraction、Decimal 参考及复矩阵检查通过 |
| 静态检查 | Mac 目标语法解析、schema 镜像、SwiftMath 校验、仓库元数据和 diff 检查通过 |

`Full-final-run.json` 与每个参考检查的运行前后源指纹一致。原始记录中的 `sourceCommit` 是提交前的基线 SHA，最终被测代码以 `Validation.json` 的 `sourceFingerprint` 识别。GMP/MPFR 上游 `make check` 已通过，FLINT 仅运行 `fmpq_poly` 和 `fmpz_poly_factor`；SymEngine 上游测试未启用，未计为通过。

## 云端不能验证的部分

当前没有 macOS SDK 或 Xcode：没有执行 Mac 类型检查、真实 SwiftUI/AppKit 窗口、连续拖动与 NSUndoManager、Vision/PencilKit 实际识别、SceneKit/PDF/PNG 原生渲染。Darwin 的排他 `renamex_np` 分支只做了源码审查，Linux 的排他 `link` 路径已实际测试。未做签名、公证、发布或实体设备检查；这些不是本次提交的阻塞门槛。源码语法解析不等同于上述原生运行验证。

## 后续接手

从本分支继续，不覆盖 Windows 并行开发。当前新增状态逻辑在共享 Swift 模块中，Mac 层负责接线。可使用现有依赖环境复跑：

```bash
python3 script/build_native_math.py --check --jobs 4
swift test --jobs 2 --parallel --num-workers 2
python3 script/test_student_workflow.py --binary-dir .build/debug --output artifacts/student-workflow-next
```

参考检查的完整命令保存在 `Validation.json`；学生工作流输出目录须使用新目录。无需恢复 358 项硬性门槛，也无需等待外部 CI 全绿。合并和发布由用户另行决定。
