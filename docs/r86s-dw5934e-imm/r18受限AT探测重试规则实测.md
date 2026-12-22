# r18 受限 AT 探测重试规则实测（部分解决）

日期：2026-12-22 UTC / 2026-12-23 凌晨本地（UTC+8）。对比基线：`r86s-dw5934e` 分支 r17，提交 `3a1f8cab986513b1d81318d8fd7e184ddd925e4d`。设备：R86S/N5105 + DW5934E，ImmortalWrt x86_64，Linux 6.18.67，持久原生 `mhi-pci-generic`、ModemManager 1.24.0。

## 结论与完成范围

**r18 新增的是一个很小的 ModemManager 声明式规则包，不是重编 ModemManager，也不是新的自动重启次数。它在真机上让原本被漏掉的 `wwan0at0 (at)` 端口被识别，并且该识别在之后的重枚举后仍可见。** 但本轮没有完成“让 LuCI 一直显示全部无线字段”的最终目标，也不能说已经恢复正常拨号。最后的实际网络仍不稳定，设备终态是已停止自动恢复预算的离线状态。

- **已实现并真机验证**：只安装规则包并人工轻量重启 ModemManager 读取规则后，`mmcli` 的端口表出现 `wwan0 (net)`、`wwan0at0 (at)`、`wwan0mbim0 (mbim)`、`wwan0qcdm0 (ignored)` 四项；当时 ModemManager 处于 disabled。随后官方 reset 产生的新枚举之后，最终仍能读到 `wwan0at0 (at)`。这直接消除了 r17 的“端口表有 net/mbim/qcdm 却漏 AT”的现场缺陷。
- **仅部分验证**：一次人工官方 reset 后出现过短暂的 ModemManager `connected/home/LTE`、接口 up、IPv4/IPv6 各 1 个地址的一手窗口。随后接口很快落回 down；空闲时 `AT+debug?` 返回 `MobileEquipment.Unknown`，LuCI 正确降级但没有可显示的强度、频段和频点。真实 Chrome 在 r18 下未捕获到全量数值，因此没有发布 r18 的成功截图。
- **未解决**：连接存活时间短/注册反复 idle 是当前主要阻塞，不能靠增加 AT 重试次数、无限重启服务或反复 reset 来解决。r18 只修正“有效 AT 口被 ModemManager 一次性探测放弃”的输入通路，不修复 RF/MHI/承载失联。
- **终态未达完整验收**：人工动作消耗了三次额外固件崩溃日志对（`CRASH_LINES` 6→12），最终无地址、无实时无线数值；autonet 计数仍维持 r17 耗尽值。报告保留这一失败对照，不将部分进度写成通过。

公开脱敏汇总见 [live-summary-r18.json](validation/r18/live-summary-r18.json)，人工动作账本见 [manual-actions.md](validation/r18/manual-actions.md)。真实现场截图、原始 MM/syslog 与含标识的诊断均不公开。

## 为什么不是改 C 源码或加大 reset

r17 的私有现场日志与上游源码已把故障定位到 ModemManager 的 AT 类型探测：内核 AT 节点存在且 `type=AT`，ModemManager 打开它并发送短命令；在有限的首次探测窗口内若全是响应超时，探测结果不会将端口标为 AT，随后 `mm_base_modem_grab_port()` 收到 `UNKNOWN`，报 `Cannot add port … unhandled port type`，这个端口不会进入 ModemManager 的可用 AT 端口列表。r17 自动重启 ModemManager 后常只得到三项，就是因为新进程仍可能用相同默认窗口失败。

本构建的上游 ModemManager 1.24.0 已支持内置通用规则环境变量 `ID_MM_TTY_AT_PROBE_TRIES`，默认 6 次；AT probe 命令超时 3 秒，最多 20 个候选。它不依赖 libudev 守护，也不与新内核原生 `mhi_wan_mbim` 的数据通路重复写寄存器。**因此最小修复是给指定原生端口的默认尝试上限从 6 提到 20**：上界仍是 20×3 秒，成功会提前结束，非暂时错误会提前失败；没有新线程、直接 `open/read` AT 或射频命令。

新增包 [`package/dw5934e-mm-probe-rule`](../../package/dw5934e-mm-probe-rule/README.md)：

- [规则文件](../../package/dw5934e-mm-probe-rule/files/78-mm-dw5934e-port-types.rules)：只匹配 `ACTION=="add"`、`SUBSYSTEM=="wwan"`、`DRIVERS=="mhi-pci-generic"`、`ATTR{type}=="AT"`、`ATTRS{vendor}=="105b"` 且 `ATTRS{device}=="e11d"` 或 `"e11e"`，只写 `ENV{ID_MM_TTY_AT_PROBE_TRIES}="20"`。文件命名位于上游通用规则加载范围内，安装位置 `/lib/udev/rules.d/78-mm-dw5934e-port-types.rules`。
- [Makefile](../../package/dw5934e-mm-probe-rule/Makefile)：独立架构无关 overlay，依赖 `modemmanager`，只安装该声明式规则；没有可执行脚本、服务钩子、编译源码或 postinst 动作。当前客户机已有 ModemManager 进程不会自动重读规则，安装后需人工轻量重启一次；这一点已在包 README 明示。
- 配置 [r86s-dw5934e-imm.config](../../configs/r86s-dw5934e-imm.config) 新增 `CONFIG_PACKAGE_dw5934e-mm-probe-rule=y`；[check-config.sh](../../scripts/r86s-dw5934e/check-config.sh) 要求该包；[check-source.sh](../../scripts/r86s-dw5934e/check-source.sh) 审计规则边界/安装/无写入钩子；[test-mm-probe-rule.py](../../scripts/r86s-dw5934e/test-mm-probe-rule.py) 为声明式隔离测试。
- **没有改 ModemManager 二进制或 C 源码，没有改 autonet、guard、LuCI 代码。** 构建/rootfs/设备的 ModemManager SHA256 均为 `2ce229cd7137dc7a626c7e0f1e059fb9d7052a483328520c010ccb7f6d7b2a35`；autonet r17 `f07bc6be…98ed3`、guard `32c64c44…003b4`、LuCI view `106f72…8f06`、后端 ctl `cd92f5…bf4` 未变。

## 测试、构建和产物

| 检查 | 结果与证据 |
|---|---|
| 规则离线测试 | 规范仓执行 `test-mm-probe-rule.py`：**24 passed, 0 failed**。覆盖精确 PID/PID 变体/驱动/type/action、数值20、错误 PCI/driver/type/非 add 不匹配、不安装脚本或可执行钩子。见 [mm-rule-isolated-tests.txt](validation/r18/mm-rule-isolated-tests.txt)。它证明规则文本语义与包内容边界，不等价于在真实 ModemManager 进程内观测到尝试次数。 |
| 配置与源码静态审计 | `check-config.sh`：config PASS；`check-source.sh`：source PASS；新包 SHA/规则字节见 [source-hashes-r18.txt](validation/r18/source-hashes-r18.txt)、[source-check-r18.txt](validation/r18/source-check-r18.txt)。`git diff --check` 为空。 |
| 历史回归的关系 | autonet 的 hybrid 264/0、legacy 32/0 来自 r17，其源码哈希在 r18 保持不变；r18 没有重跑这两个大套件，不把历史通过数冒充 r18 新测试。 |
| 增量构建 | 最终构建结束 `2026-12-23T00:20:33+08:00 rc=0`。产物：小型规则 APK **1212 B**，SHA256 `d54c5d1ae9149d75b09929f6c7c6d412245741a6bb698f0f7c67ebf97b285f3b`；rootfs.tar.gz 138852920 B，SHA256 `b75b59636718a10a4364da7247bca4b15fdd450e7a77b0827c708e31954575c6`；combined-efi image.gz 146950651 B，SHA256 `b5deb6f2c181b12c58ce1bde8575ff8cd91fbe15f0c5fe309eeebaa80c600a68`。**只热装小 APK，未刷整机镜像。** 见 [artifacts-r18.txt](validation/r18/artifacts-r18.txt)。 |
| 最终产物审计 | APK 提取 RC0；唯一 payload 是规则文件，字节等于源码、staging 与 rootfs；两 PID 匹配行均在；随机生成仅包清单元数据。ModemManager/autonet/guard/LuCI 哈希匹配且未重编；无 FM350/T7xx/QModem/pcie_mhi 路由。**FINAL_AUDIT_FAIL=0**，见 [build-audit-r18.txt](validation/r18/build-audit-r18.txt)。 |

## R86S 实机安装与动作

设备原有 r17，持久原生驱动，同 boot `3b735832-f053-4cb5-94be-152376e146fa`。r17 已耗尽 `AF_radio-reset-count=3`、`AF_mm-enable-count=3`、`AF_mm-service-restart-count=2`，安装前 MM enabled/idle、无接口/地址，guard protecting、CPU约41°C、trips 0。先私有备份 `/root/r86s-r18-backup-20261223`（34文件，SHA256SUMS 自检 OK，含原 r17 文件；不发布）。两个内核模块哈希与持久 autoload 禁用状态未改。

- 安装 `dw5934e-mm-probe-rule-20261223-r1.apk` 成功（404 包，post-install OK，缺少外网 feed 的警告不影响本地包）。实机文件哈希 `15fe6892…410e2b`，547 B；软件包数据库可查。
- **人工动作**：`/etc/init.d/modemmanager restart` 一次（UTC 16:23:19，仅用于加载规则，返回0）。它没有经过 autonet 分支，故不增加 `AF_mm-service-restart-count`。随后只读 `mmcli` 立即看到四项端口包含 `wwan0at0 (at)`。见 [at-port-recognized-r18.txt](validation/r18/at-port-recognized-r18.txt)。当时 MM disabled，后端报告 `at.available=true` 但 `signal.ok=false/unsupported`；这不是成功读取信号，`at.available` 字段在 Unsupported 错误分类下不等价于命令成功。
- **恢复尝试**：因为 r17 自动计数已耗尽不再动作，人工用官方 CLI 启用一次，然后三次官方 reset 尝试恢复（都是外部操作，不计入 autonet 预算）。每次 reset 都增加新的 `firmware crashed (7)/(6)` 日志对并让 guard 再次施加 on；有短暂注册/一次约十几秒的接口窗口，但随后都失去承载或回落 idle。完整时间、观测、每个数字的变化见 [manual-actions.md](validation/r18/manual-actions.md) 与 [live-transition-r18.jsonl](validation/r18/live-transition-r18.jsonl)。
- 最终 UTC 2026-12-22T16:36:22Z 脱敏快照：boot 未变，autonet running / enabled1 / APN `3gnet` / `ipv4v6` / proto modemmanager，MM enabled/idle、接口 down、IPv4/IPv6 地址计数0；原生 mhi-pci-generic、control on、runtime active；guard protecting、CPU封装40°C、热保护 trips 0、reapply7；`CRASH_LINES=12`；三端口之外 `wwan0at0 (at)` 仍在端口表。原样键值见 [final-state-probe-r18.txt](validation/r18/final-state-probe-r18.txt)。

### 为什么仍然看不到完整信号

AT+debug? 在该模组的空闲状态返回设备错误 `MobileEquipment.Unknown`，不是 ModemManager 缺失 AT 端口；只有连接到数据会话的窗口（在 r15/r16 历史现场有成功读数）可拿到 RSRP/RSRQ/SINR/band/channel/PCI/带宽等。连接后还需要前端状态轮询与采样命中窗口。本轮第一个人工 reset 后，MM 已 connected、IPv4/IPv6 各1、首轮只读很快；随后在约 00:27:42 的采样 MM 已只到 registered、接口 down，已经取不到 AT 指标。之后两次 reset 甚至只到 registered/LTE、未建起承载。真实 Chrome 在后续窗口等待 RAT 和全部数值非占位，最终180秒等待超时；因此 r18 没有可发布的完整实机显示图，也不能以 r15 的历史图替代。

这不是让页面在断网时伪造或缓存“当前信号”。若未来要改善离线可读性，可另行讨论只读的 ModemManager 信号回退、明确标注不完整/时效；本任务未擅自改变 UI 语义或额外增加数据源。

## 回退与限制

- **回退规则包**：对本次新增包执行 `apk del dw5934e-mm-probe-rule`，然后人工重启 ModemManager 让其不再加载该规则，查 `/lib/udev/rules.d/78-mm-dw5934e-port-types.rules` 不存在与端口表。离线可从本任务 APK 重装；回退无需改内核/固件/NV。该回退命令**没有执行**，当前规则仍在设备上。
- **保留的状态**：原生驱动持久化、`pcie_mhi` 未改且自动加载仍禁用、guard/r14 温控回退、r17 autonet、r11 LuCI、默认 enabled/3gnet/ipv4v6 均未本任务改动。没有整机重启，也没有刷最终镜像；没有改固件/NV/EFS/FCC/RF/IMEI、没有未知QMI/EFS或热拔。
- **残余风险**：规则最多20次、每次3秒，最坏约一分钟额外探测；如果模组仍不响应，端口仍会漏掉。r18 真机证据说明了规则存在后的枚举结果，但没有直接抓取 ModemManager 内部的尝试次数/属性，也不能外推到 USB、其它VID/PID或非原生驱动。当前更关键的是连接稳定：请不要通过继续提高重试上限或反复 reset 掩盖它；下一次应定位 RF/MHI 掉线和空载注册失败，并明确评估是否需要整机重启/不同射频条件。

## 脱敏交付

公开验证目录 `docs/r86s-dw5934e-imm/validation/r18/` 只含合成规则测试、源码/审计哈希、端口名、状态键、计数与人工动作；不含 IMEI/IMSI/ICCID/地址/小区标识/原始日志。临时设备探针和安装包在取证后清理，设备私有备份保留用于人工回退。
