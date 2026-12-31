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

## 首次修复复测仍失败：728f8123

[run 52989990410](https://github.com/airanluo-dot/Axiom/actions/runs/52989990410)
实际执行 190 个唯一 XCTest 方法，1 failure、0 error、0 skip。
原 35 个请求为 CLI 34/35、MCP 33/35，验证器顶层无异常。
新 15 条直接 C ABI 检查、27 条独立参考控制及所有旧几何/圆弧控制通过。
这不是全过记录；完整原件保存于
[FirstAfter/Summary.json](Evidence/ConicArea/FirstAfter/Summary.json) 同目录。

唯一 XCTest 失败和两接口同名失败是负三倍伸缩的面积：原参考按理想 18π 取
56.548667764616276，实际为 56.54866776461628。
既有 conic 变换明确保留普通 binary64 系数和近似类型，1/36 与 1/9 的实际
IEEE 有理值分别是 2001599834386887/72057594037927936 与
2001599834386887/18014398509481984。其面积系数是
36028797018963968/2001599834386887，而非精确 18。
后续须直接核实返回系数并分别记录这两个数学输入，不能仅照抄产品输出改期望。

另一项只发生在 MCP 验证器：geometry.measure 按现有协议把数字放进
structuredContent 的单一 result 字段，text 仍是原数字。新 fixture 未开启既有
numericScalar opt-in，导致包装误判。修正时仍须严格核对包装、类型和文本一致，
并保留这份原始失败；当前未把它描述为产品协议已经修改或原验证器原样通过。

## 两层输入契约的验证器修正

原 35 个 case ID 和 request 全部保留。只有 negative-dilation 的参考增加明确的
stored-binary64 系数边界声明；原理想有理系数数组仍保留，并由 Fraction 独立舍入
为实际 IEEE 比值后求面积。其 π 倍系数由独立计算固定为
36028797018963968/2001599834386887，最终仍要求零 ULP 偏差。
新增第 36 个请求直接读取同一伸缩的返回值，严格核对六个系数的每个 binary64
值及近似类型。新增 Swift 方法按固定 IEEE 编码核对系数；原面积方法只改这一个
与既有输入合同不符的理想参考值，其余数学要求不变。

geometry.measure 单项启用已有 numericScalar=true 声明。复用原严格包装解析，
没有修改 MCP 产品或公共验证器。新增控制拒绝多字段、缺字段、布尔伪数字、
裸 structuredContent 数字、文本不一致，以及未显式声明 scalar 的包装。
独立参考控制从 27 项增至 40 项；它们不算产品接口执行。

[ReferenceRevision.json](Evidence/ConicArea/ReferenceRevision.json) 完整记录原/新声明、
新增请求、保持不变的 35 组输入和 34 组原 expected。
[GeometryBindings.md](GeometryBindings.md) 已补正过于泛化的精确变换描述。
数值 conic 变换缺少精确 source 元数据仍是产品范围限制，不能因本面积修复而
声称嵌套 conic 变换已完整精确。728 的原始理想参考失败与包装误判原件保持不变。

本次修正不修改任何产品 Sources。实际验证仍须来自后续专属 run。

## 实际最终复测：1f931083

[run 52991532382](https://github.com/airanluo-dot/Axiom/actions/runs/52991532382)、
job 164075063154 已 **success**。实际环境为 Linux x86_64、Swift 6.2.4。
原日志明确命中同一依赖缓存，原生依赖检查与 SwiftMath 校验仍实际运行并通过。

| 检查 | 实际结果 |
| --- | --- |
| XCTest 唯一方法 | 191/191；0 failure、0 error、0 skip |
| 面积及实际系数 CLI / MCP | 各 36/36 |
| 专属实际 C ABI | 15/15 |
| 独立 Fraction/Machin 与包装控制 | 40/40 |
| 原 centered affine / conic transform | 两接口各 14/14、14/14 |
| 原平面几何 | 两接口各 152/152 |
| 原圆弧 | 两接口各 24/24；14 个往返检查全部通过 |

191 个方法由原 166 个几何控制、17 个面积方法和 8 个既有科学函数控制构成。
原 35 个请求保留；新增请求实际返回的 conic 参数是
`[0.027777777777777776,0,0.1111111111111111,0,0,-1]`，
全部为 real，exact=false，严格匹配独立的 IEEE 期望。
恒等旋转反例现在返回 real 6.283185307179586，保存重开与共享属性读取一致。

产品 Sources tree 为
`f8e2050429f8ecdd5a8f79397fa9a85d408cdca0`，
与首次修复 728f8123 相同；最终源码指纹为
`c1d9196586ff73d0d67969cf8fdf7a9d2110efa94ff1a466ec5d9c289e0a5886`。
本证据追加仅为文档，不重新触发测试。

[After/Summary.json](Evidence/ConicArea/After/Summary.json) 汇总实际结果；
同目录保存 2,787,806 字节完整原日志、31,040 字节原 XML、
所有两接口 receipt、NativeResults、SourceIdentity 和 SourceScope。
XML SHA256 为
`c825d24c2a7aa91be530cd5da6d9576628661252c788693d82a9125ebad2bebd`。
[ReferenceRevision.patch](Evidence/ConicArea/ReferenceRevision.patch) 保留原 GitHub 差异内容；
[ReferenceRevisionBlobs.json](Evidence/ConicArea/ReferenceRevisionBlobs.json) 给出对应前后 Git blob、
原文件 SHA256 与 patch SHA256。不能把修订后的 36/36 写成原验证器原样 35/35。

主线程聚合时加入 `test_conic_area_reference.py`，
默认产物为 `artifacts/conic-area/ReferenceResults.json`；
两平台另运行 `python3 script/test_conic_area_native.py`，
默认产物为 `artifacts/conic-area/NativeResults.json`。
独立参考控制使用 `python3 script/test_conic_area_reference.py --self-test`。
本分支未修改公共 registry、Version、原覆盖矩阵或门槛。
macOS、原生 UI、实体使用和完整 GEO/358 项验收仍待统一批次。
