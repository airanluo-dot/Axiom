# 结构插入边界与用户函数语义

## 原始缺口与未执行基线

只读审查发现：在原子字段 `a` 末尾插入平方根、填入 `9` 后，
界面结构是变量与根式并列，`FormulaTree.source` 却直接连接为 `asqrt(9)`。
在 `a=2`、合法用户函数 `asqrt(t)=100` 的上下文中，数学期望是
`a*sqrt(9)=6`，错误串会选择另一个函数。LaTeX/MathML 粘贴沿同一个编辑路径。

本专项以 cloud `e4c96458d692b2eab46fbf87054f5ddba0d09819`
为基准，保留它已经整合的原生自动保存及其他并行修复。首个提交只新增测试、
18 个固定输入/独立期望、只读双接口参考和一个限定同仓独立分支的 Ubuntu workflow；
没有修改任何产品 Sources。workflow 会先核对 baseline 的 Sources tree 与基准完全一致。
提交时尚未执行，后续必须记录真实 run、源码 SHA、指纹、原始失败和实际二进制。

## 固定输入和实际调用

`FormulaInsertionBoundaryTests` 调用产品现有 `FormulaTree.fromSource`、
`insertTemplate`、`insert`、`FormulaClipboard.importedSource`，
并用实际共享解析器和求值器断言独立表达式。一个显式运算符控制表示在原子槽内
直接键入的未完成文本，其他输入通过原有 presentation parser 载入。
固定填充只完成输入模板，没有修改产品实现或插入预期计算结果。

原始 18 个输入包括变量/多字母/Unicode 前缀、任意次根、sqrt 同名覆盖、
LaTeX/MathML、已有运算符、原合法用户调用、普通文字拼接、数字系数、
前后标识符、矩阵单元格、分子以及 typed matrix 粘贴。预期数值由正完平方/立方根、
整数四则和标量乘单位矩阵确定；用户定义的 `asqrt` 等必须只在原合法命名调用中生效。

测试在任何语义断言之前保存 `GeneratedCases.json`，包括每个实际生成的源串、
AST 描述、值/错误和源码身份。参考脚本只使用这批真实生成结果向新建 CLI/MCP
进程提交 evaluate 请求，与固定精确 scalar/matrix 期望比较，并保留完整请求和回复。
它不根据预期表达式替换生成结果，也不把共享模型运行称作原生 UI 操作。

## 执行

```sh
python3 script/build_native_math.py --check
python3 script/verify_swiftmath.py
AXIOM_FORMULA_BOUNDARY_OUTPUT="$PWD/artifacts/formula-insertion-boundary/GeneratedCases.json" \
  swift test --parallel \
  --filter 'FormulaInsertionBoundaryTests|FormulaStructuralEditingTests|FormulaFunctionContextTests|MatrixShortcutEditingTests' \
  --xunit-output artifacts/formula-insertion-boundary/tests.xml
swift build --product axiom
swift build --product axiom-mcp
python3 script/test_formula_insertion_boundary_reference.py
python3 script/test_formula_context_reference.py \
  --output artifacts/formula-insertion-boundary/FunctionContextReferenceResults.json
```

参考脚本要求生成证据中的实际 GitHub SHA 与 checkout 一致。workflow 使用现有固定
Actions SHA、Swift 6.2 Ubuntu 容器、原依赖锁和缓存；两项依赖检查先于 Swift。
测试断言失败不阻断独立 helper 构建/诊断，任何真实失败仍使作业失败。
XCTest 缺失或被跳过也不能通过。没有 PR、额外 Mac 构建、发布或覆盖清单修改。

后续修复限于编辑器结构边界；共享 Parser 的合法标识符、用户函数、定义域和求值
规则应保持不变。18 个原输入与期望不可降低。完整原生编辑、输入法、VoiceOver、
物理键盘及 358 项验收依旧 pending。
