# qmodem 3.4.0_rc3-r1：RM502Q-AE PCIe MHI 网卡命名修复

本目录只适用于 **qmodem 3.4.0_rc3-r1**，上游提交固定为 `cf4185da37e4b4c55d91508b359baaccb0ed8a86`。
补丁解决 PCIe MHI 的 `rmnet_mhi0.1` 被 netifd 当成 `rmnet_mhi0` 的 8021q VLAN，导致接口报 `DEVICE_CLAIM_FAILED` 的问题。

> 截至 2026-12-29，FUjr/QModem 上游 main 仍为 `cf4185d`，相关 PR #272 尚未合并。本补丁不会被 feeds 或构建流程自动应用；
> feed 更新后必须重新评估，不能把本目录的脚本当作通用补丁运行。

## 适用版本与锁定信息

| 项目 | 固定值 |
| --- | --- |
| qmodem 源提交 | `cf4185da37e4b4c55d91508b359baaccb0ed8a86` |
| `QMODEM_VERSION` | `3.4.0_rc3`（`version.mk:26`） |
| `PKG_RELEASE` | `1`（r1，按 `version.mk` 的 commit count 规则计算） |
| 补丁文件 SHA-256 | `f5b198e9f538b23343258ac74c4f3da11336b55356776ed1b819c485118cc34a` |
| `modem_dial.sh` 原始 SHA-256 | `170f4882d9bd52b748562575968faaddd4e39d5f46445e697cb542756cd9390d` |
| `modem_dial.sh` 修复后 SHA-256 | `a17ce3806f36d2bfcd9a447be1ae52de41db13af5edd1f377cf8d8898885f6fe` |
| `mhi_netdev_quectel.c` 原始 SHA-256 | `3d1876abf0992e022e3a5ca474882a99d97552f5ac729e51fd0409c9cc61482e` |
| `mhi_netdev_quectel.c` 修复后 SHA-256 | `93263d722721941dd496bc71047408b33310ef69f5321b4e8f8d361f624575a7` |

## 修复内容

仅修改 `feeds/qmodem` 中以下两个文件：

1. `driver/quectel_MHI/src/devices/mhi_netdev_quectel.c`：`rmnet_vnd_register_device()` 将 QMAP 子接口名从 `%.12s.%d` 改为 `%.12s_%d`（`rmnet_mhi0.1` → `rmnet_mhi0_1`），避免 netifd 的 `.` 名称被识别为 VLAN 的逻辑。
2. `application/qmodem/files/usr/share/qmodem/modem_dial.sh`：`qmi_dial()` 提取 QMI 控制接口时兼容新旧两种命名，将 `rmnet_mhi0_1` / `rmnet_mhi0.1` 都还原为 `rmnet_mhi0`。

对应的 unified diff 见 `qmodem-3.4.0_rc3-r1-rm502q.patch`。

## 用法

在 imm 仓库根目录执行（默认读取 `./feeds/qmodem`）：

```sh
./scripts/qmodem-3.4.0_rc3-r1/apply-patch.sh --check   # 只检查，不写入文件
./scripts/qmodem-3.4.0_rc3-r1/apply-patch.sh           # 严格校验后应用
```

也可以显式指定另一份 qmodem feed checkout：

```sh
./scripts/qmodem-3.4.0_rc3-r1/apply-patch.sh --check --source /path/to/QModem
```

脚本会依次核验补丁文件自身的 SHA-256、`git HEAD`、`version.mk` 中的版本、由 git 历史计算的 r1 release，以及两个目标文件当前处于“原始”还是“已修复”状态。

- 精确的原始状态且工作树没有其他已跟踪改动：`--check` 返回 `CHECK_OK`；实际运行后只改两个文件，并复核修复后的 SHA-256。
- 精确的已修复状态且只有这两个文件相对 HEAD 有改动：返回 `ALREADY_PATCHED`，不重复写入，退出码为 0。
- 其他版本/提交、补丁或源文件哈希不符、工作树有其他已跟踪改动、只打了一部分补丁、补丁不能干净应用：一律返回 `REFUSED`，不写入任何文件。
- 应用后复核失败会自动 `git apply -R` 回退本次补丁并报错。

## 后续构建与部署

本脚本只修改源码 checkout，不代替构建和升级。应用后需要按现有 imm 构建流程重新编译 `kmod-pcie_mhi` 与 `qmodem` 两个包并安装；PCIe MHI 设备的驱动/固件切换需要整机完全断电重启，不能仅用普通重启代替。
