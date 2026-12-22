# r86s-dw5934e-imm：R86S + DW5934E 的 ImmortalWrt x86_64 适配

本适配位于 **ImmortalWrt/IMM 原仓库 `zhou1407/imm` 的新分支 `r86s-dw5934e`**，基线是上游 `master` 的提交 `17ab03e3fba56debc927a54911b451a03331c5d9`（ImmortalWrt/IMM 6.18.67，2026-12-15）。相对基线该分支**只新增文件**，不修改 `master` 或 `photonicat2`。适配对象：**R86S（Intel N5105，x86_64）** 与 **Foxconn DW5934E / T99W640 / Qualcomm SDX72**（PCIe MHI，`105b:e11d` eSIM 或 `105b:e11e` 非 eSIM），用于替换原 FM350（MediaTek T7xx）模块。

> **当前源码版本（2026-12-23）**：在 r17 之上新增独立小包 `dw5934e-mm-probe-rule`（r18），用声明式规则把限定原生 `105b:e11d/e11e` wwan AT 口的 ModemManager 首次探测预算从 6 次提高到 20 次（每次3秒，最多20次）；不改 ModemManager 二进制、C 源码、autonet、guard 或 LuCI。隔离规则测试 24/0、构建审计 FINAL0；实机安装后 `wwan0at0 (at)` 被识别并在后续重枚举保留。**初次人工恢复测试仅部分成功**：三次人工官方 reset 只换来短暂连接，空闲 AT 无遥测，终态 offline，人工动作的代价与回退保留在初次报告。**后续按用户一次重启授权复验**：第一个新 boot `88032a77` 的 MHI 绑定但无 WWAN 端口，随后设备自行再次启动到 `9c6b37ae`（助手未发第二次 reboot，原因未定）。新 boot 在 uptime 57 已 connected/5G NR/双栈/`crash_lines=0`；2026-12-22 17:10:37 UTC 真实 Chrome 确认真实 r18 页面的 5G、AT+debug?、数值 RSRP/RSRQ/SINR、band、channel、PCI、带宽、推算中心频率全显示，RSSI 因响应无值显示“—”；同窗两族 ping/HTTPS 成功。随后连续短采样前10个健康样本 uptime 313→387；下一样本 uptime 395 已失联，最终探针 uptime 535 在自动恢复中无地址、两族探测失败。**因此实时遥测/显示只在健康窗口获得真机通过；连接稳定、自动重启原因、长期运行仍未解决，不宣称正常稳定拨号已恢复。** r17 autonet 的 264/0、32/0 是历史测试，r18 未重跑。详见 [r18 初次实测](r18受限AT探测重试规则实测.md) 与 [后续全字段/双栈实测](r18后续实测-健康启动全字段与双栈.md)。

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
| [r8/r9 稳定性与双栈实测](r8-r9稳定性与双栈实测.md) | 主机 runtime-PM 守护设计与温控回退、默认双栈与退避、冷启/长时空闲流量数据、重启限制及真机回退 |
| [r10 连续停滞恢复实测](r10连续停滞恢复实测.md) | ifup 重试推迟恢复门槛的缺陷、最小计时修正、隔离回归/构建/真机官方 reset 恢复、双栈实测与备份回退 |
| [r11 AT 信号与 LuCI 控制实测](r11-AT信号与LuCI控制实测.md) | r3 页面/只读 AT 与控制/校验/回滚接口、真实浏览器发现的缺陷、隔离与构建审计、原生驱动实机窗口和未完成项、并发驱动及回退边界 |
| [r13 混合恢复状态机实测](r13混合恢复状态机实测.md) | r12/r13 过渡态保护、有界 enable、searching 扩展与服务缺失等待；118+32 测试、构建/包审计、实机失败尝试与人工动作、最终恢复驱动及回退 |
| [r14 原生 MHI 冷启恢复实测](r14原生MHI冷启恢复实测.md) | 持久恢复原生与回退、READY/INVALID_EE 最少增量、183+32 与构建审计、首 boot 失败代价、当前 boot 一次官方 reset 恢复、34.8 分钟脱敏采样及 3 次 IPv6 HTTPS 瞬态超时 |
| [r17 漏枚举 AT 端口恢复实测](r17漏枚举AT端口恢复实测.md) | 内核 AT 节点存在但 MM 完整端口表漏 AT；r17 的 30 秒宽限/共享 2 次/180 秒冷却、264+32 与构建审计、warm 1 次与冷启 2 次真实自动服务重启、预算耗尽、人工恢复仅短暂且字段不全、回退 |
| [r18 受限 AT 探测重试规则实测](r18受限AT探测重试规则实测.md) | 独立规则包、仅原生目标 AT 口上限 20×3 秒，无 C/二进制改动；24/0 与构建审计；真机端口识别恢复且重枚举后保留；人工恢复代价、短暂连接、r18 未捕获全量字段及 off-line 终态/回退 |
| [r18 后续实测：健康新启动的全字段与双栈](r18后续实测-健康启动全字段与双栈.md) | 授权一次重启→首 boot MHI 无端口与自行再次启动；新 boot 真实 Chrome 完整遥测与同窗两族流量；26 样本后失联和最终状态；明确稳定性边界 |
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
- **架构无关控制面**：`package/dw5934e-autonet` 派生自 Angrtoy/dw5934e-5g-toolkit（MIT，提交 `3dd539...`）；init/status 保持上游原样。r4 修复 ModemManager `mmcli -K` 键尾空格与匿名 WAN 防火墙区查找，r5 补冷启 WWAN 端口重报与 netifd pending 保护，r6/r7 增加有界官方复位；r10 修正连续停滞计时；r8 同包增加独立的 `dw5934e-pm-guard`，只对校验过 VID/PID/驱动的目标 PCI function 复施加 `power/control=on`，跨重枚举保持，CPU 包温连续两次 ≥80 °C、冷却不足或传感器异常/目标丢失时有界恢复 `auto`，停止服务也恢复 `auto`。r9 默认 APN `3gnet`、`iptype=ipv4v6`、`force_connection=0`，autonet 校验并传播合法的 iptype/退避值。它不写模块固件、NV/FCC/RF 或原始 AT/EDL，也不改其他 PCI 设备；设计、实测与回退见[稳定性与双栈实测](r8-r9稳定性与双栈实测.md)。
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

- 实机兼容性边界：已验证 ImmortalWrt SNAPSHOT r0-17ab03e3、Linux 6.18.67 x86_64、GoWin R86S/N5105、DW5934E `105b:e11d`（eSIM 变体）及一张中国联通卡/APN `3gnet`。实测过真实 IPv4 与 IPv6 地址、两族 ICMP 与 HTTPS；不同运营商/卡、e11e、其它固件版本和长期运行未验证。r11 已新增专用蜂窝控制页（需原生 MHI/MBIM/AT 链可用）；IMEI 仍只读，页面不读或显示 SIM/设备标识。
- r8/r9/r10 的主机侧策略改善了调度与恢复，但底层固件/MHI 仍脆弱：2026-12-21 重新上线后的只读诊断记录到两轮自发 `firmware crashed (7)/(6)` 后重枚举；r10 本次官方 reset 本身也按 ModemManager 语义重启模组固件，日志 crash 行数从 4 增至 6。观察窗内没有继续增长，不等于已经证明模组固件、电源、热或硬件完全无问题；`force_connection=0`、guard 或 r10 reset 都不是根治所有掉线。
- 实机运行的是分支 r10 的持久热装文件/配置，APK 数据库仍记录 r3；最终 r10 镜像已构建审计但未再次整机刷写。本次只重启 autonet 守护并由其执行一次官方 reset，未使用整机重启，也未证明冷启动或长期稳定。改动前备份、私有原始日志与脱敏交付清单见 r10 报告；不要公开含 IMEI/ICCID/地址等原始诊断日志。
- r11 的 LuCI 最终包是 **r3**；页面不宣称兼容并发会话设置的 `pcie_mhi/mhi_q` 外树驱动。其校验动作、临时运行时恢复、私有备份和脱敏证据边界见 [r11 报告](r11-AT信号与LuCI控制实测.md)。最终镜像未刷；原生驱动验收窗内观察到的失联不足以归因于 UI，也不能宣称新页面解决了模组稳定性。
- r13 是实验性、有界的失败安全状态机，不是稳定证明：现场 reset 失败同样消耗预算，最终恢复 `mhi_q` 后本程序不驱动该出树栈，cellular 不连接是预期边界。公开 r13 证据只含合成测试、审计与脱敏计数，私有备份/原始日志不发布。
- r14 的结果有条件：正式采样 191/191 样本保持双栈就绪、两族 ping 每轮成功，只说明在该窗内未见掉线；IPv6 HTTPS 有 3/64 轮 curl rc28 超时而同轮 IPv6 ping 仍成功，未定位应用层原因。自动官方 reset 本身仍会新增 `firmware crashed(7)/(6)` 日志并带来短暂失联。r14 的冷启 PCI reset 和 r13 的 MM 服务缺失重启分支未在真机命中，公开证据不能外推它们已经实机成功。
- 本轮按授权只改主机侧：禁用 `pcie_mhi` 自动加载的私有备份位于设备，模块文件未改；持久本地私有备份/原始日志/现场截图不公开。r14 包和当前驱动均为设备终态，最终整机镜像未刷写；回退与重刷边界见 [r14 报告](r14原生MHI冷启恢复实测.md)。
- **r17 现场终态未恢复正常拨号（2026-12-22 21:07 脱敏摘要）**：持久原生与 guard protecting 仍在，默认 enabled/3gnet/ipv4v6 未改，但预算耗尽后 MM disabled、接口 down，真实页面无线遥测不稳定或缺失。r17 的自动服务重启是真实 hit，不等于网络自动恢复；r15 完整显示截图是历史窗口，不能作为 r17 的 PASS。人工 restart/reset 的影响与次数见 r17 报告与脱敏动作账本，不能把主机动作外推为射频/固件根治；回退与残余风险见 [r17 报告](r17漏枚举AT端口恢复实测.md)。

- **r18 只修 AT 识别，不修连接稳定（2026-12-22 UTC / 12-23 00:36 本地脱敏终态）**：已安装规则包让 `wwan0at0 (at)` 被 ModemManager 稳定接受（后续重置后仍在端口表）；原生驱动/guard protecting/enabled1/3gnet/ipv4v6 未改。人工一次 enable、三次官方 reset、一次普通 ifup 用来尝试恢复，不增加 autonet 自动计数；每次 reset 新增一对固件崩溃日志，guard reapply4→7、`CRASH_LINES` 6→12，只有一次短暂 IPv4+IPv6 地址窗口且迅速失联。r18 终态 MM enabled/idle、接口 down、无地址、`at.available=true` 但 `signal.ok=false/unsupported`；未获得 r18 全量数值截图，不能拿 r15 旧图冒充。下一步重点是 RF/MHI/空载注册失联，不是继续抬高探测/重启次数；详见 [r18 报告](r18受限AT探测重试规则实测.md)。
- **r18 后续实测只补强遥测证据，不撤回稳定性限制（2026-12-22 UTC / 12-23 本地）**：受控单次重启后首 boot 无 WWAN 端口，设备又自行启动到新 boot；该 boot 的真实 Chrome 显示全部所需类别/数值（RSSI 无值明确显示 —），同窗 IPv4/IPv6 的 ping 与 HTTPS 均成功，26 条短采样全部保持原生/guard protecting/CPU 封装 38–41°C/trips0，`crash_lines` 在这些读数中为 0。前10个样本健康，随后接口掉下；最终只读探针 uptime535 已无地址，在既有自动恢复中，不把窗口或一次启动当根治。真实截图含现场无线标识，仅留私有本地；公开只给脱敏完整性摘要与 26 条聚合遥测，见 [r18 后续实测](r18后续实测-健康启动全字段与双栈.md)。