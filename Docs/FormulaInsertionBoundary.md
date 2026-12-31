# 结构插入边界与用户函数语义

当前专项结果：采用 cloud ab55eba 的实现，1477341 的独立 Linux CI 已通过 23 项专项 XCTest、原 18 项及尾部生成/重开 8 次每接口校验。原生界面与全部 358 项最终验收仍 pending。下文保留各次真实失败和准备纠正历史。

## 原始缺口与固定基线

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
python3 script/test_formula_context_reference.py --skip-build
```

参考脚本要求生成证据中的实际 GitHub SHA 与 checkout 一致。workflow 使用现有固定
Actions SHA、Swift 6.2 Ubuntu 容器、原依赖锁和缓存；两项依赖检查先于 Swift。
测试断言失败不阻断独立 helper 构建/诊断，任何真实失败仍使作业失败。
XCTest 缺失或被跳过也不能通过。没有 PR、额外 Mac 构建、发布或覆盖清单修改。

后续修复限于编辑器结构边界；共享 Parser 的合法标识符、用户函数、定义域和求值
规则应保持不变。18 个原输入与期望不可降低。完整原生编辑、输入法、VoiceOver、
物理键盘及 358 项验收依旧 pending。

## 基线准备纠正（尚未作为数学复现）

首个基线提交 `a6b6f2d5c91c77bb0becd7fade841f565b8ea91a` 已触发
[run 52941396958](https://github.com/airanluo-dot/Axiom/actions/runs/52941396958)。
运行期间的交叉源码审查发现夹具同时声明 alphasqrt 与 αsqrt，而原 normalizer
会把 α 规范为 alpha；现有 defineAll 正确拒绝这种重复定义。此处准备错误必须和
目标结构插入缺陷分开，原提交/运行原样保留，不能称作已经复现公式错误。
编写此补充时该次运行仍在依赖阶段，尚无数学断言结果。

下一基线只移除重复同义的 αsqrt 声明和同值 α binding，保留对应 ASCII 定义及全部
Unicode 原输入、18 个 case ID、操作和数学期望。另根据已存在
`Docs/ValidationCases/FormulaFunctionContext.json` 的 indexed-root 契约，
root 返回 numeric，并不承诺 exact 类型；第 4 项从“必须 exact 4”纠正为
“数值必须等于 binary64 4，maxULPs=0”。输入、独立表达式和数值 4 未改，
没有放宽任何数值误差，也不为此修改产品求根实现。修复前后必须使用这版同一夹具。

## 首轮真实结果：准备失败，未进入目标编辑

[52941396958/job163908253439](https://github.com/airanluo-dot/Axiom/actions/runs/52941396958/job/163908253439)
现已结束失败。两项依赖检查和 Sources tree 一致性通过，18 个 XCTest 中原 17 个通过；
新方法在 defineAll 拒绝重复规范化名称时退出，目标结构编辑 0 次，没有生成源串。
CLI/MCP 边界脚本准确报告缺少 GeneratedCases.json，未伪造任何请求或结果。
另外，原函数上下文脚本实际只接受 --skip-build；新 workflow 错误传入 --output，
因此该独立步骤也在参数解析时退出。它不是旧互操作产品回归。

原始完整 job log、xunit、来源及失败结果永久保存在
`Docs/Evidence/FormulaInsertion-Setup/`。
夹具纠正 `9330dc6a982c0766b01bcf38e0cd6e1e4e9937b6` 的
[52942293421](https://github.com/airanluo-dot/Axiom/actions/runs/52942293421)
已执行仍未修改的产品。这一运行仍保留已发现的独立 --output 参数错误，
目标 18 个编辑/双接口诊断不依赖该参数。后续候选会调用 --skip-build 并保留
该原脚本实际默认 artifacts/formula-context 目录，不改动其现有检查。

## 数学基线：12 个结构边界失败

夹具纠正后的 [run 52942293421/job163912723123](https://github.com/airanluo-dot/Axiom/actions/runs/52942293421/job/163912723123)
已结束，实际源码为 `9330dc6a982c0766b01bcf38e0cd6e1e4e9937b6`，Sources tree 与基准
`e4c96458d692b2eab46fbf87054f5ddba0d09819` 完全相同（`29c5cd00ee50f86ab301aba567de379b65c8a897`）。
Swift 6.2.4 / Linux x86_64，实际 helpers 自报 Build 65；没有用未来版本代替。
源码指纹为 `003de434c2f8c1f32b4683a959a61bfdf543611f63a6b62434718885ab578bca`，二进制、资源及固定夹具哈希见永久原件。

18 个 XCTest 方法实际执行，既有 17 个通过；新增方法的 18 个编辑样本有 12 个
AST/值失败、6 个通过。两个实际接口分别完成全部 18 个请求，CLI 6/18、MCP 6/18，
`verificationIssues=[]`。变量前缀与 root/indexedRoot/matrix 名字被拼成另一个合法用户函数；
例如 `a=2, asqrt(t)=100` 下实际 `asqrt(9)` 返回 `100`，应为 `6`。
保留 `sqrt(t)=t+1` 的根式模板实际输出 `abuiltin(sqrt,9)`，返回 undefined_symbol；
该错误不能通过调用用户覆盖函数来掩盖。

完整 job log、实际生成源串/AST/值、CLI/MCP 原始请求回复、xunit 和来源收据保存在
`Docs/Evidence/FormulaInsertion-Before/`。Actions 产物
[18320222409](https://github.com/airanluo-dot/Axiom/actions/runs/52942293421/artifacts/18320222409)
的服务端元数据 SHA/大小也已记录；本离线环境没有另行下载归档并重算其 SHA，故不声称独立归档校验。
既有函数上下文独立脚本仍因 --output 参数错误而执行 0 次，它与上述 18 次真实接口调用分开记录。
后续修复运行须使用完全相同的 18 条输入与数学期望，并运行该旧脚本的原有 --skip-build 入口。

基线记录写入时尚未修改产品，未执行原生 UI/VoiceOver/输入法/实机验收；所有 358 项最终验收保持 pending。

## 针对性修复候选（待实际运行）

本次产品变更只在 `FormulaTree.source` 的 row 序列化：如果下一个子节点确实以
root/indexedRoot/typed matrix 结构开头，且已有源串以标识符字符或数字结尾，显式加入
乘号，防止两个不同展示节点被词法拼成一个调用名。空 caret 槽及嵌套插入 row 沿首个
非空实际结构判断；普通 atom 与 atom 仍按原规则拼接，因此原合法 `asqrt`、`f` 和
编辑中的 `ab` 不改名、不拆开。已有运算符不重复插入。没有修改共享 Parser 或 MathEngine。

结构的 `isBuiltinCall` / `functionName` 由原有模板与导入逻辑继续保留；同名用户
`sqrt` 存在时，数学根式仍序列化为 `builtin(sqrt,...)`，本次只修它与前一项的边界，
不会把根式改为调用用户覆盖函数。最终判定沿用原 18 项真实编辑生成的 AST、值及
双接口固定期望，不用期望表达式代替实际编辑结果。

写入前已核对更新的 cloud `bd90549b91e67e8387506f22bdb8e34cc4775210`：
FormulaTree、FormulaEditing、FormulaPresentationParser 三个文件与基准 blob 相同，
故不存在覆盖它们的并行修改。本候选仍在独立分支，未写 main、PR2、版本、覆盖清单或原生缓存。
workflow 另纠正旧函数上下文脚本的参数和默认产物收集位置；18 条基线夹具及新接口检查器
原样保留。候选的实际 Linux CI 结果须在下一节补证，原生 UI/实机仍未执行。

## 首次修复真实结果与同类边界追加检查

[run 52943897882/job163916621091](https://github.com/airanluo-dot/Axiom/actions/runs/52943897882/job/163916621091)
已成功，实际源码 `002d3c5392206914861e598356a61861b50f2d42`、指纹
`3719060c1e3d07471946012be65cbc17f91c8a5fa2f1beef24eb0387b60a6a88`。两项依赖检查通过，18 个 XCTest 方法全部通过；
原 18 个固定编辑样本全部恢复期望 AST 和值，CLI/MCP 各 18/18，`verificationIssues=[]`。
原夹具 SHA `cc2c8c5f6e2414812066472ab1067e79bc77a3b93b2584e2b444be931972f7b9` 和新检查器 SHA 与数学失败基线完全相同。
旧函数上下文及互操作脚本按原入口实际执行，CLI/MCP 各 10/10，无 verificationErrors。

原始 JSON 请求/回复、实际生成源串、xunit、来源及产物元数据永久保存在
`Docs/Evidence/FormulaInsertion-After18/`。JSON/XML 从实际 job log 的明确标记提取，
仅移除 GitHub 时间戳前缀（包含日志分段的 BOM），没有重新生成数学响应。
产物 [18320569950](https://github.com/airanluo-dot/Axiom/actions/runs/52943897882/artifacts/18320569950)
服务端 SHA 已记录；未声称本地独立下载校验。仍是 Linux 共享模型与接口测试，不是原生界面验收。

继续核对同一序列化边界发现：分组下标 `{a}_{1}` 会在共享 normalizer 中合并为
`a_1`；Unicode `′″‴` 会规范为标识符中的 apostrophe。只检查源串最后一个字母或数字
尚不能覆盖它们。后续将保留原 18 条夹具/期望不变，增加专属固定编辑控制，先验证这些
尾部规范化条件，不通过修改共享 Parser 或用户合法名称来处理。此处尚无追加控制的运行结果。

## 在合并源码中复现并补查相邻运算符

Linux 先在未修改的编辑器上独立生成了 18 条输入。原始 12 条失败和每条实际
语法树、值、源文均与 9330dc6 的 CI 记录相同。以 `a=2` 为例，邻接根式曾误调用
`asqrt(9)` 并返回 100。现在写入的 `a*sqrt(9)` 返回精确值 6，手动写出的调用仍为 100。

集成时把 `002d3c5` 的工作流修正和 `55f4551` 的行序列化放在一起。两种实现都能通过
原 18 个编辑用例。另用同一组新增检查对比发现，仅对命名结构加乘号时，已定义的
`f` 会捕获随后插入的分数或幂，紧贴根式的文字运算符也会被错误拼接。因此集成版本
顺序遍历行内节点，保留原子字段、空插入槽、分隔符及 `and`、`or`、`not`、
`for`、`with` 边界。它不递归调用源文序列化来寻找首个非空节点。

`python3 script/test_formula_insertion_boundary_reference.py --exercise-editor` 每次在新目录
生成真实编辑结果，核对实际提交、源指纹和测试发现，再把源串送入两个接口。macOS 上
由仓库的原生测试宿主执行。21 项本地编辑回归、18 条编辑求值、10 项上下文及四个
既有识别结果的解析均已复测。后者没有重新运行模型。详见
[本地结果](Evidence/Cloud-FormulaEdits66.json)。

## 规范化尾部的独立失败与最新并行实现整合

追加四输入的真实基线 `797b228f0f90b444dc72c00aec760e86621d8693` /
[52944841052](https://github.com/airanluo-dot/Axiom/actions/runs/52944841052) 已结束失败。
产品 Sources tree 与 002d3c5 相同，19 个 XCTest 中原 18 个通过，新方法 1 个失败；
`a_1`、`a′`、`a″`、`a‴` 后插入 root(9) 均实际调用拼接名称、返回 100，应为 6。
四个 AST/值/重新载入断言原件及失败 Swift step 已保存
`Docs/Evidence/FormulaInsertion-NormalizedBefore/`（提交 53041b1）。原 18 个接口样本及旧
10 个上下文样本在该运行仍分别全部通过。

最终修改前发现 cloud `c49e3e10305a6f07063ef75579e7ea7fa8917815` 已包含
55f4551 的 `appendRow` 实现与三个 `FormulaOperandBoundaryTests`，以及实际指纹校验和
`--exercise-editor` 入口。本分支保留完整 cloud 源码、这些新增保护及原 18 条夹具，
不覆盖成较窄的旧实现。本次仅合入四条尾部控制，并增加独立 subscript 不变和
括号/分数/已注册调用后的根式控制；产品仍与 c49e3e1 的 Sources tree 完全一致。

补充控制移到独立 `FormulaNormalizedBoundaryTests`，保留原
`FormulaInsertionBoundaryTests` 的唯一方法，因而不弱化或破坏现有 `--exercise-editor`
严格 xunit 发现检查。所有原四条失败断言与输入不变。专项 workflow 纳入原新增 operand
类及 normalized 类，校验两项新增方法实际执行，同时保留原 helper/旧上下文诊断。
合并源码的这次运行尚未执行完；不能把旧 002 的通过结果称作本次 cloud 源码结果。

### 最新 cloud 基线的测试准备失败

`2e3f09541bd62fdcd7846d5ecd8af6356b903b77` /
[run 52946057921](https://github.com/airanluo-dot/Axiom/actions/runs/52946057921)
实际测试编译失败：新增控制方法用 `Rational(value: Int)`，现有类型没有此重载。
这不是产品数学失败：XCTest 0 次，18 个新接口请求 0 次；独立原 context 脚本仍各 10/10。
原始失败步骤、来源、缺生成文件结果及有效 RunSummary 保存至
`Docs/Evidence/FormulaInsertion-CloudSetup/`。

下一基线仅将三个原期望 9、3、9 明确标注为 `MathValue.exact`，不改变数值、输入或断言。
四条规范化尾部固定用例完全不变，产品 Sources 仍须与 c49e3e1 相同。
摘要步骤另把 stdout/stderr 合入同一管道，保留失败退出状态，防止长 JSON 的日志块间
插入后续 gate 错误信息；原始此轮日志不改写，不伪造缺失的数学执行。

## 合并后的下标和撇号复测

新传入的控制在 Swift 6.2 上把 Int 传给了只接收 Int64 或 BigInteger 的 Rational。
先把这个测试实参正确转换为 Int64，未改数学期望。随后在当前产品上重现四条错误，
生成和重开各一次，经 CLI、MCP 每接口得到 8 个错误值 100。发生于下标结束的右花括号
和 Unicode 单、双、三撇号被输入规范化器转为标识符的一部分时。

在原行序列化器中保留这些结构边界后，重开时的根式和语法树均保留，两个接口
各 8/8 次给出正确值 6。原 18 个固定输入、10 项函数上下文均保留。
执行 `python3 script/test_formula_insertion_boundary_reference.py --exercise-editor`
会在新目录生成两种源文，并要求三个指定的 XCTest 方法全部实际执行、没有跳过。
[本地原始与修复后收据](Evidence/Cloud-NormalizedEdits66.json) 单独列出测试配置、计算与重开结果。

最新合并保留上述两次编译诊断与实测记录。测试最终直接携带类型明确的 MathValue.exact 期望值，避免重复转换。

### 最新 cloud 产品的真实尾部失败

更正测试类型后的 `66a19da5ff9e95d6d07b7c827d89e2aa614cfa53` /
[run 52946889229/job163926589966](https://github.com/airanluo-dot/Axiom/actions/runs/52946889229/job/163926589966)
实际完成 23 个 XCTest，22 个通过，仅原四条规范化尾部样本所在方法失败。
四条仍都生成拼接函数调用、返回 100，应为 6；独立 subscript、已有括号/分数/用户调用
及外部追加的词运算符/operand 保护都通过。实际 helpers 为 Build 66，原 18 接口检查
各 18/18、旧 10 上下文检查各 10/10；`worktreeChanges=[]`。
产品 Sources tree 与 c49e3e1 完全相同，指纹 `6c0d844229eaab4003b6fbcc8d97df6bd437b4b88857e0c70bec4e79617a5c33`。
完整四条输出、失败步骤、xunit、来源与接口原件在
`Docs/Evidence/FormulaInsertion-CloudBefore/`，没有把准备失败算作数学失败。

准备最小修复时再次检查最新 cloud，`ab55eba10caff9192146db7fb9794b39568b4af3`
已修复这些尾部，并把实际生成/重新载入源串共 8 次接口调用接入原 `--exercise-editor`。
后续直接复用该实现、Int64 测试类型修正和更强的 xunit/接口检查，不重复实现或覆盖。
专项 workflow 的 phase 需由 baseline 改为 correction，随后验证真实组合；此处尚未声称该组合通过。

## 最终采用的专项实现：复用 ab55eba

此候选的产品 Sources 和测试源完整采用 cloud `ab55eba10caff9192146db7fb9794b39568b4af3`，
没有再写另一份边界算法。四条原固定输入与对应方法的全部 AST/值/重开断言经逐字核对未变；
原 18 条 JSON 夹具也未改变。专项 workflow 仅把已过时的 baseline phase 改为 correction，
并调用现有 `--exercise-editor` 强化入口，实际检查 3 个指定方法以及四条生成/重开源串
共 8 次每接口请求。原 23 项专项 XCTest、18 条接口固定样本和旧 10 项上下文检查继续运行。

保留之前两轮真实数学失败及测试准备失败，来源和结果均独立标明。此候选尚未有自己的 CI
结果；不以其他窗口的本地收据替代它。无额外 Mac/PR/main/版本/发行操作，358 项最终验收仍 pending。

## 独立 CI 已通过，原生验收仍待执行

最终候选 `1477341b943269d37f49e7c14d5dc86f0d56e37c` 的
[run 52948148339/job163930828136](https://github.com/airanluo-dot/Axiom/actions/runs/52948148339/job/163930828136)
已成功。实际 Swift 6.2.4 / Linux x86_64，helpers 自报 Build 66，源码指纹
`1fc43b91d6827d82d94f7fcf480a4ae86137081cbc3344d9ada33e64c005a91d`，`worktreeChanges=[]`。已单独核对实际 Sources tree
`50f9a8365f1be51eb1dc2fab1dfc4294e5839845` 与 ab55eba 完全相同，没有用较旧实现替代。

23 个专项 XCTest 全部通过、无跳过；四个下标/Unicode-prime 样本的 AST、值以及重新载入
后的根式结构全部通过。`--exercise-editor` 在新目录另实际执行严格指定的三个方法，再读
它们本次生成的源串：原 18 项 CLI/MCP 各 18/18；四条尾部输入各读取生成与重开源串，
共 8 次每接口校验均通过。8 次不是 8 条不同原输入，三个重跑方法也不另算新的功能项。
旧函数上下文及互操作仍各 10/10，全部 verificationIssues/verificationErrors 为空。

原 18 条夹具哈希与最初数学失败基线保持 `cc2c8c5f6e2414812066472ab1067e79bc77a3b93b2584e2b444be931972f7b9`。
随后采用的外部检查器增加了真实编辑重跑、源指纹、严格 xunit 和额外 8 次接口检查，
没有降低原输入的数学期望。原始生成结果、完整 CLI/MCP JSON、xunit、来源及产物元数据已永久保存
`Docs/Evidence/FormulaInsertion-NormalizedAfter/`。产物
[18321958712](https://github.com/airanluo-dot/Axiom/actions/runs/52948148339/artifacts/18321958712)
服务端 SHA/大小见收据；本离线环境未独立下载归档重算 SHA。

现有 `script/run_reference_checks.py` 已登记 `--exercise-editor`，无需另加公共工作流入口。
后续统一 Mac 应运行其现有原生宿主和完整套件，继续核对真实编辑界面、键盘/输入法、VoiceOver、
排版、文档交互及全部 358 项。此次 Linux 通过只验证共享模型和接口，未声称原生 UI 或最终需求验收通过。
