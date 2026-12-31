# 共享精确数至 binary64 转换：只读审查

## 结论与证据边界

存在可复现的共享转换错误，影响普通函数、分布构造、混合算术和显示坐标。
既有 `Rational.roundedBinary64()` 可以作为**可抛错的计算入口**的统一转换基础，
并由调用方继续维护有限值、非零下溢、数值类型和错误代码约定。
但是不能把它用 `try?` 填入现有非抛错 `realValue/complexValue/doubleValue` 属性，
也不能只改 `requireReal` 的返回值而留下读取旧转换的下溢检查。

本次只读取源码和运行已保存的真实 Build 58 CLI/MCP，没有修改源文件或测试，
没有编译 Swift，没有修改原生依赖或构建缓存。被审查工作区为
`Axiom-conic-intersections`，HEAD `1fdc22670a1eb878d13ef4748443ddd02f82222a`；
有关转换代码与其 Build 58 基础相同。`SourceInventory.json` 记录实际文件哈希，
工作区保持干净。以下均为 Linux 运行，不是 Darwin 结论。

完整原始证据：

- `Build58-RawProbes.json`：16 个实际请求，包含版本、可执行文件、相邻资源和库的
  SHA256 清单，完整双接口 stdout/stderr 和结构化响应。
- `Build58-BypassAndDomainProbes.json`：6 个混合运算、整数域和边界请求。
- `Build58-SolverAndBudgetProbes.json`：2 个求解显示坐标与输入容量请求。

三个记录都没有传输或验证器错误，两接口逐项一致。保存的 CLI SHA256 为
`9db51992d67da3ed0a62f9d057fa1dbb3c4591f823d31aa2690c03647d73d7ac`，MCP 为
`cb5420e464d4f89b742b821fd4e220cebe6154300f11997ca0a176083527a92b`。
程序实际报告 Build 58。捕获时较新的 checkout SHA 单独保留，不被充当二进制构建来源。

## 已复现的少量关键问题

令 `q=0.9999999999999999`，其精确值是
`9999999999999999/10000000000000000`；正确的 binary64 投影为
`0x1.fffffffffffffp-1`，严格小于 1。

| 实际请求 | Build 58 实际结果 | 确定的问题 |
| --- | --- | --- |
| `complex(q,0)` | 结构化复数实部 `1` | 有理数先分别投影分子/分母，再相除，失去原分数正确舍入。 |
| `acos(q)` / `atanh(q)` | `0` / `domain_error` | 精确输入在实数定义域内部；错误投成端点分别造成零值或无穷结果拒绝。 |
| `binomialdist(1,q).pmf(0)` | `0` | 成功概率被改成 1，使本应非零的零次成功概率消失。修 inverseCDF 参数不会触及此构造入口。 |
| `uniformdist(q,1)` | `domain_error` | 两个不同且可分离的端点被改成同一个值，合法非空区间被拒绝。 |
| `complex(1e1000/(9e691+1),0)` | `non_real_result` | 正确 binary64 是 `1.1111111111111112e308`，仍有限；十进制前缀回退先计算溢出的 `10^309`。 |
| `complex((9e691+1)/1e1015,0)` | `resource_limit`、称低于 binary64 范围 | 正确 binary64 是 `1e-323`，位型为第二个正次正规数；回退先计算 `10^-324=0`。 |
| `q-cos(0)` | `0` | 混合算术直接读取 `MathValue.realValue`，绕过 `requireReal`，再次丢掉近 1 差值。 |

大数和次正规数的独立期望使用 Python `Fraction` 的精确整数比转换，并保存十六进制
IEEE 表示。对函数及概率错误，仅用输入的严格不等式和基本定义即可确认；没有用
Axiom 自己的另一个近似结果作为独立真值。

另外，`solve(x=q)` 的 `exactRoots` 保留了正确有理数，`roots` 却是 `[1]`。
这是显示投影误舍入：源码明确说明该字段是近似坐标，因此不能据此声称求解的精确
根或完整性结论错误。源头在 `NumericalCalculus.representableRoot` 的直接
`Rational.doubleValue` 读取。

## 具体调用链

`BigInteger.swift` 内 `Rational.doubleValue` 有两条路径：有限分子/分母先各自转
Double 再相除；否则取双方最多 16 个十进制前缀，再乘 `pow(10,scale)`。两条路径
都没有对**完整有理数**作一次正确舍入。`MathTypes.swift` 的 `realValue` 和
`complexValue` 直接使用它，`requireReal` 及 `binary64Underflows` 又读取该近似。

已确认的计算入口包括：

- `BuiltinFunctions` 的 `complex`、实函数、两参数 `log` 底数和机器整数转换。
- `StatisticalExpressions.distribution`：所有分布参数先由 `requireReal` 转 Double；
  `StatisticalValueBridge` 的 PDF/PMF/CDF 参数和样本桥也使用这一入口。
- `MathEngine.arithmetic` 的 `realValue/complexValue` 快速路径和独立下溢检查。
- `NumericalCalculus.representableRoot` 的显示根投影；`RationalGraphAnalysis`、
  `FunctionFeatureAnalysis`、`PlotRendering` 也有直接投影调用，尚未逐接口扩展复现。

最后一组只是源码确认的调用点，不能把它们全部标为已有失败证据。现有精确比较、
精确 floor/mod、几何谓词以及保留原有理数的求解验证不应改成先投影再判断。

## 统一转换可以保留的约定

对于 `.exact(q)` 的可抛错有限实数入口，可以先调用既有 `roundedBinary64()`，然后
使用该**同一个结果**执行范围检查：

1. 投影为非有限数时，保持原 `MathError.notReal` / `non_real_result` 语义。
2. 投影为零且原有理数非零时，保持现有 `resource_limit` 非零下溢约定。
3. 有限非零结果正常返回，保留次正规数；精确零返回零。
4. `.real` 及实部有效的显式复数保持原路径和带符号零，不把显式复数重新标为实数。
   其他已接受的回归参数/几何标量类别也须保留现有类型判断。
5. 原生转换的取消、资源耗尽或未能判定舍入错误必须传播，不能替换成 0、nil、NaN
   或旧近似值。纯 exact 运算继续返回 `.exact`，仅实际近似运算返回 `.real` 或
   `.complex`；引入可靠投影不是把所有值改成近似类型。

若只修改 `requireReal` 中提取值的一行，后面的 `binary64Underflows` 仍从旧
`doubleValue` 判断，上述可表示次正规数还是会被误拒绝。混合算术在 `requireReal`
之外也使用这一检查，必须一起审查。

现有非抛错属性无法承载取消或资源错误。计算路径应逐项迁移到共同的可抛错转换，
非抛错展示属性的契约需另外明确；不建议用吞错包装实现名义上的全局统一。

## 不能由输入投影自动修复的三个问题

### 精确域条件必须先检查原数

真实请求 `at([10,20],1+1e-30)` 返回精确 `10`；`acos(1+1e-30)` 返回 `0`。
即使正确舍入，`1+1e-30` 仍会投成 `1`。因此整数索引是否合法、实数反余弦是否
在定义域内，必须根据 `.exact` 的原值判断，不能由投影后的整数性或端点替代。

`BuiltinFunctions.integer` 当前只对“已经是整数”的 exact 值走精确分支，exact
非整数随后落入 Double 整数判定。`factorial(q)` 也因此输出了 `exact=true` 的 `1`。
修投影不能消除整个精确整数域问题；普通 approximate 实数输入的现有约定应另行保留。

### 精确对数绕过该转换

实际 `ln(q)`、`log2(q)` 都返回 `0`。`BuiltinFunctions` 的 exact 分支直接调用
`Rational.logarithmicMagnitude`，后者仍是 16 位前缀对数与十进制指数相加；近 1 时
发生精确差值丢失和相消。`roundedBinary64()` 不会自动触及这条路径。需要复用既有
MPFR 精确表达式/对数能力，对整个结果控制舍入，并保留超大、超小精确输入可求对数
的能力；不可先要求输入本身落在 binary64 有限非零范围内。

### 精确平方根必须对根式整体舍入

实际 `sqrt(9007199254740993/9007199254740994)` 的结构化值是
`0.9999999999999999`（显示文本为 `1`），正确根式舍入应为 `1`。
令 `m=1-2^-54`，精确有理比较证明输入严格大于 `m²` 且小于 1，所以其平方根
在邻近 binary64 中应舍入到 1。先正确舍入输入再调用普通 `sqrt` 仍可能双重舍入。
已有 `roundedBinary64(squareRoot:true)` 正是可复用的成熟转换路径。

## 容量契约不能悄然改变

当前 exact 表达式允许远大于 4096 位的整数。实际请求
`complex((10^5000+1)/(10^5000+3),0)` 在 Build 58 成功返回实部 1，这个投影也是
正确的近似值。现有 `roundedBinary64` 明确限制每个整数 **4096 十进制字节**，
因此直接全局替换会使这个原先可用的调用改为 `resource_limit`。

这不是使用不可靠回退的理由，但确实意味着“无行为变化的一行替换”不可成立。
需明确统一计算边界的容量设计，或另行验证成熟库支持更大输入的预算。不得吞掉该
错误后重新使用未验证前缀近似。原生 API 的 32768 位工作精度上限、取消和输入
限制已有测试，不能只为当前例子删掉保护。

## 必须保留及新增的验证

- 保留 `NativeRationalConversionTests`：nearest-even 中点、次正规相邻值、负零、
  根式先于范围投影、4096 字节拒绝和取消。
- 保留 `ArithmeticPrecisionTests`、`ExactComparisonAndSortTests`、
  `SolverDomainPrecisionTests`：exact 比较、域保护、精确舍入、mod 和原式验证。
- 保留复杂数显式类型和 signed-zero 的 `ComplexArithmeticTests`、
  `ComplexElementaryTests`，不要借共享转换合并原类型。
- 将本次保存的近 1 构造、参数端点、大数、次正规数、混合算术和真实超范围对照加入
  两接口固定参考。`complex(1e-400,0)` 应继续拒绝非零下溢，
  `complex(1e400,0)` 应继续拒绝非有限投影；这两项原始响应也已保存。
- 独立验证 exact 非整数索引/域外参数，即使它们正确舍入为合法边界也不能放行。
- 若迁移 exact 平方根/对数，分别验证根式整体舍入及对数的近 1、超大、超小输入。

本审查没有实施这些修复，也没有宣称 normal inverseCDF 的局部修复解决了共享问题。
