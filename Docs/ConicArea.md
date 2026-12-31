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
