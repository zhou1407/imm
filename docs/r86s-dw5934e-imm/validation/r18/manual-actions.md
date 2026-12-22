# r18 人工动作与观测账本

时间：设备 UTC，括号内为本地 UTC+8（2026-12-23）。以下均为本任务人工操作或只读采样；自动守护计数与人工动作分开。

| 设备 UTC（本地） | 动作或观测 | 结果 |
|---|---|---|
| 16:23:19Z（00:23:19） | 人工 `/etc/init.d/modemmanager restart`，仅为加载新安装的规则，rc=0 | 不是 r17 的自动服务重启分支；`AF_mm-service-restart-count` 保持 2。 |
| 16:24:36Z（00:24:36） | 只读 `mmcli -K` / `ubus dw5934e status` | MM disabled 但已保留 `wwan0 (net)`, `wwan0at0 (at)`, `wwan0mbim0 (mbim)`, `wwan0qcdm0 (ignored)`；后端 `at.available=true`。AT 抓取恢复，无网络数据。 |
| 16:24:50Z（00:24:50） | 人工官方 `mmcli -m any --timeout=45 --enable`，rc=0 | 手动启用；不改 autonet 的 `AF_mm-enable-count`（保持 3）。随后 enabled/idle、注册无进展，探针失败。 |
| 16:26:26Z（00:26:26） | 人工官方 `mmcli -m any --timeout=45 --reset` #1，rc=0 | 约 16:26:45Z 起 `CRASH_LINES` 6→8，guard `reapply_count` 4→5；MM 短暂消失。 |
| 16:27:20–24Z（00:27:20–24） | 只读高频状态采样 | MM registered/home/LTE → connected；接口 up、IPv4/IPv6 地址各 1，autonet connected。 |
| 16:27:42Z（00:27:42） | 只读端口、MM、LuCI 后端与状态 | MM 仍在 registered/home/LTE，四端口含 at；但 `IF_UP=false`、V4/V6=0，autonet 旧 `connected` 尚未刷新。后端 `rat=4g` 来源 modemmanager，`at.available=true`，`signal.ok=false/unsupported`。 |
| 16:28:03Z（00:28:03） | 只读状态 | MM enabled/idle；autonet connecting/setup；无可用地址。 |
| 16:28:25Z（00:28:25） | 白名单只读官方 `mmcli --command="AT+debug?"`，rc=1 | `MobileEquipment.Unknown`；空闲态不返回遥测，不是先前缺 AT 端口的错误。 |
| 16:30:59Z（00:30:59） | 人工官方 reset #2，rc=0 | `CRASH_LINES` 8→10；后续只读可见 guard reapply 6。 |
| 16:31:59Z（00:31:59） | 只读状态 | MM registered/home/LTE，但接口仍未 up、无地址。 |
| 16:32:51Z（00:32:51） | 只读状态 | MM 已回落 enabled/idle。 |
| 16:34:11Z（00:34:11） | 人工官方 reset #3，rc=0 | 最终 `CRASH_LINES` 10→12，guard reapply 7。 |
| 16:35:11Z（00:35:11） | 只读状态 | MM registered/home/LTE、IF_UP=false。 |
| 16:35:22Z（00:35:22） | 只读 LuCI 后端 | `rat=4g`、`rat_source=modemmanager`；`at.available=true`，但 `signal.ok=false/unsupported`，无 RSRP/RSRQ/SINR/band/channel/PCI 数值。 |
| 16:35:48Z（00:35:48） | 人工普通 `ifup cellular`，rc=0 | 当时 MM 已回落 enabled/idle，未形成承载或地址；不是 reset。 |
| 16:36:22Z（00:36:22） | 最终脱敏快照 | boot `3b735832`，native/on/active，guard protecting、CPU 40°C、trips 0、reapply 7；MM enabled/idle，接口 down、V4/V6=0，`CRASH_LINES=12`。 |

说明：三次人工官方 reset 每次各增加一对 `firmware crashed` 内核日志。它们不增加 autonet 的 `AF_radio-reset-count`（全窗保持 3）；不能解读为无崩溃或自动恢复成功。一次 official enable 也不增加 `AF_mm-enable-count`（保持 3）。人工服务重启不计入 `AF_mm-service-restart-count`（保持 2）。

真实 Chrome：在后续重置窗口打开真实 LuCI 并等待 RAT 与全部数值非占位；最后一次从 16:33:42.512Z 起等待 180000ms 超时，未捕获全量数值。没有发布或复用历史截图冒充 r18 结果。
