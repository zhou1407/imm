# dw5934e-autonet（r86s-dw5934e 分支派生）

来源与许可

- 上游：`Angrtoy/dw5934e-5g-toolkit`，提交 `3dd53979099c93d18ccc9bb2bfd56fbf2f5acde`，
  目录 `openwrt/package/dw5934e-autonet`。
- 许可：MIT，原版权行见 `LICENSE`（取自 toolkit 根部 LICENSE）。

相对上游的本地改动

- 所属：适配位于 ImmortalWrt 原仓 `zhou1407/imm` 的 `r86s-dw5934e` 分支。
- `Makefile`：`PKG_RELEASE` 由上游的 1 升为 17（r2 为去掉 BPI-R4 门槛的首个派生构建，
  r3 加入默认 APN，r4 修复 R86S 实机拨号中暴露的 `mmcli -K` 键解析和 WAN 防区查找缺陷，
  r5 补齐冷启动 WWAN 端口重报和 netifd pending 重试保护，r6 加入有上限的冷启动基带恢复，
   r7 改为从首次观察到停滞或较新的显式 `last_ifup` 计时，不依赖 autonet 先发起过拨号；
   r8 在同一 IPK 内增加独立的 R86S 主机侧 runtime-PM 守护、配置与 procd 服务；
   r9 令 netifd 的 force_connection 可配置、默认关闭紧循环重试，并将请求双栈及守护设为默认；
   r10 修正连续停滞恢复的计时，75 秒门槛不再被周期性 ifup 重试推迟；
   r11 增加可选只读 AT 信号与 LuCI 启停/APN/IP 协议控制，r12/r13 增加混合恢复状态机；
   r14 增加仅针对原生驱动冷启时 MHI 滞留 READY/INVALID_EE 的一次标准 PCI function reset；
   r15–r17 增加目标内核 AT 节点仍在、MM 完整端口表漏 AT 时的有界 MM 服务重启，r16 纳入已 connected/接口 up，最终 r17 宽限 30 秒）；
  `PKG_MAINTAINER` 改为本分支适配维护者。
- `Makefile` 的 `postinst`：删除要求 ModemManager 热插拔脚本含 BPI-R4
  `dw5934e-autonet: skip wireless interfaces` 标记的门槛，其余 enable/start 保留。
  ModemManager 1.24.0 的 `25-modemmanager-net` 并无该标记，该门槛原为 BPI-R4
  专用补丁服务，不能用于 R86S/IMM。
- 未增加 uci-defaults：IMM 的 `prepare_rootfs` 会在镜像 rootfs 阶段为已安装包中
  所有 `rc.common` 脚本创建启动链接，首次启动自动运行；运行时 `apk add` 安装则
  由 `postinst` 执行 enable/start。镜像构建后以实际 `etc/rc.d/S*` 链接复核。
- `files/etc/config/dw5934e-autonet`：默认 `apn` 从空改为中国联通 `3gnet`，
  并更新周边注释。主脚本在 APN 非空时写入 `network.cellular.apn`；显式置空
  仍表示不设置 APN、由 ModemManager 自动选择。r6 新增 `option radio_recovery '1'`，
  默认启用有界冷启动恢复，设为 `0` 可关闭。不同的联通套餐/行业卡仍应以
  运营商提供的 APN 为准。详见 `docs/r86s-dw5934e-imm/拨号设置与双栈说明.md`。
- `files/usr/sbin/dw5934e-autonet`（r4，2026-12-20 R86S 实机修复）：
  - `key_from_facts()` 在比较前去掉键名末尾用于对齐冒号的空格。ModemManager 1.24.0
    的 `mmcli -K` 打印 `modem.generic.device … : 值`；上游脚本只清理了值两侧，
    没清理键尾空白，导致设备/physdev 查询为空，autonet 一直停在
    `waiting-modemmanager`。
  - 新增 `wan_zone_section()`；`ensure_firewall_wan()` 按 `option name 'wan'`
    在 `uci show firewall` 返回的 zone 中查找实际节名。ImmortalWrt 默认的
    `config zone` 是匿名节（实机为 `@zone[1]`），上游固定读取 `firewall.wan`
    会误报 `firewall-not-ready / wan-zone-missing`。仍只在已有名为 `wan`
    的 zone 中加入 `cellular`，不动其他规则，不创建新的防火墙策略。
  - 实机结果与局限见 `r86s-dw5934e-diag-20261220/修复报告-20261220.md`；
     r4/r5 不新增 AT、FCC、EDL、复位或 PCI 绑定逻辑。
- `files/usr/sbin/dw5934e-autonet`（r5，2026-12-21 冷启动修复）：
  - `report_existing_target_wwan()` 在 MHI 端口已出现、ModemManager 尚未发现模块时，
    用 `mmcli --report-kernel-event` 重报属于本 PCI BDF 的 WWAN 控制端口和网卡；
    只有所有报告成功才写一次性标记，失败可在下一轮重试。不写 sysfs、不重绑驱动。
  - `interface_up()` 接受 JSON 冒号两侧任意空白；新增 `interface_pending()`。
    `maybe_ifup()` 在 netifd 的注册/连接尝试仍为 `pending:true` 时只记录
    `connecting / netifd-setup-in-progress`，不再在 ModemManager 返回前重复 `ifup`；
    只有确认 up 才记 connected，失败且不 pending 才按已配置间隔重试。
- `files/usr/sbin/dw5934e-autonet`（r6，2026-12-21 冷启动注册停滞恢复）：
  - `radio_recovery()` 只在接口未 up、`last_ifup` 已超过 75 秒、ModemManager
    报告 `modem.generic.state=enabled`、注册为 `idle/unknown` 且没有任何接入制式时，
    调用一次 `mmcli -m <modem> --timeout=45 --reset`。这是 ModemManager 官方 D-Bus
    复位接口，会重启模块固件，不是刷机；不用厂测 AT、EDL、FCC 或 PCI 绑定。
  - 每次复位前先在 `/var/run/dw5934e-autonet` 落盘次数和时间；每启动最多 3 次、
    两次至少间隔 120 秒。已有接入制式或注册/连接正常时绝不复位；`radio_recovery=0`
    可完全关闭。恢复动作记入状态与 `logread`，不会改写 APN、PIN、模式或网络配置。
- `files/usr/sbin/dw5934e-autonet`（r7，2026-12-20 冷启动自动验证修正）：
  - 实机发现 netifd 的 `autostart` 可在 autonet 前尝试 `cellular`，所以没有
    `last_ifup` 文件；每轮 `pending:true` 时 r6 的恢复条件永远不会成立。
    r7 在连续满足“已启用、无制式、注册 idle/unknown、未 up”时，将首次观察
    时间写入 `/var/run/dw5934e-autonet/radio-stall-since`；计时锚点为该时间与
    较新的显式 `last_ifup` 的较大值。至少 75 秒才考虑复位；一旦状态不满足
    或 up 就清除该标记。每启动三次上限、120 秒冷却、`radio_recovery=0` 禁用
    与已有连接的复位保护不变。
- `files/usr/sbin/dw5934e-autonet`（r10，2026-12-21 连续停滞计时修正）：
  - r9 的 `maybe_ifup()` 每 60 秒可在未连接时刷新 `last_ifup`，而 r7 的恢复函数把
    首次停滞时间与较新的 `last_ifup` 取较大值；于是每次重试都把 75 秒门槛推后，
    停滞可无限持续却不发官方 reset。r10 只从首次连续停滞的 `radio-stall-since`
    计算 75 秒，显式 ifup 重试不再刷新恢复计时。
  - 每启动最多三次、120 秒冷却、调用前先记录尝试、官方 `mmcli --reset`、
    已注册/有接入制式/接口 up 不复位、`radio_recovery=0` 禁用及失败后不紧重试均保留。
    本次不改变 r8/r9 的电源守护、温控回退、双栈或 force_connection 默认。
  - `scripts/r86s-dw5934e/test-autonet-recovery.sh` 是隔离回归测试，替换时间、
    ModemManager、ifup、UCI 和状态目录，不会操作设备；固定了零次复位/无限重试、
    接口 up 后重新计时、已有射频保护、120 秒间隔、三次上限及阻塞失败边界。
    这是函数级模拟证据，不代替真机冷启动或长期稳定性验证。
  - 2026-12-21 在运行 r9 的 R86S 上先备份再热替换本脚本，只重启 autonet 服务。旧的持续停滞标记
    触发一次有界的官方 reset，`reset_last` 到服务更新为 connected 为 60 秒；重枚举后 guard
    重新施加 `power/control=on`。随后 105 条遥测样本中连续 90 条 connected（约 6 分 11 秒），
    两族实际 ICMP/HTTPS 经 wwan 通过，初始 IPv4 一次瞬态丢包和官方 reset 本身的固件重启列表
    保留在报告中。没有整机重启、冷启动、最终镜像刷写或长期稳定证明；详见
    [r10 连续停滞恢复实测](../../docs/r86s-dw5934e-imm/r10连续停滞恢复实测.md)。
- `files/etc/init.d/dw5934e-autonet`、`files/usr/sbin/dw5934e-autonet-status`
  仍逐字节保持上游原样。
- r8 新增 `files/usr/sbin/dw5934e-pm-guard`、`files/etc/init.d/dw5934e-pm-guard`、
  `files/etc/config/dw5934e-pm-guard`，并在 Makefile 安装、声明为 conffile、在运行时
  postinst 中 enable/start；镜像由 IMM 的 rootfs 阶段自动启用 `S65dw5934e-pm-guard`。
  它面向 R86S+DW5934E 的运行时掉线问题，仅在目标 `0000:04:00.0` 的 vendor=`0x105b`、
  device=`0xe11d/e11e` 且绑定 `mhi-pci-generic` 时，将 `power/control` 置 `on`；每秒核对，发现
  内核因复位/重枚举恢复 `auto` 时仅对这个 PCI function 重新置 `on`。停止/重启服务、SIGTERM
  或温控触发时写回 `auto`。温控读取 x86_pkg_temp（主机 CPU 封装传感器，不是模组内部温度）：
  连续两次 ≥80 °C 恢复 `auto`，须降到 ≤70 °C 且冷却 60 秒才重试；同一次服务启动最多 3 次，
  超限锁定 `safety-stopped`，需人工检查后重启该服务。传感器不可读或设备未绑定时不施加 `on`。
  `enabled=0`、停用或移除该新服务可回退主机侧策略；不改固件、NV、FCC、拨号配置或其他 PCI 设备。
  2026-12-20/21 实机 A/B、持久化、双栈与限制见 `docs/r86s-dw5934e-imm/` 的 r8 稳定性文档。

- r8/r9 的行为与实机证据边界（2026-12-20/21）：
  - 守护只是主机侧 runtime PM 策略，不修改 PCI 配置空间、MHI 驱动、模组固件、FCC/RF、IMEI/NV。
    重枚举时内核可能把 `power/control` 恢复成 `auto`，守护每秒复核并只对通过 ID/driver 校验的
    目标重新写 `on`；日志与状态记录 `reapply_count`。早期守护草案遇 `auto` 就退出导致热装重启后停止，
    最终实现已改为仅在停止旗标或温控退出，正常路径遇 `auto` 会重新施加。
  - `dw5934e-autonet` 配置新增 `iptype='ipv4v6'` 与 `force_connection='0'`；可用值分别为
    `ipv4|ipv6|ipv4v6` 与 `0|1`，非法值写 `configuration-error`，不修改 network 的对应键。
    旧安装缺少 `iptype` 时不覆盖用户已设置的 `network.<iface>.iptype`；缺少 `force_connection` 时
    兼容旧行为默认 `1`，可手动 `uci set dw5934e-autonet.main.force_connection=0`。新安装直接默认 `0`。
  - `force_connection=0` 让 netifd 的 `proto modemmanager` 在 simple-connect 失败时报告连接失败并阻止紧循环；
    它不修复模组/MBIM 错误，也不替代 guard 或恢复策略。
  - 2026-12-20 的真机验证中，冷启 guard 自动施加 `on` 并跨官方 reset 保持；一次恢复后约 21 分钟连续连接，
    IPv4/IPv6 均获得公网地址并实测 ICMP 与 HTTPS。但当晚仍出现 MBIM/注册层失联，随后数次主机整体重启，
    原因未定位。因此这是有条件的主机侧缓解与实测记录，不保证所有模组固件、运营商、温度、电源条件下长期稳定，
    也不能据此宣称 FCC、模组硬件或全部重启根因已经解决。最终实测边界、数据与回退见稳定实测报告。

运行约束

- 仅面向带 MHI/WWAN/ModemManager 的 x86_64 ImmortalWrt 6.18.67 镜像（R86S/N5105）。
- 不随包携带 `.ko`、固件或专有二进制；依赖由同一构建树产出的 ABI 匹配包满足。
- 行为与本适配的硬件验证状态见仓库 `docs/r86s-dw5934e-imm/`。

- `files/usr/sbin/dw5934e-autonet`（r12/r13，2026-12-22 混合恢复状态机；现场部分验证）：
  - r12 在 ModemManager `initializing/enabling/disabling/disconnecting/connecting` 时只等待并清陈旧计时锚点，不 ifup/enable/reset；对稳定 `disabled` 等 30 秒，之后最多 3 次 `mmcli --enable`、每次至少间隔 120 秒，计数与 reset 预算分开。
  - r13 把无注册、无接入制式且接口不 up 的 `enabled/searching` 纳入原有 75 秒连续停滞计时（每 boot 最多 3 次官方 reset、120 秒冷却，失败也先计数）。另在原生 `mhi-pci-generic` 下已有 WWAN/MBIM 节点但 MM 缺失或配对失败时，连续 90 秒后只重启 ModemManager 服务，独立每 boot 最多 2 次、180 秒冷却；不改驱动绑定或固件。`radio_recovery=0` 关闭这些恢复动作，r8/r9 守护、LuCI r3 与默认 APN/双栈不变。
  - 隔离测试 `scripts/r86s-dw5934e/test-autonet-hybrid.sh` 118 项通过，旧 `test-autonet-recovery.sh` 回归 32 项通过；最终 r13 APK 审计逐文件匹配源码/staging/rootfs。现场热装 r13 只重启 autonet，两次尝试（reset_count 1→2→3）均因 MM 返回 `Core.Unsupported` 失败，未恢复数据，也不能证明 enable 或服务重启分支在真机成功。观察期 guard 持续保护、无新增 crash 行；人工诊断后已恢复原 `mhi_q` 运行时绑定。详见[混合恢复实测报告](../../docs/r86s-dw5934e-imm/r13混合恢复状态机实测.md)。

- r14（2026-12-22，原生 MHI 启动停滞的有界恢复）：`radio_recovery=0` 时不执行以下动作。只对本适配目标 BDF、`vendor=0x105b`、`device=0xe11d/e11e`、实际绑定 `mhi-pci-generic`、无 MBIM 节点且 sysfs 下确属该 BDF 的唯一 `mhi0` 生效；必须连续 180 秒观察到 debugfs `MHI state: READY` 且 `EE: INVALID_EE` 才触发。计数、时间戳与停滞锚点分别保存；先写计数再经标准 `/sys/bus/pci/devices/<BDF>/reset` 触发一次 function reset，同一 boot 最多一次，失败也消耗预算。它不加载外树驱动，不写 `driver_override`，不重绑驱动，不写固件/NV/EFS/FCC/RF/IMEI，也不改 ModemManager 或 guard；正常 MISSION/M0、SBL 或端口已出现的枚举过程不触发。单独的内部预算不与 r10/r12/r13 的计数混用。LuCI 对等待与恢复中的新状态显示中文。隔离测试 183 项与旧 32 项回归通过，APK/rootfs 审计通过；实机结果、人工动作与限制见 [r14 原生 MHI 冷启恢复实测](../../docs/r86s-dw5934e-imm/r14原生MHI冷启恢复实测.md)。
  - 实机核验：首个装包后 boot 的三次官方 reset 都只短暂恢复，最终预算耗尽；之后按授权冷启原生栈，当前 boot 通过一次既有官方 reset 路径自动恢复双栈，2090 秒正式窗 191/191 样本保持地址、接口、MM 与 guard 健康，64 轮探测中 61 轮四项全过、3 次 IPv6 HTTPS `curl rc28` 超时而同轮两族 ping 及 IPv4 HTTPS 成功。r14 新增的冷启 PCI function reset 与 r13 的 MM 服务重启分支本轮未在现场命中，只有离线测试覆盖；官方 reset 仍会增加 crash 日志并造成短暂失联，不能据此保证长期稳定或零异常。

- r15–r17（2026-12-22，漏枚举 AT 端口的主机侧有界恢复；实机部分验证，未根治）：
  - 触发需要目标 BDF 下内核 `wwan*at*` 的 `type=AT` 仍在、实际驱动为原生 `mhi-pci-generic`、MM 有完整端口列表但事实不含 AT（值尾部为 `(at)`）。r15 仅处理未连接的 enabled/searching/registered；r16 扩展到 connected 且接口 up 的真实缺口；r17 将连续缺口的宽限缩至 30 秒。不同时直接读 AT 口，不写射频、固件、NV/EFS、驱动绑定或网络配置。
  - 连续 30 秒后先持久 `mm-service-restart-count`/`last`、清观察锚点，再调用官方 `/etc/init.d/modemmanager restart`，记 completed 或 failed；与“MM 完全缺失”路径共享每 boot 最多 2 次、冷却 180 秒，失败也耗预算。正常重枚举、AT 已识别、MM 不可用/过渡态、错误驱动/目标或关闭恢复会清锚点。其他 r10 reset 3 次/75 秒、r13 enable 3 次/30 秒、r14 MHI 初始化 180 秒不变。
  - 隔离混合测试最终 **264/0**、旧回归 **32/0**；APK/rootfs/源码逐文件审计通过，guard/ModemManager/LuCI 二进制或源码未改。最终 r17 APK 14854 字节，SHA256 `713ed81604d271ec590c41f1703394cd2790b213b67415b11c2f142e566880a1`。
  - 实机 warm 自动服务重启一次 completed（预算 1→2），后两次缺口到 exhausted 保持 2；人工三次官方 reset 才把 crash 行 6→8→10→12，不计自动预算。冷启同一 boot 自动 completed 两次（0→1→2），既有 r10 三次自动 reset 把 crash 行 0→2→4→6；即使已 connected、IPv4/IPv6 各 1，新缺 AT 仍到 exhausted，无第三次服务重启。自动动作没有自动恢复联网/AT。之后人工 restart 曾短暂恢复双栈并让页面显示 5G、来源和部分频点字段，但真实 r17 的 RSRP/RSRQ/SINR 数值检查仍失败、未留 PASS 截图，随后又 MM disabled/接口 down；r15 历史完整显示不能当作 r17 稳定通过。终态原生与 guard protecting 保住，默认配置未改，但正常拨号未恢复、任务未标完整成功。详见 [r17 漏枚举 AT 端口恢复实测](../../docs/r86s-dw5934e-imm/r17漏枚举AT端口恢复实测.md)。
