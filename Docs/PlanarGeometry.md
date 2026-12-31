# 平面几何的精确构造与测量

## 构造与变换

本次按[公开几何构造与测量清单](https://help.desmos.com/hc/en-us/articles/212235786-Supported-Functions)和
[点、向量及几何变换说明](https://help.desmos.com/hc/en-us/articles/20846515614861-Vectors-and-Point-Operations)
核对功能范围。实现复用工程已有的类型化点、向量、直线、射线和角度，以及已锁定的 GMP 和 MPFR。
每个固定用例的 `expected.coverageIDs` 对应原始需求，`basis` 描述独立判据。
本节涉及 GEO-007、008、010 至 012、014、015、017、022、026 至 035。最终验收仍待完成。

[首轮原始记录](Evidence/PlanarConstructions-Build62-Before.zip) 的 SHA256 为
`ff1aa787a4f21b15cc429e09be75a4b1a60d9448c8719241672d122f9a6d76a2`。
保留 42 条初始探针、68 条独立固定参考、实际请求、完整两接口输出、原始脚本和首次类型检查失败。
检查时冻结的 Linux x86_64 Build 62 来源为
`a9f455ea7458ba9b36ae9195deb11126240af932`，源码指纹
`38a65fed4ed851a54a39ebb3f96c206cda4547510500fe52d2e88e1ad590ce6d`。
实际二进制哈希和相邻资源、动态库路径与哈希见归档的 `InitialProbe.json`。
旧版 CLI 和 MCP 各通过 **28/68** 条构造参考，验证器未报异常。
新的精确类型要求和运算符支持也计入其中，不能据此推断有 40 个独立数学缺陷。

- 角平分线曾错误排除直角平分线上的 (1,1)，因为计算半角后正弦与余弦相差一个浮点间隔。
  新实现先以有理数独立缩放两条射线。若长度比是有理数，直接保留精确方向。
  钝角使用单位方向差再转有向直角，避免接近平角时相消。长度比为无理数时使用已有外包求值器。
  正平角选取逆时针半角，奇数个整周让平分射线反向。
- 顺时针构造的普通 90° 角的补角曾显示 270°。现在普通角保留无向约定，有向角根据精确叉积
  确定需要保留的整周。镜像变换对平角单独处理主值切口，使 +180° 翻为 −180°。
- 中心 (10³⁰⁰,0) 绕原点转 90° 曾多出约 6.12×10²⁸³ 的 x 分量。整四分之一周使用精确
  角度约化。由两条射线定义的角直接从点积、叉积构造旋转，避免经过显示角度。其余角度复用
  共享标量三角函数。等距变换保留原半径，伸缩按因子绝对值改变半径。
- 图形与点的平移、与标量的伸缩沿用已有命名变换。`M*polygon(...)` 按原顶点顺序作用。
  直线与射线的矩阵像保留实际方向，方向严格映成零时返回像点。圆与弧的任意矩阵像仍明确拒绝。
  本次没有更改公共解析器或通用圆锥曲线求根。

最初独立 Swift 前端检查缺少包名，且一个可抛出的短路条件没有正确标注。已修复条件并传入包名，
复核数学模块和新增测试类型通过。集成构建与两接口复测按各自源码指纹记录在
[接续记录](DevelopmentProgress.md)。未在本独立工作树执行 SwiftPM 或原生 UI。

```sh
python3 script/generate_planar_geometry_reference.py
swift test --filter 'PlanarConstructionAccuracy|PlanarIncidence|GeometryValue|GeometryBinding|ArcGeometryOperation'
swift build --product axiom
swift build --product axiom-mcp
python3 script/test_planar_geometry_reference.py
python3 script/test_arc_intersections_reference.py
```
