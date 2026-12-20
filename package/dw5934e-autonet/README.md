# dw5934e-autonet（r86s-dw5934e 分支派生）

来源与许可

- 上游：`Angrtoy/dw5934e-5g-toolkit`，提交 `3dd53979099c93d18ccc9bb2bfd56fbf2f5acde`，
  目录 `openwrt/package/dw5934e-autonet`。
- 许可：MIT，原版权行见 `LICENSE`（取自 toolkit 根部 LICENSE）。

相对上游的本地改动

- 所属：适配位于 ImmortalWrt 原仓 `zhou1407/imm` 的 `r86s-dw5934e` 分支。
- `Makefile`：`PKG_RELEASE` 由上游的 1 升为 7（r2 为去掉 BPI-R4 门槛的首个派生构建，
  r3 加入默认 APN，r4 修复 R86S 实机拨号中暴露的 `mmcli -K` 键解析和 WAN 防区查找缺陷，
  r5 补齐冷启动 WWAN 端口重报和 netifd pending 重试保护，r6 加入有上限的冷启动基带恢复，
  r7 改为从首次观察到停滞或较新的显式 `last_ifup` 计时，不依赖 autonet 先发起过拨号），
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
- `files/etc/init.d/dw5934e-autonet`、`files/usr/sbin/dw5934e-autonet-status`
  仍逐字节保持上游原样。

运行约束

- 仅面向带 MHI/WWAN/ModemManager 的 x86_64 ImmortalWrt 6.18.67 镜像（R86S/N5105）。
- 不随包携带 `.ko`、固件或专有二进制；依赖由同一构建树产出的 ABI 匹配包满足。
- 行为与本适配的硬件验证状态见仓库 `docs/r86s-dw5934e-imm/`。
