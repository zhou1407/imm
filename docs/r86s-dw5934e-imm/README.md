# r86s-dw5934e-imm：R86S + DW5934E 的 ImmortalWrt x86_64 适配

本适配位于 **ImmortalWrt/IMM 原仓库 `zhou1407/imm` 的新分支 `r86s-dw5934e`**，基线是上游 `master` 的提交 `17ab03e3fba56debc927a54911b451a03331c5d9`（ImmortalWrt/IMM 6.18.67，2026-12-15）。相对基线该分支**只新增文件**，不修改 `master` 或 `photonicat2`。适配对象：**R86S（Intel N5105，x86_64）** 与 **Foxconn DW5934E / T99W640 / Qualcomm SDX72**（PCIe MHI，`105b:e11d` eSIM 或 `105b:e11e` 非 eSIM），用于替换原 FM350（MediaTek T7xx）模块。

> **当前状态（2026-12-20）**：本仓库已完成源码、静态/补丁检查和本地 x86_64 镜像构建；并已在 R86S + DW5934E 实物上完成真实拨号与 IPv4 数据验证。最初 r3 镜像于 2026-12-19 刷入；12-20 对实机备份后热装迭代的 autonet **r7** 修复并验证冷启动自动拨号，最终镜像 **r7**（ext4/squashfs）已构建审计但未整机重刷入，设备 APK 数据库仍记录 r3、运行脚本为 r7。没有改模块固件、IMEI、NV 或 FCC。详见[实机验证与 r7 自动恢复](实机验证与r7自动恢复.md)；历史构建与静态检查见[构建与验证](构建与验证.md)，真机步骤见[换卡验收清单](换卡验收清单.md)。

## 交付内容

| 文件 | 内容 |
|---|---|
| [适配技术报告](适配技术报告.md) | 硬件/驱动链、IMM 基线现状、差异、补丁理由、控制面、风险与未验证项 |
| [拨号设置与双栈说明](拨号设置与双栈说明.md) | 联通默认 `3gnet`、LuCI 实际页面与参数、autonet/network 两层配置、IPv4/IPv6 源码证据、IMEI 只读边界 |
| [构建与验证](构建与验证.md) | 构建命令、工具链/环境、静态检查、补丁 clean-apply、构建结果与产物审计 |
| [安装与回滚](安装与回滚.md) | 推荐顺序（先刷系统再换卡）、USB 备份、`r86s-flash.sh install/rollback`、APN 修改 |
| [换卡验收清单](换卡验收清单.md) | 从 lspci → MHI/wwan 节点 → mmcli → netifd 拨号/DNS 的分层命令与通过标准 |
| [参考来源与适用性](参考来源与适用性.md) | toolkit、LKML、lukejenkins/cellular、论坛的版本、许可、采纳/未采纳内容 |
| [实机验证与 r7 自动恢复](实机验证与r7自动恢复.md) | 首次拨号缺陷、冷启动诊断、r5–r7 演进、官方 reset 边界、最终自动拨号/数据证据与 r7 镜像 SHA256 |
| [上游同步与分支隔离](上游同步与分支隔离.md) | 原仓分支归属、只新增文件的边界、主线/分支同时合并上游的兼容方式、审计与无网络模拟结果 |

## 适配摘要

```text
105b:e11d/e11e → mhi + mhi_pci_generic (foxconn-dw5934e, 6.18.67 主线自带)
                 → mhi_wwan_mbim (/dev/wwan*mbim*) / mhi_wwan_ctrl
                 → ModemManager 1.24.0 (MBIM + netifd)
                 → netifd proto modemmanager
                 → network.cellular → firewall wan（已存在时）
```

- **不复用 FM350 栈**：分支自有的 `configs/r86s-dw5934e-imm.feeds.conf` 不含 qmodem，由构建脚本写到本地被忽略的 `feeds.conf`；上游跟踪的 `feeds.conf.default` 不改。配置中 qmodem 包/字符串清零；`kmod-mtk-t7xx` 未选；没有 FM350 专用修改或 QModem 补丁。
- **不另写驱动**：IMM 6.18.67 的 `pci_generic.c` 已含 `mhi_foxconn_t99w640_info` 与 `mhi_foxconn_dw5934e_info`。原配置把 `kmod-mhi-pci-generic`/`MHI_WWAN_*` 关掉了，适配重点是打开正确的包选择。
- **x86 专属内核补丁**：`target/linux/x86/patches-6.18/950-bus-mhi-host-pci_generic-dw5934e-autosuspend-5000ms.patch`，移植自 2026-10-16 LKML v2 候补系列（非上游已合入），只把 DW5934E 自动休眠延迟从 2000 ms 改为 5000 ms，可移除重建回退。
- **架构无关控制面**：`package/dw5934e-autonet` 派生自 Angrtoy/dw5934e-5g-toolkit（MIT，提交 `3dd539...`）；init/status 保持上游原样；主脚本在 r4 修复 ModemManager 解析和匿名 WAN zone，r5 补冷启动事件重报与 pending 保护，r6 增加有界自动恢复，r7 从首次观察到停滞计时（不依赖 autonet 写过 `last_ifup`）。配置默认 APN 为中国联通 `3gnet`，r6 新增 `radio_recovery=1`，并去掉 BPI-R4 专用的 postinst 门槛。它等待并识别模块，写 `network.cellular`，由 ModemManager/netifd 拨号；不执行原始 AT/FCC/EDL、不写 sysfs、不改 `new_id`/bind。r7 在接口未 up、modem 已 enabled 但至少 75 秒无制式/注册进展时，才通过官方 ModemManager 接口复位，每启动最多三次且可禁用；实测与边界见[实机验证与 r7 自动恢复](实机验证与r7自动恢复.md)。默认只请求 IPv4，未自动开启 IPv6，详见[拨号设置与双栈说明](拨号设置与双栈说明.md)。
- **清理范围**：旧 QModem 配置与 overlay 文件需要清配置刷入才能移除；`r86s-flash.sh` 固定 `sysupgrade -n`，会把当前配置备份到独立的 U 盘目录后清配置刷入。不要恢复旧备份到新系统。
- **唯一构建配置**：`configs/r86s-dw5934e-imm.config`（由原树 2026-12-18 最后构建的 `.config` 规范化，不是旧的 `r86s.config`）。
- **上游同步隔离**：上游跟踪的 `README.md`、`feeds.conf.default` 等保持基线内容；构建与同步在本地未跟踪文件/临时目录完成。`check-upstream-sync.sh` 审计分支自基线起只新增文件，`simulate-upstream-sync.sh` 在临时仓库验证主线与适配分支同时合并上游后适配文件仍完整；`upstream-merge.yml` 不修改。详见[上游同步与分支隔离](上游同步与分支隔离.md)。

## 快速开始（在 Linux/WSL 构建树中）

```sh
# 首次会从分支模板生成本地忽略的 feeds.conf 并拉取 feeds。
./scripts/r86s-dw5934e/build-image.sh
```

脚本以 `configs/r86s-dw5934e-imm.feeds.conf` 为 feed 输入：本地被忽略的 `feeds.conf` 不存在就由模板生成，已存在但内容不同则报错而不覆盖；拒绝旧 QModem feed 状态。缺少 feeds 时先运行 `./scripts/feeds update -a` 与 `./scripts/feeds install -a`，再逐个核对模板列出的 feed 索引。之后从 `configs/r86s-dw5934e-imm.config` 重新准备 `.config`（`make defconfig`）、运行 `check-config.sh` 与 `check-source.sh`，再 `make -j$(nproc)`；输出镜像到 `bin/targets/x86/64/`，日志到 `bin/r86s-dw5934e-build.log`。只做配置与静态检查可用 `--prepare-only`。

目标机安装/回滚请以[安装与回滚](安装与回滚.md)为准；**首次安装固定清配置 `-n`**，并先备份旧配置和旧镜像。诊断采集脚本 `scripts/r86s-dw5934e/collect-diag.sh` 只读，输出可能包含 IMEI/IMSI/ICCID，分享前先脱敏。

## 目录

- `package/dw5934e-autonet/`：自动编排包（MIT 派生许可与改动说明见包内 README/LICENSE）。
- `target/linux/x86/patches-6.18/950-...patch`：唯一的 x86 适配补丁。
- `scripts/r86s-dw5934e/`：构建/自检/上游同步审计与模拟/目标机诊断/安装回滚包装脚本。
- `docs/r86s-dw5934e-imm/`：中文文档与 `validation/` 验证日志。
- `configs/r86s-dw5934e-imm.feeds.conf`：分支自有的 feed 模板（上游跟踪的 `feeds.conf.default` 保持原样）。
- 其余为 ImmortalWrt 基线源码，保持上游布局；分支无上游跟踪文件改动。

## 当前限制

- 实机已验证 PCIe/MHI、wwan 节点、ModemManager、联通卡注册、APN `3gnet`、bearer/IPv4 路由/DNS、ping/HTTP/HTTPS 与 r7 冷启动自动恢复。IPv6 双栈、吞吐、休眠、长期稳定性和其它运营商尚未实测。LuCI 状态页/协议表单只做了上游源码核对，未在运行的 LuCI 页面上点击测试；`dw5934e-autonet` 没有专用 LuCI 配置页，IMEI 只读、不可由本包更改。
- 冷启动首次基带停滞的内部原因未确定；r6 的 `last_ifup` 假设在 netifd autostart 下失效，已由 r7 修复并验证。r7 的自动复位不是固件刷新；不要通过刷模块固件、FCC 解锁、EDL 或强制 bind 来试错。
- r7 完整镜像已构建审计但未整机刷写；实机运行脚本是 r7、APK 数据库显示 r3。`r86s-flash.sh` 与 `collect-diag.sh` 只在构建/诊断过程使用历史版本，未把尚未执行的 r7 整机安装或自动回滚写成已通过；回滚需要事先保存的备份。
