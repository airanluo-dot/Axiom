# Build 68 便携接口负载观察

源码 `861d4dd51c7971f2a048a3c1a595f844d291171a`，输入指纹 `88fecb0ded791ed14a20bf71fd86a11d695aecfce5a265d3669670dfc78fe6e7`。Linux x86_64，Swift 6.2 Debug。
每种负载轮换执行 25 次。每次启动一个全新的 CLI 进程，含读盘、计算、序列化与退出时间。
保留全部输出摘要。表中时间为毫秒，采用最邻近秩第 13、24 个观测值。内存为 wait4 的最大子进程
常驻集，单位 MiB。没有使用这些测量推算 Mac 界面帧率或启动耗时。

| 负载 | p50 毫秒 | p95 毫秒 | 最大常驻内存 MiB |
|---|---:|---:|---:|
| 1,000 个精确有理数表达式 | 1396.0 | 1722.0 | 35.4 |
| 100,000 行直方图数据 | 408.7 | 499.3 | 75.5 |
| 48 × 48 网格的三维曲面 | 1335.2 | 1642.5 | 42.6 |

每次逐一核对 1,000 个有理数分子与分母、100 个半开区间的边界和计数、2,401 个曲面顶点
的函数值以及 4,608 个三角形的索引。两个输入文档的字节在读回后不变。
初次测量时发现 Linux 子进程可能保留启动器的内存高水位。原始 Timing.json 及脚本保留作诊断，
不用其内存值估计产品占用。Isolated.json 由单独进程准备输入，每次都核对目标进程峰值高于启动器。

另在 25 个全新 MCP 会话中，发送分辨率 128 的球面请求。每个进程在初始 ping 后消耗至少
40 毫秒 CPU 时间才发出取消通知。随后的 ping 耗时 p50 为 0.2551 毫秒，
p95 为 0.4284 毫秒。继续求值 `1/3+1/6` 并关闭输入，等待未完成任务
排空和进程正常退出。自取消起至退出的上界 p50 为 4.3928 毫秒，
p95 为 5.3775 毫秒。25 次均读回精确的 `1/2`，没有已取消的网格回复。

在仓库根目录编译 Debug 版 axiom 与 axiom-mcp 后，用 Python 3.11 或更新版本和未使用过的输出文件名运行。

```sh
python3 Docs/Evidence/Cloud-Workloads68/TrialWorkloads.py --output artifacts/workloads/Timing.json
python3 Docs/Evidence/Cloud-Workloads68/CancelWorkloads.py --output artifacts/workloads/Cancellation.json
```
