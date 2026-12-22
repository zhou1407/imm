# luci-app-dw5934e

R86S（N5105，x86_64）+ ImmortalWrt IMM + Foxconn DW5934E/T99W640 的蜂窝控制页，包版本
20261221-r3，MIT。它只管理本适配的 cellular 接口及 dw5934e-autonet 配置，不替代
luci-proto-modemmanager，不安装 QModem/FM350 组件。

## 页面与数据来源

LuCI「网络 → 蜂窝控制」每约 6 秒读一次 ubus dw5934e/status。页面提供：

- 制式（4G/5G）、服务频段、RSRP/RSRQ/RSSI/SINR、物理小区标识、信道/频点、网络报告的
  信道带宽；NR 显示 NR-ARFCN，LTE 显示 EARFCN。
- 拨号启停、APN 与 IP 协议（仅 IPv4、仅 IPv6 或 IPv4+IPv6）配置。停止态保存只写入
  dw5934e-autonet.main 的 APN/iptype，启动时由 autonet 同步到 network.cellular；运行态
  保存会经过受控的停止/启动，连接结果以后端状态为准。不在保存瞬间虚报已联网。
- 连接、ModemManager 注册、AT 可用性、host CPU 封装温度和 r8/r9 温控守护状态。

信号只取一次白名单只读诊断：通过官方 ModemManager D-Bus AT 命令通道发送
`AT+debug?`。为此构建配置启用 `CONFIG_MODEMMANAGER_WITH_AT_COMMAND_VIA_DBUS=y`。
本包不启用 --debug 日志、不直接打开 AT 端口、不轮询 QMI/EFS、不写固件、IMEI、NV、
FCC、RF 或 SAR。解析在 `root/usr/sbin/dw5934e-ctl`：

- 实测 NR5G_SA 响应有 RAT、nr_band、nr_band_width、nr_channel、nr_pci、rsrp/rsrq/snr 等字段；
  数值去除单位并逐项范围检查，`99,99` 等哨兵或缺失值保留为空/—。AT 不可用时页面上
  标出原因，制式仅回退到 ModemManager 的 5gnr/lte，不伪造频点或信号值。
- 仅对已识别 5G NR 的 NR-ARFCN 做 FR1 下行中心频率换算：N < 600000 时
  `F = N × 0.005 MHz`，否则 `F = 3000 + (N − 600000) × 0.015 MHz`。4G 只显示
  EARFCN，不按未知 LTE 频段擅自换算频率；结果只是频率换算而非锁频操作。
- 实机 5G/n78 页面曾多次读取到不同 NR-ARFCN 与换算频率，说明数值随实际遥测变化，
  不是静态占位；现场小区读数不写入公开文档，离线夹具中的数字只用于合成测试。

## 控制边界

后端 `root/usr/sbin/dw5934e-ctl` 的四个命令由固定 rpcd 接口暴露，ACL 只允许调用
dw5934e 的 status/start/stop/apply：

- `status`：只读 UCI、ModemManager 摘要、温控状态和单条白名单 AT 查询。
- `stop`：幂等设置 main.enabled=0，停止 autonet 并 ifdown cellular；不停止
  ModemManager 或 dw5934e-pm-guard，不撤销其保护策略。LAN/SSH 不是 cellular 接口。
- `start`：幂等设置 main.enabled=1 并启动 autonet；启动失败回滚到此前停用状态。
- `apply`：先严格校验 APN（空值允许自动分配；非空为 1–100 位 ASCII 字母、数字、点、
  短横线或下划线）与 iptype（ipv4/ipv6/ipv4v6），仅写 main.apn/iptype；无变化时幂等。
  停用状态只保存。启用状态先停 autonet/cellular 再启动，失败恢复旧两个值并尝试重启。
  修改 IP 模式会使接口重连；实际分配哪些族还取决于运营商和网络。双栈不保证所有
  目的地址都有 IPv6 路由，真实连通性需分别验证。

动作由 /var/run/dw5934e-ctl.lock 原子互斥；只回收已确认死亡属主的锁。r11 不改变 r10
的 75 秒连续停滞门槛、每启动最多三次/120 秒冷却，不改变 r8/r9 runtime-PM guard 或
温控回退。r10 只在 MM enabled、无射频/接口时计停滞；MM disabled 或自然断线后进入
waiting-reconnect 时不会自动复位，需要另行诊断和恢复。AT 轮询、GUI 和这些恢复动作都
不是对底层固件稳定性的根治。

前端用 LuCI rpc 的**命名参数声明** `params: { apn: '', iptype: '' }` 配合对象调用；
数组声明会被 LuCI 按位置取值，不能把对象传给数组声明。rpcd 用 jshn 校验输入 JSON
后只读取这两个字符串字段。操作期间禁用表单并暂停轮询，避免重复提交；轮询或应用失败
不会静默覆盖尚未保存的输入。hero 为 div[role=banner]，避免真实 LuCI 主题在全局原生
header 上叠加装饰条遮住标题。

## 构建与开发检查

本包通过 IMM 的 luci.mk 构建，需使用 `configs/r86s-dw5934e-imm.config` 中的 AT 选项；
安装依赖 dw5934e-autonet、luci-base、rpcd、jshn，包为架构无关（all）。查看修改时运行：

```sh
sh scripts/r86s-dw5934e/check-source.sh
sh scripts/r86s-dw5934e/check-config.sh
```

隔离回归位于 `scripts/r86s-dw5934e/test-luci-backend.py` 与 `test-luci-rpcd.py`，用合成
遥测验证解析、4G/5G/缺字段、输入校验、幂等及失败回滚；不连接实机或写设备。真实
隔离 Chrome 回归与脱敏实机证据见文档 `docs/r86s-dw5934e-imm/r11-AT信号与LuCI控制实测.md`，
其中明确区分离线合成数据测试、实机成功的窗口与受底层失联阻断的验收项。
