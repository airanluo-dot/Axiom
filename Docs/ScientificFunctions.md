# 科学函数的精确输入与实数结果

## 验证范围

固定集 [ScientificFunctions.json](ValidationCases/ScientificFunctions.json)
包含 156 个直接调用共享 `evaluate` 的用例。每个用例标注原始需求 ID。
[可执行验证脚本](../script/test_scientific_functions_reference.py)
同时向实际 CLI 和 MCP 发送相同的表达式、变量和角度模式。期望值只在收到
回复后参与核对。回执的 `byRequirement` 逐项报告两个接口的实测结果。
这些用例只提供局部自动验证，完整验收还需相应的原生交互和用户场景。

| 需求 | 覆盖的场景 |
| --- | --- |
| FN-001 至 FN-006 | 正弦、余弦、正切、余割、正割、余切，角度与弧度、极点两侧、极大角、极小非零分母 |
| FN-007 至 FN-012 | 反三角函数及别名、弧度和角度输出、精确边界内外、负参数的反余切 |
| FN-013 至 FN-018 | 双曲函数、角度模式无关性、倒数的可表示次正规尾部与零点 |
| FN-019 至 FN-022 | 指数、自然对数、常用对数、二进制对数、显式底数与 TeX 下标、接近 1 的底数 |
| FN-023 至 FN-027 | 表达式导数、用户函数撇号导数、定积分及方向、有限求和与求积、非法下标 |
| FN-028 至 FN-034 | 最小公倍数、最大公约数、带符号模运算、向上及向下取整、小数位四舍五入与符号 |
| FN-035 至 FN-040 | 整数次根、排列、组合、阶乘、绝对值、平方根，含极小、极大、负数、非整数与定义域 |

## 原始对照

冻结的 Build 61 二进制关联提交 `e2b3112fe6181ff2296c256c200a914ddcd1ee17`，
源码指纹 `4d31694119203cd88b317bdf07d5ffa5441779433339f458e9d6874ad6b3fedf`。
[原始证据](Evidence/ScientificFunctions-Build61-Before.zip) 保存 81 个探测输入、
两次固定检查的原始命令、收发文本、二进制和资源哈希。两个协议在最终固定集上
各通过 **88/156**，均无传输或验证器异常。部分不匹配属于类型或末位舍入差异。

初版固定集各通过 86/156。并行提交 `b7c24915a0e61988007f935ffe929182bd56d037`
的 `RationalProjectionTests` 明确要求负被开方数的奇数次根保持 `real` 类型。
因此仅在新增的 `FN-035-negative` 和 `FN-035-inverse` 中将输出类型要求由精确有理数
校正为二进制实数，严格要求值为 `-2` 且允许误差为 0 ULP。原始要求的数值、
幂回乘校验和所有输入均保留。两个基线的 CLI 输出逐字节一致，MCP 按请求 ID
对齐后逐字节一致。原版固定集和回执也保存在同一压缩包内。

| 表达式 | 原始两个接口的行为 | 独立参考 |
| --- | --- | --- |
| `tan(123456*180+90)`，角度模式 | 返回约 3.22×10¹⁰ | 正切极点 |
| `tan(90+1e-30)`，角度模式 | 定义域错误 | 约 −5.72958×10³¹ |
| `csc(1e-40)` | 除零 | 约 10⁴⁰ |
| `asin(1+1e-50)` | 返回 π/2 附近值 | 超出实数定义域 |
| `sech(711)`、`csch(-720)` | 返回零 | 保留非零次正规数及符号 |
| `ln(1+1e-50)` | 返回零 | 约 10⁻⁵⁰ |
| `log(1+2e-500,1+1e-500)` | 误判底数为 1 | 最终 binary64 为 2 |
| `nCr(8+1e-70,2)` | 返回 28 | 参数非整数 |
| `root(2e600,3)` | 非实数错误 | 约 1.25992×10²⁰⁰ |
| `factorial(-1+1e-30)` | 负整数错误 | Γ(10⁻³⁰) 约为 10³⁰ |

## 数值与接口边界

- 保留 [通用有理数投影](RationalProjection.md) 的 GMP/MPFR 路径，实数平方根、
  单参数对数、反正弦、反余弦以及已支持的反双曲函数继续使用其精确输入。
  原始复数、带符号零、用户函数作用域、显式内建名称与惰性条件仍由已有引擎处理。
- `BuiltinFunctions.integer` 先核对精确分母，再进行可失败的机器整数转换。
  `round(x,2)` 中从变量传入的 binary64 按位恢复为有理数再舍入。直接键入
  `2.675` 是十进制精确值，得到 2.68。对应的 binary64 变量略小于该中点，
  得到 2.67。二者采用相同的中点远离零规则。
- `ScalarElementary.root` 对界内整数次数复用 GMP 的 `nthRoot` 余数判定。
  非负完全幂可保留精确分数。负奇次根先确定符号与奇偶性，再按已有实数契约投影。
  负实偶次根保留复主值；非整次数继续将精确倒数传给共享幂运算的主值分支检查。
- `Scientific.cpp` 复用已锁定的 FLINT 3.6.0 / Arb。角度模式以有理数表示 π
  的倍数，交由 `arb_sin_cos_pi_fmpq` 约化。极点由零的实际证据判定。
  一般换底对数在一个区间内先求比，接近 1 时先精确求差，再调 `arb_log1p`。
  `arb_sech`、`arb_csch` 避开先生成溢出的双曲函数中间值。
  非整数阶乘在有理数域先形成 Γ 的自变量，再调用 `arb_gamma`。
- 新的实数桥按 128 至 32768 位逐次加倍，用 `arb_get_interval_mpfr` 取外包
  上下界。只有两端舍入到同一有限 binary64 才返回。非零下溢、溢出、无法确认
  舍入与定义域错误分别保留诊断。运行依赖和许可均继承
  [原有锁文件](../ThirdParty/native-math.lock.json)，无新增外部进程或下载。
- 已经是浮点数的绘图参数保留系统数学库路径。角度先按象限约化，再转为弧度。
  弧度模式沿用引擎中 `Double.pi` 约定，通过对该常量求余辨别可精确表示的倍数。
  已经在上游 binary64 混合运算中丢失的微小偏移无法从结果值还原。
  任意阶复数幂和全部特殊函数的高精度正确舍入仍需独立验证。

## 复核方法

[生成器](../script/generate_scientific_functions_reference.py) 只用于开发，使用
mpmath 1.3.0 分别按 750 和 1000 位十进制计算并核对最终 binary64，
另用 Python Fraction、整数运算、根式回乘和初等微积分恒等式给出参考。
常规测试读取固定 JSON，无需安装 mpmath。精确投影的实数用例严格逐位比较。
少量系统数学库、数值积分的误差上限在生成时逐项标明。非零参考禁止被舍为零。

[独立 C 验证记录](Evidence/ScientificFunctions-ABI.zip) 对应 Linux x86_64
下的 `Scientific.cpp` 和提交 `41c16aa` 的 `RationalProjection.cpp`。Clang 17
和 GCC 14.2 分别通过 94 项固定参考（66 项新桥、28 项通用投影）、14 项边界
及 94 项并发调用。`dladdr` 核对了实际的 FLINT、GMP 和 MPFR 加载位置。
另有 662 个固定种子的直接 C 调用与 mpmath 350 位参考一致。
这些独立检查未构建 SwiftPM，原始 Swift 类型检查及语法失败记录一并保留。
新二进制、Apple Silicon 与实际界面的证据应分别按集成提交记录。

```sh
python3 script/build_native_math.py --check
python3 script/verify_swiftmath.py
python3 script/test_native_math.py
python3 script/test_scientific_native.py
swift test --filter 'ExactIntegerInputTests|ScientificFunctionTests|RationalProjectionTests'
swift build --product axiom
swift build --product axiom-mcp
python3 script/test_scientific_functions_reference.py
python3 script/test_rational_projection_reference.py
```

在 macOS 27 上用 `python3 script/native_swift_test.py` 替代上面的 SwiftPM 测试
命令，保持相同的过滤参数。完整检查还要执行全量测试及所有既有独立参考。
