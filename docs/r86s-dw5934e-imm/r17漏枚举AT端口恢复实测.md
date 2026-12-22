# r17 漏枚举 AT 端口恢复实测

> 结论先行：LuCI 中无线字段为空并非前端丢失数据。内核已创建目标 AT 节点，但 ModemManager 有时在完整端口表中漏掉 AT。r17 在主机侧补上有界恢复：warm boot 中命中一次并自动完成服务重启，冷启动同一 boot 又自动完成两次，达到 2 次/boot 上限后停止。**自动重启动作完成不等于网络或遥测自动恢复**；随后人工重启 MM 曾短暂恢复双栈和部分信号字段，但缺少 RSRP/RSRQ/SINR 的实际值，很快又失联。因此 r17 仅完成“有界服务恢复命中”与隔离/构建审计，未达到“用户页面在真实设备上稳定显示全部字段”的验收；无线/RF 与 MM 枚举的底层问题未根治。

## 1. 现象与根因定位

用户截图的 RSRP/RSRQ/SINR/RSSI、频段、信道、PCI、带宽、中心频率均为破折号，黄条提示“信号暂不可用：ModemManager 尚未识别可用的 AT 端口。”只读检查确认这是后端 `at.available=false`、`reason=no-at-port` 的预期降级，不是 LuCI 主题盖住标题或前端丢字段。

- `/sys/class/wwan/wwan0at0/type` 为 `AT`，位于目标 Foxconn PCI 设备 mhi0 下；`/dev/wwan0at0` 也存在。
- 同时 `mmcli -m any -K` 事实里只有 `wwan0 (net)`、`wwan0mbim0 (mbim)`、`wwan0qcdm0 (ignored)`，MM 的对象存在且为 enabled，端口表不缺行却漏 AT。r11 后端只借 ModemManager 官方 `--command=…` 通道发白名单只读 `AT+debug?`，不直接抢 AT 字符设备；拿不到 AT 时不会伪造数值。
- 私有运行日志中还看到 MM 的 `wwan0at0/probe` 探测与 `AT open port`，随后告警无法 grab 端口、`unhandled port type`。现有源码层证据说明端口会被判为 UNKNOWN，而不是“内核节点根本没创建”；不能仅凭日志把硬件/固件根因定死。
- 旧 r13/r14 仅在 MM **完全找不到 modem 对象**时考虑服务重启。r15 实机确认：即使 MM 已 connected、接口 up 且能传数据，也可能继续漏 AT。r16 把观察扩展到 connected/up，但 90 秒门槛错过了一次仅约 71 秒的自然连接窗口；r17 缩到 30 秒。

## 2. r17 的最小主机侧改动

唯一生产行为增量是 `package/dw5934e-autonet/files/usr/sbin/dw5934e-autonet` 里的 `modemmanager_at_port_recovery` 与只读事实 helper。没有改 LuCI、ModemManager 二进制、guard、APN 默认值、模组固件或驱动模块。

| 条件 | 行为 |
|---|---|
| `radio_recovery=0`、不是原生 `mhi-pci-generic`、非目标 Foxconn ID | 清除观察锚点，不操作服务。 |
| 目标 PCI 下无 `type=AT` 节点，或 MM 端口列表不完整，或事实已含 AT | 清除锚点；不把历史旧事实当作当前缺口。 |
| MM 状态不是 enabled/searching/registered/connected | 清除锚点，交还既有缺 modem、disabled、过渡态逻辑。 |
| 上述条件持续但同一缺口的观察不足 30 秒 | 写 `waiting-modemmanager / modemmanager-at-port-grace`，不操作服务。 |
| 该 boot 已服务重启 2 次 | 写 `modemmanager-at-port-restart-exhausted`，不做第三次。 |
| 距上次服务重启不足 180 秒 | 冷却等待，不重启。 |
| 连续 30 秒且预算允许 | 先持久 `mm-service-restart-count+1`、写 `mm-service-restart-last`，清锚点，调用官方 `/etc/init.d/modemmanager restart`；成功记 `restart-completed`，失败 `restart-failed`，失败也耗预算。 |

- connected 且接口 up 不再免除观察；若此时 AT 真可用则所有等待状态都会清掉，不无谓重启。
- 服务重启预算与“MM 完全缺失”路径共享，每 boot 最多 2 次；同 boot 的 enable 最多 3 次、radio official reset 最多 3 次，是不同计数。radio reset 的 75 秒、disabled 的 30 秒 enable 宽限和 MHI 初始化 180 秒门槛不变。
- 先写计数再调用；服务重启不调用 enable、reset、ifup，不访问 AT 口，不发任何射频/NV/EFS/固件写命令。这是有界隔离，不是自动修好固件或保证重枚举成功。
- MM 重启可能先重新枚举为 disabled，甚至重枚举成功后仍漏 AT。预算耗尽后不继续尝试，需外部恢复或新的受控启动。

## 3. 隔离测试、构建与审计

最终源码 autonet SHA256 `f07bc6beba7330bff826373afc02d6102ad600993a205892edbc107b8ae98ed3`；源码、暂存 rootfs、最终 rootfs 与 APK 内同一文件匹配。guard 运行时仍 `32c64c44…`，ModemManager 仍 `2ce229cd…`，LuCI JS/后端哈希未变。最终改动未刷整机镜像。

| 项目 | 结果与证据 |
|---|---|
| 混合状态机确定性测试 | 264 passed / 0 failed；覆盖 AT 可用、暂缺、缺失节点、端口表不完整、成功/失败耗预算、冷却、共享上限、坏锚点、connected/up 与关闭开关。见 [autonet-hybrid-tests.txt](validation/r17/autonet-hybrid-tests.txt)。 |
| 既有恢复回归 | 32 passed / 0 failed，见 [autonet-recovery-regression.txt](validation/r17/autonet-recovery-regression.txt)。 |
| 源码/配置静态审计 | 最终 source check PASS、config check PASS，见 [source-check-r17.txt](validation/r17/source-check-r17.txt)。 |
| 增量构建及包内容审计 | exit 0、FINAL_AUDIT_FAIL=0，七个源文件逐一 MATCH_APK/MATCH_SOURCE，无 FM/QModem 替代栈，见 [build-audit-summary.txt](validation/r17/build-audit-summary.txt)。 |
| 浏览器测试 | r14 的最后一次离线 Chrome 夹具回归 10/10；r15–r17 未改 LuCI。离线夹具不含真实主题冲突，r2/r3/r15 的真机缺陷是靠实际 Chrome 和热安装发现的，见 [r14 报告](r14原生MHI冷启恢复实测.md) 与本报告第 4 节。 |

**最终包**：`dw5934e-autonet-20260830-r17.apk`，14854 字节，SHA256 `713ed81604d271ec590c41f1703394cd2790b213b67415b11c2f142e566880a1`。rootfs tar.gz SHA256 `ddc0fec99edb0dfdddba64d57d67dc3d86269ebc1160e136cb27c4dc8e2c7af7`；ext4-combined-efi.img.gz SHA256 `84c1255b2154f8e8456eb148d7c817d4b32f26089b434aa0fcd2f2bf8f42c69d`（仅留存，**未刷**）。完整校验见 [artifacts-r17.txt](validation/r17/artifacts-r17.txt)。热装前私有备份 `/root/r86s-r17-backup-20261222` 共 34 文件，清单 SHA256 `310eff5e1a066d54c7991a895ec1601d76da3485990874fb30f1fb94a0a5f664`。

## 4. 真机热装：动作命中、失败对照与预算上限

### 4.1 warm boot 中自动重启真实命中

2026-12-22 热装 r17，仅重启 autonet 进程加载新脚本。随后从 20:33:16 +08 起对同一 warm boot 前缀 `b51dedd0` 做脱敏观察；原生驱动、power/control=on、runtime active，guard 保护。

20:33:15 人工重启 MM 后短暂看到四端口齐全但 enabled/idle。20:35:37 人工官方复位一次，crash 行数 6→8，guard 再写 on；20:36:34 人工 enable 后 MM 曾注册 home LTE/5G NR，但端口事实再次漏 AT。20:36:43 起 r17 写 `modemmanager-at-port-grace`，锚点 epoch `1797943003`。连续 30 秒后脚本先更新计数并自动服务重启：**`mm-service-restart-count` 1→2，`mm-service-restart-last=1797943034`（20:37:14）**；观察器 20:37:16 记录 `recovering-modemmanager / modemmanager-at-port-restart-completed`。

**这次自动动作本身没有调用 radio reset/enable（两个程序计数仍各为 3），crash 行数保持 8，guard 保持 protecting/on。** 但动作成功后 MM 重新枚举成 disabled，网络与 AT 没有同时自动恢复，之后仍需人工操作。因此只能报“有界自动重启命中并完成”，不能报“自动恢复连接”或“已根治”。

### 4.2 重复缺口到上限即停止

- 20:40:07 出现第二个缺 AT 窗口（锚点 `1797943207`）；30 秒后约 20:40:37，因为计数已是 2，直接进入 `modemmanager-at-port-restart-exhausted`，没有第三次重启。
- 20:42:46 第三次人工官方复位后，20:43:49 确实曾 MM connected/home 5G NR、接口 up、IPv4 与 IPv6 各 1 个地址，但 MM 仍漏 AT（锚点 `1797943411`）；到 20:44:01 再进入 exhausted，`service_count` 保持 2。连“已经联网”也不保证 AT 遥测可用。
- warm 观察 317 行、771 秒：driver=`mhi-pci-generic`、control=on、runtime=active、guard protecting、mode=protect、trips=0、enabled=1、两层 APN=3gnet/iptype=ipv4v6 均 317/317；主机 CPU 封装温 36–41°C。`service_count` 只从 1→2 一次，之后恒 2；`reset_count` 与 `enable_count` 由脚本写出的值恒 3；`crash_lines` 6→8→10→12，均对应人工官方复位，而非自动服务重启。完整 [warm 汇总](validation/r17/live-summary-r17-warm.json) 与 [脱敏原始样本](validation/r17/live-observe-r17-warm.jsonl)。
- 人工与自动严格分账：三次人工官方 reset 各新增一对 `firmware crashed(7)/(6)`，共 6→8→10→12；人工 reset 不记入 autonet radio-reset-count。人工 MM restart、enable 等多次均未当自动成功。逐项时间表见 [manual-actions.md](validation/r17/manual-actions.md)。

### 4.3 过程版本与最新冷启验证

- r15 实机 Chrome 在一次 5G/n78 有效窗口确实显示 RSRP/RSRQ/SINR、频段、ARFCN/信道、PCI、100.0MHz 带宽和计算中心频率，AT 与温控诊断可读；随后自然掉线，重连时 MM connected 却漏 AT，证明“显示过一次”不是修复。真实截图含现场无线标识，只留私有，不发布。r15 新分支还曾真实自动服务重启并计数到 1，但仍需人工重连。
- r16 实机那次正常连接只维持约 71 秒，90 秒门槛未触发，所以不能报通过。r17 的 30 秒门槛才有上面这次 30 秒→completed 的真机成功证据。
- #### 冷启动：同一 boot 两次自动重启命中，仍未自动恢复网络

人工受控整机重启后，新 boot 前缀 `511478d6`，仍为 r17 与原生 `mhi-pci-generic`。从本地 20:52:21.712 到 21:05:32.806（UTC 12:52:21.712–13:05:32.806）读取脱敏状态 273 次，uptime 348→1139 秒，窗口 791.1 秒（约 13.2 分钟）。273 次均读到原生驱动、guard `protecting/protect`、热保护触发 0、`enabled=1`、两层 APN `3gnet/ipv4v6`；CPU 封装温度 37–40°C。`power/control=on` 为 272 个样本、一次 `auto` 瞬态，随后 guard 复施加 `on`；`reapply_count` 总体 1→4。该窗口是恢复尝试的观察，不是稳定联网测试；原样本与聚合见 [冷启脱敏样本](validation/r17/live-observe-r17-cold.jsonl)、[冷启汇总](validation/r17/live-summary-r17-cold.json)。

- **r10 的先有界复位**：12:52:54（uptime 381）首次 `radio-reset-requested`，12:53:04（391）completed；12:53:12（400）`crash_lines` 0→2，guard reapply 1→2。此后 MM 重枚举并曾短暂注册、连接 LTE，但观察锚点未满 30 秒就变成 disabled，因此这次窗口不能报 r17 自动重启。
- **自动服务重启 #1**：enable #1 于 12:54:47（494）completed 仍 idle；12:54:57（505）观察到 `modemmanager-at-port-grace`，12:55:27.324（534）`service_count` 0→1、`service_last=1797944127`（20:55:27），状态 `recovering-modemmanager / modemmanager-at-port-restart-completed`。重启后 MM 一度完全缺席，继而 disabled；网络与 AT 未随动作自动齐备。该次没有新增已记录的 crash 行。
- **自动服务重启 #2**：之后 enable #2 于 12:56:50（617）完成仍 idle；r10 自动 reset #2 于 12:58:22（709）requested、12:58:30（717）completed，`crash_lines` 2→4 于 12:58:41（728），reapply 2→3。MM 再次注册 LTE 并有短暂连接，但 12:59:21.444（768）记录缺 AT 锚点 `1797944362`（20:59:22）；12:59:53.877（801）`service_count` 1→2、`service_last=1797944392`（20:59:52，命令完成写入时刻），completed，随后 MM 缺失转 disabled。这次实际命中了“30 秒宽限＋同一 boot 共享预算第二次”分支。
- **上限确实阻止继续重启**：enable #3 在 13:00:45（852）completed 仍 idle；r10 第三次自动 reset 于 13:02:17（945）requested、13:02:27（954）completed，crash 4→6 于 13:02:33（961），reapply 3→4。之后观察到一个新缺 AT 锚点 `1797944586`（13:03:06）；观察器 13:03:37.880（1025）已记录 `modemmanager-at-port-restart-exhausted`，而当时 MM 仍 connected、5G NR、接口 up、IPv4 与 IPv6 各 1 个地址。缺 AT 不因已经带载而消失；计数保持 2，没有第三次服务重启。13:03:56（1044）连接随下一次人工动作/重枚举丢失。

这两次 completed 是自动计数与观察日志证实的真实动作；它们都未自行恢复可用的网络与 AT。热观察与冷观察的 `completed` 都持续显示到状态转换，不能把 7 条样本当成七次重启；`service_count` 只增长 0→1→2。冷启观察期间 reset 0→1→2→3，enable 0→1→2→3，均来自既有 r10/r13 分支，不能记成 r17 的新动作。

#### 冷启预算耗尽后的人工动作与 r17 页面验收结果

- 21:03:52 左右人工再次 `/etc/init.d/modemmanager restart`（不写 r17 的服务计数），记录见私有日志；之后 21:04:19.434（uptime 1066）观察器读到 `connected / netifd-interface-up`、MM connected、home 5G NR、接口 up、IPv4 与 IPv6 各 1 地址；直到观察器 21:05:32.806（1139）样本结束仍为 connected，`at_port_missing_since` 为空，表明这次人工重启曾使 AT 与联网同时恢复。
- 同一窗口在 uptime 1079 运行真实 Chrome/LuCI。页面可读：制式 **5G**、来源 **AT+debug? 只读诊断**、状态 **已连接**、APN `3gnet`、IPv4+IPv6，五个服务小区卡存在，无“AT 端口不可用”黄条；它的值文本通过频段、信道、PCI、带宽、中心频率检查。但 **RSRP、RSRQ、SINR 的实际数值检查失败（读取不到期望数值）**，因此脚本在截图前断言退出，没有 r17 PASS 截图；这是一项现场实测失败，不是因离线夹具问题而忽略。r15 在另一个正常窗口曾实际显示全部字段并留下私有截图，可证明页面存在可用路径，不能代替 r17 的最终验收。
- 约 21:06:28 再读后端：MM 又 disabled，autonet 回到 `waiting-modemmanager / enable-recovery-exhausted`，`at.available=true` 但 `rat` 空、`source=modemmanager`，`signal.reason=unsupported`。即使 AT 口枚举回来，无线未注册或查询内容不全仍会没有信号值；前端破折号是后端无数据的如实降级。人工重启只能暂时恢复，不能假称解决。
- 21:07:30.226 人工又重启 MM 以尝试留下截图（rc=0）；随后一次尝试页面观察太早：uptime 1269，MM 空、autonet `modemmanager-missing-grace`、接口 down，因此仍没有可发布的 r17 成功截图。最后一次只读摘要：boot `511478d6…`、uptime 1228、`waiting-modemmanager / enable-recovery-exhausted`、MM disabled、接口 down、IPv4/IPv6 各 0、原生驱动/control on/runtime active、guard protecting/39°C/trips 0、reapply 4、crash 行 6、reset 3/3、enable 3/3、服务重启 2/2。该终态不是正常拨号，任务不能标记为完整修复。

冷启的这些人工动作和自动事件逐条列在 [人工动作记录](validation/r17/manual-actions.md)。本节所有时刻均为 UTC+08:00 的 2026-12-22；脱敏样本包含真实设备计数/状态，但不含 SIM、设备标识、小区标识或 IP。

![r14 离线合成页面，仅示意共用布局](validation/r14/ui-offline-5g-desktop.png)

> 此为 r14 的合成夹具截图，不含真实设备数据，不是上述 r17 冷启实测证据。

## 5. 能证明什么、不能证明什么

**已验证**：r17 源码、264 项新测试、32 项旧回归、审计与构建一致，已热装；warm boot 中缺 AT 连续约 30 秒触发一次自动服务重启并 completed，计数 1→2；随后缺口达共享上限即 exhausted，不再重启；该自动动作不调用 reset/enable、不增加 crash。冷启动在同一 boot 又自动 completed 两次（0→1→2），即使已连接且双栈仍可缺 AT，达到上限后保持 exhausted，不重启第三次；观察窗 273 个样本均保持原生驱动、双栈默认配置、guard protecting 与 trips=0。人工轻量重启曾短暂恢复双栈并让页面读出部分无线字段。

**未达到验收**：r17 冷启最后仍 degraded，未保持正常拨号；真实 r17 页面仅恢复 AT 可用/制式与若干频点字段，RSRP/RSRQ/SINR 数值检查失败且没有 r17 PASS 截图；自动服务重启两次都未自动恢复联网和 AT。r15 历史完整页面只能证明曾成功显示，不证明当前持续可用。未证明无线固件/射频稳定性被修复、每次 MM 重启都能恢复 AT、耗尽后自动显示或长期稳定。r17 是面向主机侧服务枚举的有界缓解，不是根治；继续提高重复次数不安全也无证据支持，需进一步定位无线反复失联及 MM AT probe 失败的根因。

## 6. 回退与边界

- 回退可选上一份已审计发布的 r14 APK（历史交付中，SHA256 `e717cb3cc52f2a7f9bf908b7612379cef7e5cbb8a7f7d48eaaaa4413779f9dcf`），热装后重启 autonet 进程，或从设备 `/root/r86s-r17-backup-20261222` 恢复旧脚本再重启进程。r17 自带 conffiles 声明，不覆盖现场 UCI 默认值。不要运行未审计第三方写入脚本。
- 本任务未改 `pcie_mhi.ko` 或原生 MHI 持久设置；回退 autonet 包不会自动切回 `mhi_q`。若以后要回出树驱动，另按 r14 报告回退并重启/切换运行时绑定。
- 未刷最终整机镜像，未写模组固件/NV/EFS/FCC/RF/IMEI。实时无线不稳和 MM 漏 AT 的底层原因仍待进一步定位；本轮没有授权或执行危险模组写入。公开证据仅脱敏遥测、测试/审计摘要和合成截图；真实 UI 截图、原始私有日志、设备标识、模块备份不随仓发布。
