# r14 实机人工动作与观察口径

以下均为设备本地时间 UTC+08:00，2026-12-22。只列对状态有影响或解释采样所必需的动作；连续没有写入的只读采样不逐条列为人工注入。

| 时间/阶段 | 动作/来源 | 说明 |
|---|---|---|
| 约 16:28（前段持久化） | 备份后将原 `99-pcie-mhi` 移入私有备份、整机冷启 | 经用户 persistent-native 授权。永久禁用外树自动加载，原生驱动与模块文件未改。 |
| 16:45–17:25 左右 | 只读正式采样 | 当时运行 r13；222 个样本、2396 秒窗，详见 r13 summary。不是 r14 安装后的数据。 |
| 约 17:28 以后至 17:50 | 私有备份 r14 活动状态；本地热升级 APK 到 r14 | SSH 调用以连接重置结束；随后确认设备已重启到 boot `5b67bfbb` 且 live autonet SHA 为 r14。触发源未确定，不将重启归因于特定命令。 |
| boot `5b67bfbb` | 没有人工 reset/enable；程序自动三次 enable、三次 reset | 三次均短暂连接后失效；最终预算耗尽、MM disabled、接口 down。自动 reset 产生三对 firmware crash 日志，guard 重新施加保护。 |
| 18:11:10 左右 | 用户授权的 `sync; reboot` | 目的：清除本 boot 预算并验证持久原生冷启。约 18:15:33 SSH 可见，boot `2395f85f`。 |
| 18:15–18:19 | 设备自动恢复；没有人工 reset/enable | 慢冷启约 237 秒枚举。自动守护在 uptime 385 左右请求官方 reset、396 左右 completed、448 autonet connected。`crash_lines` 0→2，guard reapply 1→2。 |
| 18:19:49 起 | 只读稳定性采集 | 约 10 秒状态样本，每 3 个样本同步做双族 ping/HTTPS。没有写路由/接口/APN、没有重启服务或模组。 |

口径：健康指 autonet connected、ModemManager connected、if_up=true、IPv4 与 IPv6 地址计数均大于 0、enabled=1。温度取主机 CPU 封装传感器；流量计数是 wwan0/接口摘要的累计值，不是公网 IP。`-` 表示计数文件未创建。相邻样本间隔受同步探测影响，最大间隔见 summary；健康跨度是采样覆盖的观察值，不是对间隔内每一毫秒的证明。
