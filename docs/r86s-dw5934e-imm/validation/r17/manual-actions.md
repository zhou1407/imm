# r17 实机人工动作与自动事件（脱敏）

观察来自设备 boot 前缀 `b51dedd0` 的同一运行周期。时间为 2026-12-22，UTC+08:00。下表人工动作不是 r17 自动恢复，不能计入自动成功次数。

| 本地时间（约） | 类型 | 动作与可核验结果 |
|---|---|---|
| 20:32 左右 | 部署 | 热装 r17，核对 live autonet SHA256 为 `f07bc6be…`；仅重启 autonet 进程以载入脚本。guard、ModemManager、LuCI 哈希未变。 |
| 20:33:15 | 人工轻量重启 | `/etc/init.d/modemmanager restart`；MM 回来后端口表恢复含 `wwan0at0 (at)`，但仍 enabled/idle。 |
| 20:35:37 | 人工官方复位 #1 | `mmcli … --reset` 成功；dmesg `firmware crashed` 行数 6→8，guard 重新施加 `power/control=on`，reapply +1。该人工复位不增加 autonet 的 radio-reset-count。 |
| 20:36:34 | 人工 enable | 复位重枚举后 `mmcli … --enable` 成功；随后 MM 注册 home LTE/5G NR，但端口事实缺少 AT。 |
| 20:36:43–20:37:14 | **r17 自动恢复** | 内核目标 AT 节点存在、MM 端口列表完整却缺 AT，连续达到 30 秒后自动重启 MM 一次。`mm-service-restart-count` 1→2，`mm-service-restart-last=1797943034`（20:37:14），观察器 20:37:16 记录 `recovering-modemmanager / modemmanager-at-port-restart-completed`。此次没有调用官方 reset 或 enable，radio-reset-count 与 mm-enable-count 仍为 3，crash 行数仍为 8。 |
| 20:39:04 | 人工官方复位 #2 | 自动重启后 MM 为 disabled，人工复位成功；crash 行数 8→10。 |
| 20:40:00 | 人工 enable | enable 成功，MM 注册后在 20:40:07 再次缺 AT。 |
| 20:40:37 左右 | **预算上限** | 新缺 AT 锚点 30 秒后进入 `modemmanager-at-port-restart-exhausted`。`mm-service-restart-count` 保持 2，不再重启；`crash_lines` 仍 10。证明确实有上限，不是持续重启风暴。 |
| 20:41:04 | 人工轻量重启 | 耗尽后人工重启 MM，非自动动作。 |
| 20:41:48 | 人工 enable | 人工 enable 后仍 enabled/idle，没有自动升级成无线复位。 |
| 20:42:46 | 人工官方复位 #3 | 人工复位成功；crash 行数 10→12，guard 再次复施加 `on`。 |
| 20:43:31–20:44:01 左右 | **已连接仍缺 AT，但预算已耗尽** | 这次重枚举自动注册并拨号，20:43:49 观察器看到 MM connected/home/5G NR、接口 up、IPv4/IPv6 各 1 个地址；但 MM 仍漏 AT，锚点为 1797943411。30 秒后再次进入 exhausted，未进行第三次服务重启；计数仍 2、crash 仍 12。 |
| 20:44:24 | 人工轻量重启 | 耗尽后人工重启 MM，连接随服务重启中断，非自动动作。 |
| 20:45:12 | 人工 enable | 人工 enable 成功，但无网络注册，仍不能显示实时无线字段。 |
| 20:46:09 | 人工受控整机重启 | 为验证冷启动后的正常遥测，发出 `sync; reboot`。此前预算只在本次 boot 有效。 |


## 冷启动周期（boot 前缀 511478d6）

以下同为 2026-12-22 UTC+08:00。运行从 20:46:09 人工受控 `sync; reboot` 开始；设备慢启约数分钟。20:52:21.712–21:05:32.806 共 273 条脱敏样本，自动事件由样本计数/状态证实，人工动作如表。自动动作不包含后段人工重启，人工重启不更新 autonet 的服务计数。

| 本地时间（约） | 类型 | 动作与可核验结果 |
|---|---|---|
| 20:46:09 | 人工受控整机重启 | `sync; reboot`，以清空每 boot 预算并验证持久原生冷启；新 boot 仍加载 r17/native。 |
| 20:52:54–20:53:13 | r10 自动官方 reset #1 | requested uptime 381→completed 391；crash 行 0→2 于 uptime 400，guard reapply 1→2。随后短暂 LTE 注册/连接窗口不足 30 秒，r17 未服务重启。 |
| 20:54:47 | r13 自动 enable #1 | enable count 0→1，completed 后仍 enabled/idle；未恢复联网。 |
| 20:55:27 | **r17 自动服务重启 #1** | 观察 20:54:57 缺 AT grace，约 30 秒后 completed；service count 0→1，last=1797944127，观察样本时间 20:55:27.324/uptime 534。自动动作未新增 reset/enable/crash 计数；重启后 MM 暂缺、再 disabled，没有自动还原 AT/网络。 |
| 20:56:50 | r13 自动 enable #2 | enable count 1→2，completed 仍 idle。 |
| 20:58:22–20:58:41 | r10 自动官方 reset #2 | reset requested 20:58:22.353/uptime709→completed 20:58:30/uptime717；crash 2→4 于 20:58:41.124/uptime728，guard reapply 2→3。 |
| 20:59:22–20:59:54 | **r17 自动服务重启 #2／达到上限** | 缺 AT 锚点 1797944362 在 uptime768 首见；约 30 秒后 20:59:53.877/uptime801 service count 1→2、last=1797944392（命令完成记时）、completed；重启后 MM 缺失/disabled，网络与 AT 未自动恢复。 |
| 21:00:45 | r13 自动 enable #3 | enable count 2→3，completed 仍 idle。 |
| 21:02:17–21:02:34 | r10 自动官方 reset #3 | reset requested 21:02:17.925/uptime945→completed 21:02:27/uptime954；crash 4→6 于 21:02:33.914/uptime961，guard reapply 3→4。 |
| 21:03:06–21:03:38 | **缺 AT 但预算 2/2 已耗尽** | 新锚点 1797944586；即使在已注册、5G NR、接口 up、双栈各有地址时仍缺 AT。21:03:37.880/uptime1025 样本已为 exhausted，service count 保持 2，无第三次重启。 |
| 21:03:52 左右 | 人工轻量 restart | 人工 `/etc/init.d/modemmanager restart`；之后 MM 重新枚举 enabled，观察器 21:04:19.434/uptime1066 看到 connected/netifd-interface-up、home 5G NR、接口 up、IPv4/IPv6 各 1。此恢复为人工动作后重枚举，不是 r17 第三次自动重启。 |
| 21:04:35 左右 | 真实 Chrome 部分验证 | uptime1079：页面 5G、AT+debug?只读来源、已连接、APN 3gnet、双栈均可见且无 AT 不可用黄条；频段/信道/PCI/带宽/中心频率文本有值检查通过，但 RSRP/RSRQ/SINR 实际数值检查失败，脚本无 PASS 截图。 |
| 21:06:28 左右 | 再次只读检查 | MM 又 disabled，autonet waiting-modemmanager/enable-recovery-exhausted；at.available=true 但 rat 空、source=modemmanager、signal.reason=unsupported。短时恢复未保持。 |
| 21:07:30.226 | 人工轻量 restart（最后尝试） | 最后一次尝试给 Chrome 留图；uptime1269 观察时 MM 空、missing-grace，未截到可验收页面。最后只读摘要 uptime1228：MM disabled、接口 down、IPv4/IPv6 各 0；native/on/runtime active、guard protecting/39°C/trips0/reapply4、crash6、reset3/3、enable3/3、service2/2。 |

冷启动结论：r17 的 2 次/boot 服务重启预算真的会被使用且用尽即停；两次 completed 没自动恢复正常联网/AT。后来双栈重现伴随人工 restart，而且最终又失联、无线字段不全。该 boot 的 guard 保护/默认配置未破坏，末态不是正常拨号。机器可读的 273 条脱敏样本和聚合见 `live-observe-r17-cold.jsonl` 与 `live-summary-r17-cold.json`。

## 解释边界

- r17 的自动分支在真实设备上确实命中一次并完成：连续 30 秒漏 AT → 服务重启 → 计数 2/2。它不等同于网络恢复，重启后仍需重枚举和重新 enable；本次自动重启后并未自动恢复双栈。
- 另外两次缺 AT 均到达统一的 2 次/boot 上限后停止。人工 reset/enable/restart 是为了继续验收和恢复现场而做，不应当作自动恢复成功；人工 restart 可能同样让 AT 缺失，不能据此断言根因已消失。
- 本周期由人工官方复位新增三对 `firmware crashed(7)/(6)` 日志（6→8→10→12）。没有观察到 r17 服务重启本身新增固件崩溃行。上游无线不稳定与 MM 枚举漏 AT 是不同层次问题，r17 只处理后者且是有界的主机工作区。
- 本地私有原始证据保留在任务工作目录 `logs/`；公开证据只包含无 SIM/设备标识、无拨号地址的遥测摘要。
