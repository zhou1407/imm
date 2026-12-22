# r11：DW5934E AT 信号、蜂窝控制页与 r1–r3 实测

日期：2026-12-21 至 2026-12-22（Asia/Shanghai）。对象：R86S（N5105，x86_64）+ ImmortalWrt IMM + 原生 `mhi_pci_generic` + DW5934E/T99W640。本文只公开脱敏状态与合成测试数据；不包含 SIM/设备标识、拨号或公网地址、原始 AT 捕获、私有日志或凭据。

## 1. 交付与最终版本

- 新增 `package/luci-app-dw5934e`，最终 **20261221-r3**，MIT，LuCI 菜单「网络 → 蜂窝控制」。r1 初版、r2 标题修复、r3 真实 RPC 参数修复；只有 r3 是最终交付，旧包不得作为最终版本发布。
- `dw5934e-autonet` 仍为 **r10**，`dw5934e-pm-guard` 仍是 r8/r9 的实现与安装文件，三文件 SHA256 未改。未用 LuCI 代码改写它们的恢复、温控或 PCI 电源语义。
- 构建配置仅在分支自有配置中新增 `CONFIG_PACKAGE_luci-app-dw5934e=y` 并把 `CONFIG_MODEMMANAGER_WITH_AT_COMMAND_VIA_DBUS` 打开；`scripts/r86s-dw5934e/check-config.sh` 与 `check-source.sh` 加对应审计。未改原仓基线跟踪文件或 feed 模板。
- r3 LuCI APK 已在本机热装；ModemManager 带 AT D-Bus 支持的包在早期实机步骤已热装，后续 r3 安装没有再次重启 ModemManager 或整机。最终整机镜像已构建审计但**未刷写**。

## 2. 页面显示什么、从哪里来

页面每约 6 秒调用固定只读 `dw5934e status`，显示 RAT（5G/4G）、服务频段、RSRP/RSRQ/RSSI/SINR、PCI、信道/频点、带宽、AT 可用性、自动拨号/ModemManager/温控状态，并提供拨号启停和 APN/协议表单。

AT 数据只走 ModemManager 官方 D-Bus 命令通道，后端只构造一条白名单只读查询 `AT+debug?`；不直接打开、抢占 `/dev/wwan0at0`，不启用永久 debug 日志，不用 QMI/EFS/原始 RF 命令。实际 NR5G_SA 响应含 RAT、nr_band、nr_band_width、nr_channel、nr_pci、nr_rsrp、nr_rsrq、nr_snr；解析只取这些显示字段，分集、运营商 MCC/MNC、TAC/小区标识等明细不进入公开日志或界面。

- `99,99`、缺失、不可解析及越界字段显示为空或 `—`，相应单位隐藏；AT 未授权、无 AT 端口、模组忙/未注册时明确标为不可用，不伪造读数。RAT 可在 AT 不可用时回退 ModemManager，强制制式同样只来自 ModemManager。
- `nr_channel` 是报告值，页面标为 NR-ARFCN；5G NR 只对识别出的 NR5G RAT 做 FR1 全局下行频率换算：`N < 600000` 时 `F = N × 0.005 MHz`，否则 `F = 3000 + (N − 600000) × 0.015 MHz`。例如数学举例 N=630000 → 3150.000 MHz、N=520000 → 2600.000 MHz；公式边界在 N=600000。它是由频点号换算的显示值，不是射频锁频或实测频谱仪频率；文档不发布某次现场的小区读数。
- LTE 只原样显示 EARFCN 和路由给出的制式，4G 频段对应关系不能从单条通用 AT 响应可靠取得，因此不显示假装精确的 LTE 频段换算频率。RSSI 等该响应未提供的项可以是 `—`。
- 公开的 [桌面合成截图](validation/r11/ui-offline-5g-desktop.png)、[移动端合成截图](validation/r11/ui-offline-5g-mobile.png)、[展开诊断合成截图](validation/r11/ui-offline-5g-details.png) 与 [Chrome 测试](validation/r11/browser-shipped-r3.txt) 使用合成数据，不冒充现场读数。现场验证的摘要见第 6 节。

## 3. 控制面、输入与回滚

固定 rpcd 接口只暴露 `status`、`start`、`stop`、`apply`，ACL 只开放这四个 ubus 方法；rpcd 客户端先校验 JSON 结构、只读取两个字符串字段再调用后端，无 shell 拼接输入。所有写操作由 `/var/run/dw5934e-ctl.lock` 原子互斥；只回收确认属主已死亡的锁。

- `stop`：幂等写 `main.enabled=0`，停止自动拨号实例并对 cellular 执行 ifdown。它**不停止 ModemManager 或温控守护**，也不撤销主机侧 `power/control=on`；LAN/SSH 管理通路不是 cellular，不会被此操作关闭。
- `start`：幂等写 `main.enabled=1` 并启动 autonet；若启动失败，恢复此前停用状态。启动只是把控制权交给 autonet 与运营商注册，不把“按钮已提交”误报成“已经联网”。
- `apply`：APN 可为空或 1–100 位 ASCII 字母、数字、点、短横线、下划线；协议只接受 `ipv4`、`ipv6`、`ipv4v6`。只更新适配拥有的 `main.apn`、`main.iptype`。停用状态只保存，下次启动生效；启用状态先停再启使配置落到 `network.cellular`；失败恢复旧两值并尝试恢复。相同值幂等。
- 前端操作时禁用表单、暂停轮询并去重；状态轮询或应用失败不覆盖尚未保存的输入。后台重启或断开时页面保留上次值并标记过期，不把失败状态当作新成功。

协议选项是请求与配置的允许范围，不等于运营商一定分配两族地址或任意网站可达。真实双栈仍需分别查 cellular 接口的 IPv4/IPv6 地址、路由与 ICMP/HTTPS。

### 真实浏览器发现并修复的两个缺陷

1. 主题兼容：r1 把顶部块做成原生 `header`，真实 LuCI 主题给 `header::after` 叠加蓝色横条遮住标题；离线主题简化测试未触发。r2 改为 `div[role="banner"]`，实机重拍确认标题完整。
2. LuCI RPC 契约：r2 的 `rpc.declare` 用数组 `params: ["apn","iptype"]`，却传对象；真实 LuCI 按位置映射，导致抓包为嵌套对象 `{"apn":{"apn":...},"iptype":{...}}`，rpcd 顶层字段为空，后端正确拒绝。旧离线 mock 直接传对象掩盖了问题。r3 改用命名参数声明 `params: { apn: "", iptype: "" }`，并让离线 mock 与真实 rpc 行为一致；r3 实际浏览器停态保存成功。

## 4. 安全边界、为什么不声称根治

没有写模组固件、IMEI、NV、EFS、FCC、RF、SAR，也没有热插拔、刷整机、使用未知 QMI/EFS 或执行用户参考 PDF/截图里的解锁/写入手段。只改了适配后端/LuCI、分支配置与文档，安装了新包，重启过轻量 ModemManager 服务并做运行时恢复动作。

r90 温控守护的哈希与行为未改；它只感知 **主机 CPU 封装温度**，不是模组内部温度。r10 的持续停滞恢复仍为 75 秒门槛、同 boot 最多三次、120 秒冷却、接口/射频存在时不复位；它只对 MM enabled 且无射频的停滞计数，**MM disabled、自然断线 waiting-reconnect、MBIM 事务超时或 reset 预算耗尽不会由它自动解决**。本轮 r3 验收再次核实了这一点：3 次预算已耗尽，即使真实 UI 正常重新启用，仍可能停在 enabled/idle 或 searching；这不是 APN/协议保存失败。

官方 `mmcli --reset` 或运行时 PCI function reset 也可能重启模组固件，内核 `firmware crashed` 行数会增长。它们只是恢复动作，不是修复固件崩溃。任何称“永不再掉线/零崩溃”的说法都没有证据。最终验证见下。

## 5. 构建与隔离验证

最终构建：2026-12-22 09:21:47 +08:00，rc=0；真实包内压缩 JS 与 staging 一致，逐文件 SHA256 核对 rootfs 与 APK。最终 APK 16181 字节、rootfs.minified JS 30014 字节；安装到 R86S 的 `/www/luci-static/resources/view/dw5934e.js` SHA256 与包内一致。ModemManager 包与 r10 构建相同 SHA256，未因 LuCI 文案/参数修复重新编译模组固件。详细清单见 [artifacts-r3.txt](validation/r11/artifacts-r3.txt) 与 [最终构建审计](validation/r11/build-audit-r3.txt)。

| 检查 | 结果 | 证据 |
|---|---|---|
| 后端隔离（合成 AT/MM/UCI 包装） | 15 passed，0 failed，覆盖 5G 实测格式夹具、4G 夹具、缺字段、哨兵、未知/不可用、频率/信道缺失、输入校验、启停幂等、应用一次重启、失败回滚、提交失败、并发/陈旧锁 | [backend-isolated-r3.txt](validation/r11/backend-isolated-r3.txt) |
| rpcd 隔离 | 8 passed，0 failed，覆盖固定 list、委托、APN/协议字段保留、注入只作字面参数、畸形 JSON 不调后端、缺字段空串、多余参数拒绝、后端空输出错误 | [rpcd-isolated-r3.txt](validation/r11/rpcd-isolated-r3.txt) |
| 最终包内 minified JS 的 Chrome 回归 | 9 passed，0 failed，runtimeErrors=0，覆盖桌面 5G、移动端无横向溢出、4G 缺字段未知、AT 不可用提示、校验/脏值轮询保护、提交去重、失败保留输入、启停忙锁与更新、status 失败保留旧值；RPC mock 使用真实命名/位置契约 | [browser-shipped-r3.txt](validation/r11/browser-shipped-r3.txt) |
| 静态审计 | source check PASS、config check PASS；无 QModem/FM350 包恢复，AT 白名单计数为 1，固定动作/命名参数与 hero 语义断言通过；git diff --check rc0 | [source-check-r3.txt](validation/r11/source-check-r3.txt) |

注意：Chrome 回归是本地开发用真实 Chromium + mock RPC/UCI/MM/AT 的离线夹具，不连接模组；4G 和 AT 不可用降级均是合成夹具证据，**不是**现场 4G 实测。实机的 r1/r2 界面/保存缺陷已由 r3 修复；实机可见窗口与未完成项在下节单独写。

## 6. 实机结果：已证实、受限与未完成分开记录

实机工作发生在另一个会话已把持久驱动从内核原生栈切换为外树 `pcie_mhi/mhi_q` 之后。为完成验收，按用户在问题卡中的明确选择 **temporary-native**，只在本启动内运行时从 `mhi_q` 解绑、绑定 `mhi-pci-generic` 并做运行时 function reset；没有覆盖对方持久模块/启动配置。原生/外树驱动存在持久配置冲突；原会话设置的模块与备份不属本次改动，也不在公开仓发布私有阻塞原始记录。原生栈验收时 `runtime_status=unsupported` 但 guard 生效；验收后按选择恢复 `mhi_q`，不能把原生 AT 页面宣传为与该外树栈兼容。

### 6.1 已验证的实际结果

- **最终 r3 实际页面 PASS**：2026-12-22 09:41:57（+08:00，设备 uptime 3259 秒，boot `d760d235…` 原生驱动临时验收窗），真实 Chrome 登录 R86S LuCI，真实 RPC，0 runtime errors。设备状态为 autonet `connected/netifd-interface-up`，ModemManager `connected`、归属网络 `home`、`5g nr`，cellular 接口 up=true/pending=false、IPv4 地址计数 1、IPv6 地址计数 1，两族路由计数非零；main 与 network 的 APN 都是 `3gnet`、ip 类型都是 `ipv4v6`，enabled=1。
- 该真实页面实际显示 **5G**、频段 **n78**、数据源 **AT+debug?**，服务小区卡片显示 RAT/频段/信道/PCI/带宽与按 FR1 公式算出的中心频率，RSRP/RSRQ/SINR 为具体数值、RSSI 该次为 `—`。展开诊断确认自动拨号已连接、ModemManager 已注册 5G NR、AT 只读通道可用、温控保护生效，主机 CPU 封装温度约 **31°C**、热保护触发 0 次。完整脱敏字段快照见 [最终 r3 实机摘要](validation/r11/live-sanitized-r3.txt)，不公开含现场小区标识的真实截图或原始日志。
- 最终 r3 在该验收窗 `power/control=on`，driver=`mhi-pci-generic`，guard `status=protecting/mode=protect/reapply_count=7`，此时内核 `firmware crashed` 行数 **10**（历史累计，非零）。这一短暂 READY 窗没有增加；约 30–60 秒后再次自然掉线成 `waiting-reconnect / retry-throttled`、MM disabled、无接口、两族连通探针失败。后续无法保证留存连接，不能把本次 PASS 写成长期稳定。
- r2 也曾有一次 clean 实际 baseline PASS（显示 5G/n78、AT 来源、已连接、AT 可用、guard 生效），随后 r3 修正真实 RPC。r3 的真实停态保存成功：浏览器显示「配置已保存；拨号当前已停止，下次启动时生效。」并实际把 main 写为合成 `example.invalid`/`ipv4`，而 network 保留旧值；恢复 `3gnet`/`ipv4v6` 也经 UI 保存成功。r2 真实 UI `停止拨号` 后 enabled=0/initrc非0/接口 down/无地址，保护仍 on/protecting；r2/r3 真实点击 `启动拨号` 确实使 enabled=1 并启动 autonet 请求，但不能将随后首次恢复失败归为按钮失败，也不能把外部恢复后的连接全都归因为按钮成功。
- 构建、审计和包内实际 minified JS 的本地测试见第 5 节；它们证明控制、校验、回滚和降级的代码路径，但不是实机网络稳定测试。

### 6.2 恢复动作及其影响（全部列为实测）

- 原生临时验收 boot 初始 `firmware crashed` 行数 0；r10 的自动恢复预算在同 boot 内共触发 **3 次**，行数依次 **0→2→4→6**，持久计数 `radio-reset-count=3`。每次 reset 都是既有有界恢复策略实际执行，也反映当时底层已失联；之后预算耗尽，即使新 UI 重新启用拨号，若 MM enabled/idle 不再有新额度，仍不会自行复位。自然掉线进入 MM disabled、waiting-reconnect/retry-throttled，本就不满足 r10 的 enabled+无射频停滞条件。
- 为恢复验证窗口，做过多次轻量 `/etc/init.d/modemmanager restart`（没有整机重启、没有改持久驱动文件），有时需要重新枚举才出现缺失的 AT 端口；初次枚举仅有 net/at/qcdm、缺 MBIM 时，一次官方 `mmcli --reset` 只返回 `Core.Unsupported`，不记作成功复位也未增加崩溃行。
- 一次运行时 `/sys/bus/pci/devices/0000:04:00.0/reset`（PCI function reset）在临时原生验证中用于恢复端口，确曾重新得到 AT/MBIM/qcdm、之后 MM 重新建链双栈，但当时没有新增崩溃行；它不能替代持久的驱动修复，不表示以后也可不评估地重复。
- 最终成功捕获 r3 前，为重新获得连接有 **两次成功的官方 `mmcli --reset`**，内核 crash 行数 **6→8→10**，每次伴随短时重枚举；最终 r3 PASS 在第二次成功复位并重新启动 ModemManager 后的短窗内。早先还有多次为恢复所做的尝试，不能把整个过程描述成“仅一次 reset”或“零崩溃”。所有官方复位均在已验证的 host guard `on/protecting` 下进行，温度约 30–33°C、trips=0；它们重启了模组侧，不是主机重启或固件刷写。

### 6.3 未完成/受底层限制的验收项

- **没有现场 4G 实测**：4G 解析和缺失信号降级由合成夹具验证；现场连接成功窗为 5G NR SA / n78，LTE 曾在恢复阶段短暂出现（ModemManager 显示 lte），但没有在此窗完成 r3 UI/AT 4G 页面验收。
- **没有完成启用状态下的三种协议逐一实测**：离线证明 ipv4/ipv6/ipv4v6 的严格输入校验、保存、停态不误写 network、启用状态先停再启、失败回滚与互斥；实机证明 r3 停态保存、恢复默认配置和真实 ipv4v6 双栈地址存在。`仅 IPv4`、`仅 IPv6` 实机各分配单族地址及相应独立 HTTPS/ICMP 的逐一通过记录**未取得**，且最终成功窗未重做四类 egress 探针；最终在约 30–60 秒后掉线，无法将其伪记为全项通过。
- 没有声称原生 AT 页面与 `mhi_q` 兼容：最终按用户选择恢复外树驱动，之后的持久启动仍由该驱动决定；不修改另一个会话的模块文件/备份或重启整机。

### 6.4 验收后的运行时恢复

- 最终已执行运行时 `mhi-pci-generic/unbind` 后绑定 `mhi_q`，不改持久模块/autoload 配置、不整机重启。恢复后只读核实 `/sys/bus/pci/devices/0000:04:00.0/driver` → `mhi_q`，存在 `/dev/mhi_ADB`、`/dev/mhi_BHI`、`/dev/mhi_DIAG`、`/dev/mhi_DUN`、`/dev/mhi_LOOPBACK`、`/dev/mhi_QMI0`，不再有 `/dev/wwan*`；autonet `waiting-mbim-node/pci-0000:04:00.0-driver-bound`，guard `waiting-device/mode=protect`（不再把原生驱动下使用的 `on` 当作当前外树驱动有 active runtime PM；`power/control` 状态文件值保留 `on`，`runtime_status=unsupported`），MM 不再枚举该模组。`/etc/modules.d/99-pcie-mhi` 仍为 `pcie_mhi`，`/lib/modules/6.18.67/pcie_mhi.ko` SHA256 `5b2f712a…` 与本任务开始前另一会话部署的指纹一致。也就是说本次临时验收不改写持久出树栈，恢复后原有原生 MBIM/AT 页面暂不可用；交还设备时 cellular 并非已连接。


## 7. 安装、回退与复验命令

构建配置在 `configs/r86s-dw5934e-imm.config`；只构建包可走 `make package/luci-app-dw5934e/compile V=s`（或完整 `./scripts/r86s-dw5934e/build-image.sh`）。热装仅替换 LuCI 包：

```sh
apk add --allow-untrusted --no-network /tmp/dw5934e-luci-20261221-r3.apk
sha256sum /www/luci-static/resources/view/dw5934e.js   # 期望 2acaaec...为前缀的最终哈希，见 artifacts-r3.txt
/etc/init.d/rpcd restart   # 正常安装会自动更新 rpcd；如已热启无需无谓重启
```

r8/r9/r10 运行文件不动。要回退图形界面，可仅卸载最终 LuCI 包并从本机安装前备份恢复 r11 前文件清单（本机私有备份 `/root/r86s-luci-backup-20261221`）。不要删除 autonet 配置/服务或停用温控守护；若只停 UI 面板，SSH/自动拨号仍工作。恢复原始 ModemManager/radios 需要在维护窗内用早先私有备份并以整机镜像回退为最终方案；不要公开备份内容。

若回到并发会话设置的持久 `pcie_mhi/mhi_q` 外树驱动，本页的 MBIM/原生 AT/MM 数据源可能显示不可用；此时不是前端伪造数据，而是两种驱动栈的接口不匹配。LuCI 尚未声称兼容 `mhi_q`。重启后的持久驱动仍以该会话设置的模块为准，本文不修改其文件。

复验建议：先在 SSH 只读确认 `power/control=on`、驱动与温控正常，再查看 LuCI 显示；APN/IP 模式切换会导致重连，避免在唯一管理链路上做批量试验。观察 `dw5934e-autonet` 状态、MM 注册与 cellular 的真实两族地址/路由/连通性，而不是仅看按钮文字。若 MM disabled 或 reset 计数已满，r10 不会无限重试；先收集日志再决定维护操作。
