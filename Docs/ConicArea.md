# 一般二次曲线的椭圆面积

本专项对应原 GEO-006、GEO-020、GEO-033。基准为严格接续提交
`fe7709d2ad4109e2a352e4ed43984d54a2a7686e`，不修改原始 358 项范围、版本或发布门槛。

## 原始缺口与固定输入

`area(ellipse((0,0),2,1))` 已走现有面积内核。
`area(rotate(ellipse((0,0),2,1),(0,0),0))` 的恒等像是一般二次曲线，
原面积分派把它当成多边形，失去已知的有限椭圆面积。直接
`GeometryDocument.evaluate` / `GeometryMeasurements.area` 也有同一功能缺口。

[ConicArea.json](ValidationCases/ConicArea.json) 固定 35 个 CLI/MCP 请求；
新增 16 个 XCTest 方法分别覆盖共享 Math、文档模型和 Automation 路由。
首个提交只增加这些固定输入、独立参考和专属 Linux 工作流，产品 Sources 与基准相同。
真实执行结果将在对应提交完成后追加，不能把源码审阅当作复现成功。

## 独立数学参考与边界

对 Ax²+Bxy+Cy²+Dx+Ey+F=0，用 Fraction 精确计算
δ=4AC−B² 和四倍齐次行列式
H=δF+BDE−AE²−CD²。δ>0、H/δ 非零且与 A 异号才是普通实椭圆，
面积为 π√(4H²/δ³)。此参考不使用产品的中心平移计算，也不先将平方和或相消项转为浮点。

π 由 Python 测试代码中的 Machin 恒等式和交错级数计算；Decimal 220 与 300 位
各自完成整式后，两次 binary64 投影必须一致。比对不容许一 ULP 偏差。
空集、点退化、双曲线、抛物线和平行直线需要明确错误；
非零最终面积下溢到零或溢出需要范围错误。极端系数比例及中间平方根本身
不能表示、但乘 π 后可以表示的情况均保留。

Python 仅用于测试。产品仍在进程内使用现有原生数值库，不依赖 Python 运行时。
Linux 检查不能证明原生 UI、触控板、实体设备或完整几何功能已验收。

## 复现命令

```sh
python3 script/build_native_math.py --check
python3 script/verify_swiftmath.py
python3 script/test_conic_area_reference.py --self-test
swift test --parallel --filter 'ConicAreaTests|ConicAreaDocumentTests|ConicAreaOperationTests'
swift build --product axiom
swift build --product axiom-mcp
python3 script/test_conic_area_reference.py
```

## 原始失败：7dcd27ce

[真实 Linux run 52988347583](https://github.com/airanluo-dot/Axiom/actions/runs/52988347583)
已经结束，整体失败。Sources tree 为
`d4216f7ceb26dac6ed69b5547fb61afedd536bfe`，与 fe7709 相同；并未提前加入修复。

原始 XML 有 **182 个唯一方法，12 个 failure，0 error，0 skip**。
其中原 166 个控制全部通过，新增 16 个方法中 12 个失败。
35 条固定请求在 CLI 和 MCP 各 **10 通过、25 失败**，验证器未报异常。
失败覆盖恒等旋转、一般 conic 面积、共享文档属性和直接文档面积入口。
25 是固定请求数量，不能解释为 25 项独立需求或完成率。

独立参考自检 27/27 通过；原 centered affine 14、conic transform 14、
planar geometry 152、arc 24 请求及 14 个文档往返在两接口均通过。
依赖缓存实际未命中，随后从锁定依赖完成构建与校验。

[Before/Summary.json](Evidence/ConicArea/Before/Summary.json) 给出精确方法计数、
原件 SHA256 与产物元数据；同目录保留完整原日志、XML、源码身份和两接口原始 receipt。
这些都是本次未修复源码的成绩，不作为后续提交或 Mac 的结果。

## 针对性实现与复测范围

`ConicArea.swift` 使用已有 Rational/GMP 路径精确计算二次型判别式、
中心和中心处常数。只有正定或负定、非空且非点退化的实椭圆进入面积计算。
给方程乘任意非零有理比例不改变面积。近似系数按其实际 IEEE 值参与精确累积；
最终面积仍是近似 real，不把输入或结果改标成精确值。

`GeometryFunctions` 的一般 conic 面积和
`GeometryMeasurements.area` 的 quadratic 适配器委托同一内核。
现有 circle、显式 ellipse、多边形、圆弧、相交与变换实现保持原路径。

现有 `axiom_scientific_binary64` 内部新增 pi_sqrt 操作，调用锁定 FLINT/Arb 的
`arb_sqrt` / `arb_const_pi` / `arb_mul`，把 π√q 整体交给原有两端 MPFR
nearest-even 投影判据；没有新增 ABI 符号或依赖。库版本与来源仍由
[原依赖锁](../ThirdParty/native-math.lock.json) 固定。
中间半轴或平方根不先转换为 binary64；非零最终面积不能表示时明确返回 resource_limit。

资源限制沿用共享精确运算的分子/分母各 100000 位边界，以及既有标量 ABI 的
200002 字节输入、128 至 32768 位 Arb 工作精度。未获得一致的投影仍报告未收敛，
不提高容差或返回零。空集、点退化和无界曲线不冒充普通椭圆；
显式零半径 circle 的既有零面积语义保留。

`script/test_conic_area_native.py` 单独编译实际 Scientific.cpp，执行 15 条
直接 C ABI/范围/输入控制并核对已加载 GMP、MPFR、FLINT 的真实路径及 SHA256。
专属 after 还执行原 182 方法及 8 个既有科学函数方法；35 个接口请求和独立参考未改动。
产品修复提交时复测尚未产生，成功或失败原件将按对应源码另行记录。

## Combined source

The first combined run exposed one lost ULP after scaling an ellipse by −3.
The exact coefficients 1/36, 0, 1/9, 0, 0, −1 have a proportional integer
representation 1, 0, 4, 0, 0, −36. When ordinary rounding changes their ratios,
the transform now tries the existing common-scale, exact projection before
falling back to the established finite approximation for arbitrary rotations.
The initial stored measurement reply was already correct. The MCP verifier now
uses the original explicit numeric return-type declaration to unwrap its single
result field, retaining the text comparison. The 35 original requests and
expectations are unchanged. [Combined receipts](Evidence/Cloud-EllipseArea73.json)
include the initial failures and the successful combined run.

## Distinct coefficient inputs

The [alternate reference revision](Evidence/ConicArea/ReferenceRevision.json)
checks the polynomial obtained by rounding 1/36 and 1/9 independently.
Its original logs, changed fixtures and source identities remain in the
historical archive. That input is different from a common-scale projection
of the original exact dilation. The integrated suite preserves all 35 original
requests and expectations. Three additional calls inspect the scaled
coefficients, supply the independently rounded inputs explicitly and measure
their area. The two results are separated by one representable step.

- The dilation by −3 of the ellipse with semiaxes 2 and 1 gives 18π,
  rounded to 56.548667764616276.
- The typed quadratic constructed with the rounded coefficients has area
  π × 36028797018963968 / 2001599834386887, rounded to 56.54866776461628.

The checker continues to compare all numeric components exactly. An equation
for an arbitrary rotation may not admit any exactly proportional binary64
representation. The numerical backend keeps its established finite
approximation in that case.
