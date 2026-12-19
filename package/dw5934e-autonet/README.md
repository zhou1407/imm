# dw5934e-autonet（r86s-dw5934e 分支派生）

来源与许可

- 上游：`Angrtoy/dw5934e-5g-toolkit`，提交 `3dd53979099c93d18ccc9bb2bfd56fbf2f5acde`，
  目录 `openwrt/package/dw5934e-autonet`。
- 许可：MIT，原版权行见 `LICENSE`（取自 toolkit 根部 LICENSE）。

相对上游的本地改动

- 所属：适配位于 ImmortalWrt 原仓 `zhou1407/imm` 的 `r86s-dw5934e` 分支。
- `Makefile`：`PKG_RELEASE` 由上游的 1 升为 3（r2 为去掉 BPI-R4 门槛的首个派生构建，
  r3 加入默认 APN），`PKG_MAINTAINER` 改为本分支适配维护者。
- `Makefile` 的 `postinst`：删除要求 ModemManager 热插拔脚本含 BPI-R4
  `dw5934e-autonet: skip wireless interfaces` 标记的门槛，其余 enable/start 保留。
  ModemManager 1.24.0 的 `25-modemmanager-net` 并无该标记，该门槛原为 BPI-R4
  专用补丁服务，不能用于 R86S/IMM。
- 未增加 uci-defaults：IMM 的 `prepare_rootfs` 会在镜像 rootfs 阶段为已安装包中
  所有 `rc.common` 脚本创建启动链接，首次启动自动运行；运行时 `apk add` 安装则
  由 `postinst` 执行 enable/start。镜像构建后以实际 `etc/rc.d/S*` 链接复核。
- `files/etc/config/dw5934e-autonet`：默认 `apn` 从空改为中国联通 `3gnet`，
  并更新周边注释。主脚本在 APN 非空时写入 `network.cellular.apn`；显式置空
  仍表示不设置 APN、由 ModemManager 自动选择。不同的联通套餐/行业卡仍应以
  运营商提供的 APN 为准。详见 `docs/r86s-dw5934e-imm/拨号设置与双栈说明.md`。
- `files/etc/init.d/dw5934e-autonet`、`files/usr/sbin/dw5934e-autonet`、
  `files/usr/sbin/dw5934e-autonet-status` 逐字节保持上游原样；不新增 AT、FCC、
  EDL、复位或 PCI 绑定逻辑。

运行约束

- 仅面向带 MHI/WWAN/ModemManager 的 x86_64 ImmortalWrt 6.18.67 镜像（R86S/N5105）。
- 不随包携带 `.ko`、固件或专有二进制；依赖由同一构建树产出的 ABI 匹配包满足。
- 行为与本适配的硬件验证状态见仓库 `docs/r86s-dw5934e-imm/`。
