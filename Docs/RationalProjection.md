# 精确有理数到 binary64 的计算边界

本模块接续同一仓库 `68abc1225b387a9d13805b3c46ac63ed0c1fb338`，
分支 `codex/rational-projection-20261231`。它修复已观察到的精确源首次近似丢失，
不是科学计算、全部 358 项需求或 Beta 发布验收。

## 原始问题

Build 58 的实际 CLI/MCP 把精确 `0.9999999999999999` 转成了 `1`。
原 `Rational.doubleValue` 分别近似大整数分子/分母后相除；后备路径又以各自
对数之差计算比值。它会在接近 1、有限大比值及可表示次正规值处先丢失信息。
已复现的受影响调用包括 `complex`、混合运算、`requireReal`、求解器的
`roots` 显示坐标，以及独立使用对数前缀的 `ln`/`log2` 和整式平方根。
精确 `exactRoots` 或精确比较正确不等于其机器可读近似坐标正确。

正确投影仍不能代替精确域判定。例如 `1+1e-30` 舍入成 1，不能据此允许
`acos` 或非整数列表索引。接近边界的逆函数也不能先舍入源参数后再求值。

## 新桥和既有成熟依赖

`Sources/CNativeMath/RationalProjection.cpp` 使用工程已经固定的 GMP/MPFR，
无新依赖、运行时进程或网络。GMP `mpz_set_str` 分别读取分子和分母，
再由 `mpq_canonicalize` 保存整个
有理数；MPFR `mpfr_set_q` 的向下/向上舍入形成包含精确源的区间。
`sqrt`、`log`、`log2`、`log10`、`asin`、`acos`、`acosh` 和 `atanh` 直接对该区间
使用对应 MPFR 函数。递减的 `acos` 交换两端；度数转换在区间内完成，包含
定向舍入的 π 界。只有两端舍入到相同 binary64（含零符号）才成功。

来源、固定版本及构建见 `ThirdParty/native-math.lock.json` 和
`Docs/NativeMathLibraries.md`；采用既有 GMP 6.3.0 / MPFR 4.2.2。
接口语义对应 [MPFR 4.2.2 官方手册](https://www.mpfr.org/mpfr-4.2.2/mpfr.html)
中的 Assignment Functions、Rounding、Transcendental Functions 和
Exception Related Functions。
没有自行实现通用超越函数或整数算法。

通用接口保留普通精确表达式的 **100000 个十进制绝对值数字**预算；可选
正负号不计入位数。128 至 1048576 位的逐次加倍工作精度是有限预算；耗尽
返回 `INDETERMINATE`，不会用 0 或旧近似代替。MPFR flags 保存后恢复，不改
进程默认精度或指数范围。Swift 在原生调用前后检查取消并传播资源错误。

现有 `axiom_rational_binary64` / `Rational.roundedBinary64` 的 4096 字节局部
ABI 完全保留。新的 `Rational.binary64` 面向普通计算路径，可处理已经合法的
5000 位比值。底层投影返回 IEEE 零/无穷值；调用者继续应用自身的范围契约，
例如 `requireReal` 对非零精确源下溢报告资源错误，对溢出报告非实数错误。
非抛错 `doubleValue`、`realValue`、`complexValue` 作为旧便利属性保留签名，
不作为新计算路径的准确性接口。

## 共享引擎和机器结果

`MathValue.projectedReal` / `projectedComplex` 是抛错的统一投影入口。
`requireReal`、混合实数/复数算术、原来直接使用 Rational 便利属性的求解器
坐标、图形关键点、几何归一化、级数/极限显示值等计算调用已迁移到该入口。
精确与精确的四则和整数幂保持原路径。混合比较继续以精确数表示 binary64
操作数进行比较，不能用相邻浮点值代替精确相等关系。

`integer` 在投影前拒绝精确非整数；逆三角/双曲函数在 GMP 有理数源上判域，
随后整式求值。普通 `sqrt` 保留精确完全平方数结果，其余精确输入的整个平方根
直接投影。`ln`/`log2`/`log10` 不再以分子和分母的对数前缀相减；负实数的
对数仍使用原主值虚部，显式复数及其带符号零仍走已有复数引擎。

精确概率先判定 `[0,1]`。严格内部概率若在 binary64 变成端点，或两个不同
精确均匀分布端点无法分离，返回资源错误，避免伪称退化概率或错误定义域。
既有 `geodist(0)` 行为保留。二项 PMF 的 `n=0` / `n=1` 分别采用退化分布和
Bernoulli 恒等式；其他二项、正态等数值实现不变。

`nthroot` 的奇整数分支从精确次数判断，并将精确倒数保留到幂运算。精确
非整数指数若在负实底数处被投成整数，当前 binary64 复数引擎无法保留主值
分支，此时明确报告资源错误；没有伪造非零虚部或冒充实整数幂。这仍是一个
精度能力边界，不代表已完成任意高精度复数幂。

其他一般超越函数仍有自身的 binary64 参数/实现边界；本模块不声称它们都
已实现完整精确源正确舍入。非整数 `factorial` 保持近似 Gamma 计算类型，
没有扩展为任意高精度 Gamma 求值。

## 已运行与待运行

- Linux x86_64 独立 C 检查 **61/61**，实际编译本模块与未修改的旧 Decimal
  桥，使用 `dladdr` 核对调用的 GMP/MPFR 确属指定安装；源文件及库的前后
  SHA256 一致。原始结果见 `Docs/Evidence/RationalProjection/NativeResults.json`。
- 检查包含独立 Python Fraction 最近舍入参考和 mpmath 1.3.0 的 500/650 位
  交叉参考、正负半个最小次正规、100000 位含符号输入边界、5000 位合法比值、
  旧局部 ABI 上限、无效参数、精确域错误、低预算未收敛和 flags 恢复。
- 通过 `GIT_TEST_ASSUME_DIFFERENT_OWNER=1` 实际运行，Git 元数据采用逐命令
  `safe.directory=<本仓库>`，未全局放开信任。
- 保存的真实 Build 58 helpers 对新固定机器参考为 CLI **12/45**、MCP
  **12/45**。33 个失败包含数学值、类型、精确域和诊断文字要求，不能都
  计为新数学功能。完整输入、stdout/stderr、版本、二进制和相邻资源指纹见
  `Docs/Evidence/RationalProjection/Build58-ReferenceBefore.json`。
- Build 58 二进制 SHA256：CLI
  `9db51992d67da3ed0a62f9d057fa1dbb3c4591f823d31aa2690c03647d73d7ac`；MCP
  `cb5420e464d4f89b742b821fd4e220cebe6154300f11997ca0a176083527a92b`。
  保存时的源码工作区 SHA 与二进制基准分别记录，不把当前 verifier 提交
  当作旧 helpers 的编译来源。
- 最初审计的三个 raw probes 文件原样保留于同一证据目录。补充
  `Build58-BernoulliAndRootBefore.json` 记录正确 binary64 `p=nextDown(1)`
  的实际 Bernoulli PMF 为 `0x1.0000000000003p-53`，距恒等式参考
  `0x1.0000000000000p-53` 正好 +3 ULP；亦保留原本正确的非整数根式
  复数类型对照，防止修投影时引入错误实根。
- Swift、实际新 CLI/MCP 和 Darwin 验证由主线程统一执行；本地 C 成绩不代表
  这些项目已经通过。Mac、原生 UI、完整产品验收均未由本模块完成。

复现命令：

```sh
python3 script/test_rational_projection_native.py --native-prefix /path/to/.native-math
python3 script/test_rational_projection_reference.py --binary-dir .build/debug
swift test --filter 'RationalProjectionTests|RationalProjectionCancellationTests|RationalProjectionOperationTests'
```

上述 Swift 命令由主线程统一执行；本模块未另起并行构建。全量测试、旧复数
参考、精度/几何/求解/统计参考也必须回归，独立固定集不替代完整测试。

`script/generate_rational_projection_reference.py` 仅是开发参考生成器。生产引擎
不导入 Python/mpmath；固定期望值只存在于测试，绝不传给产品计算接口。


## Root integration checkpoint

The first integrated Linux Swift run now passes all12 targeted XCTest methods;
the actual current CLI/MCP each pass45/45 fixed cases. Two array-literal syntax
errors in tests were corrected to `Double(1).nextDown`, preserving the expected
value and original compiler logs. `Docs/Evidence/Build61-TargetedResults.json`
records these exact source associations. Full shared regression, Darwin and
relocated product checks remain pending at this checkpoint. The native ABI
verifier uses Darwin `-dynamiclib` and Linux `-shared` explicitly.


The complete integrated Linux sequence now also passes977 XCTest,65 Swift
Testing and24 executable reference suites at the fingerprint recorded in
`Docs/Evidence/Build61-ReferenceResults.json`. Native Mac/UI and full-scope
acceptance are still pending; the prior module-only caveats remain applicable.
