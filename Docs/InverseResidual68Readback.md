# 14d 复数矩阵逆组合：只读原件核验

候选 [14d86be7](https://github.com/airanluo-dot/Axiom/commit/14d86be7ee8f677a071106665881c7dc239b7566) 同时保留 Gaussian 分数消去与 9306 的有界有理块路径。本次只读核验既有 [原报告](https://github.com/airanluo-dot/Axiom/blob/14d86be7ee8f677a071106665881c7dc239b7566/Docs/Evidence/Cloud-InverseResidual68.json) 和 [原 ZIP](https://github.com/airanluo-dot/Axiom/blob/14d86be7ee8f677a071106665881c7dc239b7566/Docs/Evidence/Cloud-InverseResidual68.zip)，没有新建 CI、编译或修改产品。

ZIP 为 **272,804 字节**，SHA-256 为 `ca598cfdf1646463225222efcf0c26221a543f36bd40a80abda6826fb6673064`；22 个原成员全部逐份核对字节数和 SHA。完整映射见 [回执](Evidence/InverseResidual68-Readback.json)，未再次复制已有原件。

原 before 的两条边界测试均失败：5001 位精确比值被 cleared-coefficient 预算拒绝；1e-20 残差容差未生效。原 after XML 是 **32 + 11 条独立 XCTest**，全部零失败、错误、跳过；11 条包含原 5 条 determinant、3 条 scaling 与新 3 条 tolerance 测试。实际 rational ABI 为 42/42，Gaussian ABI 为 20 条 determinant 和 10 条 inverse 控制；CLI/MCP 各 32/32，verificationIssues 为空。

实际执行身份必须按 SourceIdentity 解释：`sourceCommit=3de04eb9b17ba9759d8042be435d6e48b6cb3c4c` 的已修改工作区，指纹 `562938ef28c2bb9b4826842028fb457ca7185f175690922d97815fed6f2fa7e7`。这不是 clean 14d 或之后 Build 69 的重跑。原修改列表和原 before XML 均保留。

只读检查未发现新的确定性假通过：MathMatrix 已把 tolerance 传入统一 inverse；正常数最终采用已认证 nearest-even 投影，其相对 rounded 值误差不超过 2^-53。逐分量充分界可推出实块矩阵左右乘积的 infinity-norm 残差界。充分界不成立时，再调用已有原输入/最终输出逐 bit 的双残差验证；不因充分条件不成立就直接拒绝数学上可达的结果。极小正容差和 subnormal 的 monomial 路径实际比较精确标量残差，源带符号零与非零范围错误继续保留。

原三个 tolerance 测试分别验证 2^-54 门槛两侧、充分界不够但真实双残差仍满足容差的非对角例，以及最小容差下的非零 subnormal。同步 FLINT 调用内部仍无协作取消点；容量预算不代表取消延迟已验收。全部 358 项与实体 Mac 验收仍 pending。
