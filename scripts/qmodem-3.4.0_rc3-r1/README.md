# qmodem 3.4.0_rc3-r1：RM502Q-AE PCIe MHI 网卡命名修复

本目录针对 **qmodem 3.4.0_rc3-r1**（派生自上游提交 `cf4185da37e4b4c55d91508b359baaccb0ed8a86`）。
补丁解决 PCIe MHI 的 `rmnet_mhi0.1` 被 netifd 当成 `rmnet_mhi0` 的 8021q VLAN，导致接口报 `DEVICE_CLAIM_FAILED` 的问题。

当前 `feeds.conf.default` 的 qmodem feed 已指向 `zhou1407/QModem`，其 `main` 分支包含修复提交
`e64f1551b147a1807b52e916b6ba3dae788a5da2`。执行 `./scripts/feeds update qmodem` 新拉取的源码已包含修复，
**正常情况下无需再运行本目录的 apply-patch.sh**。

本目录的严格版本门禁脚本只识别原始上游提交 `cf4185d` 的“未打补丁/已打补丁”两种状态，用于历史复现或核对；
对已经包含修复提交的 fork HEAD 会按设计返回 `REFUSED`，不会修改源码。

## 适用版本与锁定信息

| 项目 | 固定值 |
| --- | --- |
| feed 仓库 | `https://github.com/zhou1407/QModem.git` |
| qmodem 上游基线提交 | `cf4185da37e4b4c55d91508b359baaccb0ed8a86` |
| 修复提交（fork main） | `e64f1551b147a1807b52e916b6ba3dae788a5da2` |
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

当前 feed 已指向带修复提交的 fork，执行 `./scripts/feeds update qmodem` 后无需再手工打补丁。
`qmodem-3.4.0_rc3-r1-rm502q.patch` 保留为修复内容对照，与 fork 的修复提交等价。

如需在严格匹配原始上游提交 `cf4185d` 的本地 checkout 上复现补丁，可显式传入源码路径：

```sh
./scripts/qmodem-3.4.0_rc3-r1/apply-patch.sh --check --source /path/to/pristine-QModem
./scripts/qmodem-3.4.0_rc3-r1/apply-patch.sh --source /path/to/pristine-QModem
```

脚本会依次核验补丁文件自身的 SHA-256、`git HEAD`、`version.mk` 中的版本、由 git 历史计算的 r1 release，以及两个目标文件当前处于“原始”还是“已修复”状态。

- 精确的原始状态且工作树没有其他已跟踪改动：`--check` 返回 `CHECK_OK`；实际运行后只改两个文件，并复核修复后的 SHA-256。
- 精确的已修复状态且只有这两个文件相对 HEAD 有改动：返回 `ALREADY_PATCHED`，不重复写入，退出码为 0。
- 其他版本/提交、补丁或源文件哈希不符、工作树有其他已跟踪改动、只打了一部分补丁、补丁不能干净应用：一律返回 `REFUSED`，不写入任何文件。
- 应用后复核失败会自动 `git apply -R` 回退本次补丁并报错。

## 后续构建与部署

本脚本只修改源码 checkout，不代替构建和升级。切换到 fork feed 并更新源码后，需要按现有 imm 构建流程重新生成固件，确保 `rootfs`/镜像内的 `modem_dial.sh`、`pcie_mhi.ko` 为新版本；PCIe MHI 设备的驱动/固件切换需要整机完全断电重启，不能仅用普通重启代替。
