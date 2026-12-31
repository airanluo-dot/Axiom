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
无新依赖、运行时进程或网络。GMP `mpq_set_str`/`mpq_canonicalize` 保存整个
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

## 已运行与待运行

- Linux x86_64 独立 C 检查 **61/61**，实际编译本模块与未修改的旧 Decimal
  桥，使用 `dladdr` 核对调用的 GMP/MPFR 确属指定安装；源文件及库的前后
  SHA256 一致。原始结果见 `Docs/Evidence/RationalProjection/NativeResults.json`。
- 检查包含独立 Python Fraction 最近舍入参考和 mpmath 1.3.0 的 500/650 位
  交叉参考、正负半个最小次正规、100000 位含符号输入边界、5000 位合法比值、
  旧局部 ABI 上限、无效参数、精确域错误、低预算未收敛和 flags 恢复。
- 通过 `GIT_TEST_ASSUME_DIFFERENT_OWNER=1` 实际运行，Git 元数据采用逐命令
  `safe.directory=<本仓库>`，未全局放开信任。
- Swift、实际新 CLI/MCP 和 Darwin 验证由主线程统一执行；本地 C 成绩不代表
  这些项目已经通过。Mac、原生 UI、完整产品验收均未由本模块完成。

复现命令：

```sh
python3 script/test_rational_projection_native.py --native-prefix /path/to/.native-math
```

`script/generate_rational_projection_reference.py` 仅是开发参考生成器。生产引擎
不导入 Python/mpmath；固定期望值只存在于测试，绝不传给产品计算接口。
