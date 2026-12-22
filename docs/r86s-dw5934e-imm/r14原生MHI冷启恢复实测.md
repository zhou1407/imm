# r14 原生 MHI 冷启恢复与持久化实测

日期：2026-12-22（设备本地时间 UTC+08:00）。对象是 R86S（N5105/x86_64）上的 Foxconn DW5934E `105b:e11d`，ImmortalWrt 6.18.67、ModemManager 1.24.0、原生 `mhi-pci-generic` / `mhi_wwan_mbim`。本轮按用户选择**持久恢复原生驱动**，修复/加强拨号恢复并测量真实稳定性。本报告不是“固件已被修复”或“永不掉线”的结论。

## 1. 结论先行

- 设备已按授权私有备份后持久恢复原生 MHI：禁用另一会话的 `pcie_mhi/mhi_q` 自动加载，只改加载配置，不改它的内核模块文件。`dw5934e-autonet` **r14** 已审计并热装；LuCI 仍 r3，主机 runtime-PM/温控守护三文件内容未变，默认 `enabled=1`、`3gnet`、`ipv4v6` 未变。最终保持原生栈，不回切 `mhi_q`。
- **离线**：canonical 混合状态机测试 **183 passed, 0 failed**，旧回归 **32 passed, 0 failed**，源码/配置检查通过；离线 Chrome 对 r14 源码页面的检查 **10 passed, 0 failed、runtimeErrors=0**。最终 r14 构建 rc=0，APK 7 个包内文件与源码、staging、rootfs 逐文件一致，审计 `FINAL_AUDIT_FAIL=0`。
- **当前 boot 已持久冷启原生并真实拨通**：本地 18:11 发起受权整机重启，新 boot 前缀 `2395f85f`。MHI 初始化比通常慢，约 uptime 237 秒完成原生枚举；首次注册停滞由自动守护执行一次官方 `mmcli --reset` 后恢复。18:19:03 的脱敏探针显示 IPv4、IPv6 各 1 地址，两族 ping 均成功、HTTPS 均 HTTP 200；guard `protecting`、control `on`、runtime `active`。这是实际恢复，不是离线预测。
- **连续稳定性实测**：本次从 2026-12-22T10:19:49Z 至 2026-12-22T10:54:39Z 每约 10 秒采样，共 191 个样本、窗口 2090 秒；按“autonet connected + MM connected + if_up + IPv4/IPv6 地址数均 >0 + enabled=1”定义，191 个健康、0 个不健康。双族探测 64 轮，其中 61 轮四项全部成功。样本覆盖的连续健康观测跨度为 2090 秒（约 34.8 分钟，占采样窗口 100.00%）。详见下文口径、探测异常次数和限制。
- **代价与反复必须公开**：装 r14 后的首个 boot `5b67bfbb` 中，原生枚举正常，随后发生三轮“连接约几十秒 → ModemManager disabled → 有界 enable/reset”，三次官方 reset 全部完成，每次短暂恢复后再次掉线，最终 reset/enable 预算均耗尽。那次 boot 的 `firmware crashed (7)/(6)` 行数累计 0→6，之后才由受权整机重启进入当前 boot。r14 专用的“冷启滞留 READY/INVALID_EE 一次 PCI reset”只在隔离测试通过，**本轮现场没有命中该分支**。
- 因此结果应准确表述为：**持久原生环境已恢复，当前 boot 自动恢复一次并完成上述稳定观测；程序能按预算恢复/停止，但不能阻止每次失效，也不能保证长期稳定或零崩溃**。历史轮次中官方 reset 的 `Core.Unsupported` 与本 boot 的成功均保留，不把条件性能力写成固定可用。

## 2. 持久恢复原生、备份与回退

持久修改之前，r13 运行在并发会话设置的 `pcie_mhi/mhi_q` 栈上；该栈下 autonet 为 `waiting-mbim-node`，没有 `/dev/wwan*`、MM modem 或蜂窝地址。本任务中的选择是 `persistent-native`，所以不再把最后状态临时改回 `mhi_q`。

- 私有备份位于设备的 `/root/r86s-native-restore-backup-20261222`（27 文件，`SHA256SUMS` 清单自身 SHA256 `8fb7745f976c05246396feab4c09cb0f910ffa6d7460ee4a39cda9f512510d73`；实际文件清单含原驱动栈、旧脚本/配置/MM 等，**不公开发布**）。
- 唯一持久驱动改动：把 `/etc/modules.d/99-pcie-mhi` 移到该备份目录下 `disabled-autoload-99-pcie-mhi`，使开机不再自动加载 `pcie_mhi`。`pcie_mhi.ko` SHA256 `5b2f712a2bdf10e3c8d3be6fff222567f34de2267ccac7538146dadc07e7181b` 与原生 `mhi_pci_generic.ko` `986bd2476bc85503c4b52408cadbb7675ad9a5199307b37fbdf63514f49a6310` 均未改。autonet 本来就在需要时 `modprobe mhi_pci_generic` 及依赖。
- 生效需要整机冷启；之后原生 MHI、ModemManager、wwan0 正常出现。最终 guard 匹配原生 driver，`power/control=on`、`runtime_status=active`、状态 `protecting`，CPU 封装温度来自主机传感器，不是模组内部温度。
- 投递 r14 前还有设备私有备份 `/root/r86s-r14-backup-20261222`（32 文件，旧 r13 活文件/状态/配置等），用于包回退。两份备份都留设备本地；公开证据不含备份内容。

### 回退

- 仅恢复驱动栈自动加载：把备份目录的 `disabled-autoload-99-pcie-mhi` 移回 `/etc/modules.d/99-pcie-mhi`，`sync` 后整机重启；不要覆盖/重装并发会话的 `pcie_mhi.ko`。届时 r14 的非原生条件不满足，不会改绑外树驱动，因此 cellular 不连接是旧栈的预期边界。
- 回退拨号程序：以 r14 私有备份及其中 `SHA256SUMS` 核对旧 r13 活文件，恢复旧脚本/配置并只重启 `dw5934e-autonet`；保留 LuCI/MM 兼容文件与 guard。若仅回退脚本而仍留原生驱动，r13 的既有行为/限制见前一份报告，不是把驱动也回退。两者不能混作一个已验证成功动作；本轮未执行回退，因为用户目标是保持原生拨号。

## 3. r14 改了什么

r14 的基础是 r10 原生驱动枚举、r11/r3 LuCI、r12/r13 保守混合恢复；本轮只做最小增量，不照搬第三方 raw AT/QMI/CFUN/掉电 ladder，也不触及固件/NV/EFS/FCC/RF/IMEI。完整实现见 [autonet 主脚本](../../package/dw5934e-autonet/files/usr/sbin/dw5934e-autonet) 的 `mhi_ready_stall()`、`mhi_initialization_recovery()`、`modemmanager_recovery()`、`radio_recovery()`、`modemmanager_service_recovery()` 和 `run_once()`。

| 情况 | r14 行为 | 边界 |
|---|---|---|
| MM 处于 initializing/enabling/disabling/disconnecting/connecting | 等 MM 自己的过渡，清陈旧锚点，不争抢 ifup/reset | 防止打断正常连接流程 |
| 稳定 `disabled` | 30 秒宽限后调用官方 `--enable` | 每 boot 最多 3 次、冷却 120 秒；先写计数/时间，失败也消耗 |
| 原生驱动、WWAN/MBIM 节点存在但 enabled/searching 且无注册、无接入制式、未 up | 连续 75 秒停滞调用官方 `--reset` | 每 boot 共享最多 3 次、冷却 120 秒，有真实注册/制式则不清连接 |
| 原生驱动且 MM 未配对服务缺失 | 连续 90 秒后仅重启 ModemManager 服务 | 每 boot 最多 2 次、冷却 180 秒；不 bind/unbind 驱动；本轮未观察到现场命中 |
| **r14 新增**：无 MBIM 节点、原生驱动已就绪，目标 BDF 的该 `mhi0` 实例在 debugfs 连续 180 秒同时为 `MHI state: READY` 和 `EE: INVALID_EE` | 二次复核后触发该 BDF 的一次标准 `/sys/bus/pci/devices/<BDF>/reset` | 每 boot 最多 1 次，失败也消耗；只允许本适配 BDF、VID 105b、DID e11d/e11e、驱动 `mhi-pci-generic`；计数损坏 fail closed；正常 MISSION/M0 或节点出现就清锚点；不重绑/写驱动文件/写固件 |

`radio_recovery=0` 仍是恢复总开关。r14 新增的独立计数为 `mhi-init-stall-since`、`mhi-init-reset-count`、`mhi-init-reset-last`，不与官方 reset/enable/MM 服务计数混用；成功后状态可为 `recovering-mhi-init` / `native-pci-function-reset-completed`，耗尽为 `waiting-mhi-init` / `native-mhi-reset-exhausted`（LuCI r3 的补丁只为中国化新状态文字，所以本轮仍有前端回归）。

默认配置仍 `enabled=1`、`apn=3gnet`、`iptype=ipv4v6`、`force_connection=0`、`allow_roaming=0`、`radio_recovery=1`、`reconnect_interval=60`；r14 只改注释/说明。源码生成物不变的部分：LuCI r3 源 JS `106f72e9169a93cbb69bd6e060038ac821fd168ab98ba47234da94b6d2ea8f06`，最小化包内 JS `25e4a03aeec9595f04c57aabd06e935bf9110f7e921a0d82b5b5ee480ccb2c1e`。r14 autonet SHA256 `89b37592eca5c154f83d361d83226418c0b60ff44a2a3ec216e4ec05a45f3dec`。

## 4. 离线、构建与包审计证据

- [混合状态机测试 183/0](validation/r14/autonet-hybrid-tests.txt)、[旧回归 32/0](validation/r14/autonet-recovery-regression.txt)：覆盖冷启 READY/EE 条件、非原生/其它 EE/MISSION/目标不匹配否决、180 秒连续计时、计数损坏 fail closed、一次预算、先写状态再 reset、旧官方恢复分支和默认值。它是模拟/函数级验证，不替代真机。
- [r14 源码配置检查](validation/r14/source-check-r14.txt) 与 [离线 Chrome 10/0](validation/r14/ui-offline-chrome-r14.txt)：只证明当前源码逻辑/状态标签和页面交互，不把合成截图当实机结果。
- [构建审计摘要](validation/r14/build-audit-summary.txt) 由本轮最终审计日志中提取无敏感绝对路径断言：构建 rc=0，7 个包文件 MATCH，r10 回归/guard/MM/LuCI 关键文件一并对源码/staging/rootfs。原始日志含本地绝对路径，只留私有。
- [r14 产物哈希](validation/r14/artifacts-r14.txt)：`dw5934e-autonet-20260830-r14.apk` 13540 字节，SHA256 `e717cb3cc52f2a7f9bf908b7612379cef7e5cbb8a7f7d48eaaaa4413779f9dcf`；最终构建 `rootfs.tar.gz` `f8ed3b02fe4c8a7ed2ee2c80c4af2a83814871e2c2a0e692f1343955cd7af0ed`；combined EFI 镜像 `9dad10b213c2e7dd8c2c0ad6263290ac1c06fe4a861ff70d9a11a68897f36d23` 只留存、**未刷写**。
- guard 三文件未改：runtime `32c64c44286d5758d7a46be7c98cdbbd8d465b7169e29648bc9807ef36a003b4`、init `2c0aafeb283d185dd5c76ee685108ca9ad580842ce1e5dadd650f1ce36562465`、config `e5db16846c0607795e3139fec2c6b9d2a4c6a05e2b5ae902d6758f191dd0111a`。完整源码哈希见 [source-hashes-r14.txt](validation/r14/source-hashes-r14.txt)。

## 5. 实机部署、失败对照与自动恢复

### 5.1 装 r14 后的首个 boot：三次有界尝试均只换来短暂连接

安装是本地 APK `apk add --allow-untrusted` 热升级 r13→r14，SSH 调用在设备自行重启后以连接重置结束；重启触发源未定位，不将其直接归因为 APK 或某条命令。新 boot 前缀 `5b67bfbb` 中已核实 live autonet SHA256 是上节 r14。`/etc/modules.d/99-pcie-mhi` 仍禁用，驱动原生；dmesg 显示启动 8.47 秒找到原生 MHI、8.49 秒三 WWAN 端口 attached；无 `mhi-init-reset-count` 或冷启停滞状态，因此不是 r14 新 PCI reset 分支触发。

随后该 boot 的自动事件（本地 2026-12-22，摘自私有脱敏摘要）：

| 本地时间/阶段 | 自动状态（只报摘要） | 代价/结果 |
|---|---|---|
| 17:54:58 初连 | autonet/MM connected、两族地址 | 短暂可用 |
| 17:55:28→17:55:59 | disabled→30 秒宽限→官方 enable completed | 仍未立即恢复 |
| 17:57:31→17:57:41→17:58:32 | reset requested/completed→再连接 | reset count 1；uptime 210.674/211.000 新增 firmware crashed(7)/(6)，guard reapply 增至 2 |
| 17:59:02→17:59:33→18:01:05→18:01:15→18:02:06 | disabled→enable completed→reset requested/completed→再连接 | reset count 2，enable count 2；uptime 424.436/424.77 再添一对 crash 行，guard reapply 3 |
| 18:02:36→18:03:07 | disabled→enable exhausted | enable 到达 3；此前 18:01 已用第三次 reset，uptime 638.334/638.65 再添一对 crash 行，guard reapply 4 |
| 随后 | autonet `waiting-modemmanager/enable-recovery-exhausted`，MM disabled、接口 down、地址 0 | 本 boot crash 行累计 6，reset/enable 预算耗尽；没有新 MM 服务重启计数 |

此窗口内三次官方 reset 均“成功返回并短暂恢复”，不是每次都能稳定。官方 reset 会重启模组固件，新增的 crash 行与恢复时间必须计入代价；自然 disabled 的更深层原因仍未定位。这个 boot 是反例，不能用当前成功窗口覆盖它。

### 5.2 受权重启与当前 boot 的一次自动恢复（非人工 reset）

18:11:10 左右执行 `sync; reboot`（用户已授权按需整机重启），约 18:15:33 SSH 可见，新 boot `2395f85f` 仍为原生驱动。冷启较慢：guard uptime 226 启动、236 生效；dmesg 在 uptime 236.877825 才报告 MHI Power on setup success，236.95–236.96 三端口出现。它这次正常进入 MISSION/M0，所以未命中 r14 的 READY/INVALID_EE 新分支。

当前 boot 自动恢复链：MM 起初缺失约到 uptime 317，autonet 进入 `waiting-modemmanager/modemmanager-missing-grace` 后自行看到 MM `disabled`，进入 `waiting-reconnect/modemmanager-disabled-grace`；约 uptime 370–380 为 `connecting/netifd-setup-in-progress`、MM enabled idle，无注册/制式/接口。自动守护在 uptime 385 左右写 `recovering-radio/modemmanager-reset-requested`；uptime 396 左右为 reset-completed；探针于 uptime 410 读到 `reset_count=1`、`reset_last=1797934672`、`crash_lines=2`、guard `reapply_count=2`，这是 r10/r13 沿用的官方 `--reset` 路径。随后 MM 重枚举，uptime 437 左右 enabling、registered/home/LTE、接口尚未 up；uptime 442 地址出现；uptime 448 autonet connected/netifd-interface-up，MM connected/home/5G NR。以停滞锚点 `1797934590` 到 reset 时间 `1797934672` 约 82 秒、reset 到服务 connected 时间 `1797934743` 约 71 秒；总约 2 分半。一次 reset 带来 `firmware crashed(7)/(6)` 两行、guard 从 auto 重新施加 `on` 一次，**不是零中断/零崩溃**。没有人工 `mmcli reset`。

恢复后只读真机探针（公开的脱敏键见 [首次恢复探针](validation/r14/fresh-boot-connected-probe.txt)）：uptime 464，`enabled=1`、主/网络 APN 3gnet、两层 `ipv4v6`、proto modemmanager；原生 MHI、control on、runtime active、guard protecting、CPU 约 35°C、trips 0、reapply 2、crash_lines 2、reset_count 1；IPv4/IPv6 各 1 地址，对应非零路由，wwan0 指定接口的 IPv4/IPv6 ping 成功、两种 HTTPS 返回 200。仅记录布尔/状态码，不发布拨号地址。

### 5.3 当前 boot 正式连续采样

探针约每 10 秒只读一次，使用设备本机接口/地址计数，不输出地址/运营商/IMEI/IMSI/ICCID 等原文。每 3 个样本做一轮 wwan0 限定 IPv4 与 IPv6 的 ping（每族 2 包）和 HTTPS 状态码探测。下表由原始脱敏 TSV 重新计算，公开 [脱敏 TSV](validation/r14/stability-r14-raw.tsv) 与 [结构化汇总](validation/r14/stability-r14-summary.json)：

- 首样本 2026-12-22 18:19:49 +0800（uptime 501），末样本 2026-12-22 18:54:39 +0800（uptime 2589）；boot 前缀 `2395f85f`，采样窗口 2090 秒。相邻间隔中位 10 秒、最小 10、最大 17 秒；探测同步执行会偶尔拉长采样间隔，因此这是周期取样而非不间断硬件记录。
- 健康定义如结论；健康 191/191 样本（100.00%），不健康 0。连续区间：2026-12-22T10:19:49Z → 2026-12-22T10:54:39Z，2090 秒（191 个健康样本，延至窗末仍健康）。只有最后一段延至窗末，应称“观测到持续健康至报告窗末”，不外推之后。
- 全程状态计数：autonet_state {"connected":191}；mm_state {"connected":191}；mm_reg {"home":191}；mm_tech {"5gnr":191}。guard 温度 34.0–39.0°C（主机 `x86_pkg_temp`，不是模组内部温度），thermal_trips 值集 0，reapply 值集 2，crash_lines 值集 2，reset_count 值集 1，enable_count 值集 -，service_restart_count 值集 -。`-` 表示对应计数/状态文件尚不存在，不是一次失败调用。
- 全程驱动/保护/配置：全部样本 pci_driver=mhi-pci-generic、power/control=on、runtime_status=active、guard_status=protecting、mode=protect、enabled=1、main/net APN 均 3gnet、main/net iptype 均 ipv4v6、net_proto=modemmanager；MHI debugfs 摘要仅有 M0/M2/M3/wake/pending 计数变化，非崩溃或重绑定证据。
- 探测共 64 轮，四项（IPv4 ping、IPv6 ping、IPv4 HTTPS、IPv6 HTTPS）全部 OK 61 轮（95.31%）；分项 IPv4 ping OK 64、IPv6 ping OK 64、HTTPS4 200 64、HTTPS6 200 61。
- **探测异常明细**：2026-12-22T10:22:03Z（本地 2026-12-22 18:22:03 +0800，uptime 633 秒）：IPv4 ping 成功，IPv6 ping 成功，IPv4 HTTPS HTTP 200（curl rc0），IPv6 HTTPS HTTP 000（curl rc28 超时）；2026-12-22T10:46:38Z（本地 2026-12-22 18:46:38 +0800，uptime 2109 秒）：IPv4 ping 成功，IPv6 ping 成功，IPv4 HTTPS HTTP 200（curl rc0），IPv6 HTTPS HTTP 000（curl rc28 超时）；2026-12-22T10:47:15Z（本地 2026-12-22 18:47:15 +0800，uptime 2146 秒）：IPv4 ping 成功，IPv6 ping 成功，IPv4 HTTPS HTTP 200（curl rc0），IPv6 HTTPS HTTP 000（curl rc28 超时）。异常轮仍保持双栈地址、MM connected 与接口 up；需区分“探测到瞬态应用层超时”和“完整四探针整轮失败”。不把任何一次异常写成“100% HTTPS”，也不外推后续网络质量。
- 采样结束后再次只读核验（[final-state-probe.txt](validation/r14/final-state-probe.txt)）：uptime 2614，enabled=1、主/网络 APN 均 3gnet/3gnet、两层协议 ipv4v6/ipv4v6、proto modemmanager；service state=connected，MM connected/home/5gnr，接口 up=true，IPv4/IPv6 各 1/1，路由计数 2/4；原生 mhi-pci-generic、control on、runtime active；guard protecting、CPU 36°C、trips 0、reapply 2；radio reset_count=1、crash_lines=2；IPv4/IPv6 ping 成功，HTTPS 状态码 200/200（curl rc 均 0）。

## 6. 结论边界与后续

1. 本轮已实现并验证的是“主机驱动持久化＋有界自动恢复＋真实采样”，不是模组固件/电源/热根因修复。当前 boot 的稳定窗与首个 boot 的迅速反复并存，说明存在启动/运行条件差异，尚不能从现有数据判定是固件、MHI、ModemManager 枚举、电源还是多因素。
2. r14 的 **冷启滞留 READY/INVALID_EE 的 PCI reset** 只通过模拟测试，本轮现场未出现该停滞；所以不可写成“r14 的新 PCI reset 已在实机成功”。现场成功的是旧有官方 reset 路径。r13 的 MM 服务缺失 90 秒重启也仍只有离线覆盖；不要夸大分支命中。
3. 自动 reset 有实际代价：新增 firmware crash 日志两行、期间失联约数十秒到数分钟、guard 重建；预算耗尽后程序不再无限重试是设计目标而非网络恢复。正式窗为轻量双族探测，不包含长时大流量、连续 AT 轮询、主动断网/拔卡注入或长时间烤机；不能据此外推重载/长时间稳定或其它运营商/模块变体。
4. 后续若继续，建议先保留这一原生基线，围绕失败 boot 与成功 boot 的 MHI/MBIM/ModemManager 枚举差异做只读对照，避免增加复位次数或采用未经审查的 raw QMI/EFS/固件写入。是否放宽预算、增加哪种降级必须另行评审/授权并先离线测试。

## 7. 交付、公开证据与复现清单

- [SHA256SUMS](validation/r14/SHA256SUMS) 对本目录公开文件（不含自引用清单）逐一校验。设备私有备份、私有原始日志、含现场小区标识/拨号地址的截图不进公开仓；本地交付包只带此报告副本、脱敏验证证据、APK 和哈希。
- [r13 正式采样汇总](validation/r14/stability-r13-summary.json) 是上一轮 **r13 运行状态**的额外证据，不是 r14 采样：222 样本、2396 秒窗口、健康 202（90.99% 样本），采样覆盖的健康区间 743＋1442＝2185 秒，占窗 91.19%；74 轮探测 67 轮全成功，7 个失败轮均在约 08:58:23Z–09:01:24Z 的掉线期；一次持续失效由官方 enable/reset 恢复，reset 代价 crash 行 0→2。期间存在未恢复的失联窗，且采样结束后又掉线，故不能称连续 30 分钟无中断。公开的是脱敏 JSON，不是原始私有日志。
- 复现静态/离线：规范源码树运行 `scripts/r86s-dw5934e/test-autonet-hybrid.sh`、`test-autonet-recovery.sh`、`check-source.sh`；页面依赖的离线自动化不是完整 Chrome 依赖的开箱脚本，公开结果与合成输入说明只作证据，不执行第三方脚本。
- 实际部署：验 APK 哈希后 `apk add --allow-untrusted`，live 核对 autonet SHA：`89b37592...`。本轮未刷最终整机镜像；驱动持久化回退见第 2 节。设备最终保留原生 MHI、r14 和默认配置；任何临时已上传探针/采样脚本最终清理，仅设备本地私有备份保留。
