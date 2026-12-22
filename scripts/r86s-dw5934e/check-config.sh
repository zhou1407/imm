#!/bin/sh
# Read-only validation of a normalized OpenWrt .config for this adaptation.
# Usage: check-config.sh [path-to-.config]
set -eu

cfg="${1:-.config}"
[ -f "$cfg" ] || { echo "check-config: no config at $cfg" >&2; exit 2; }
failed=0

require_y() {
    if grep -qx "CONFIG_$1=y" "$cfg"; then
        echo "ok: CONFIG_$1=y"
    else
        echo "FAIL: expected CONFIG_$1=y" >&2
        failed=1
    fi
}

require_unset() {
    if grep -qx "# CONFIG_$1 is not set" "$cfg"; then
        echo "ok: CONFIG_$1 is not set"
    else
        echo "FAIL: expected CONFIG_$1 to be unset" >&2
        failed=1
    fi
}

for sym in \
    TARGET_x86 TARGET_x86_64 TARGET_x86_64_DEVICE_generic \
    LINUX_6_18 TARGET_ROOTFS_SQUASHFS TARGET_ROOTFS_EXT4FS \
    GRUB_EFI_IMAGES TARGET_IMAGES_GZIP USE_APK \
    PACKAGE_kmod-mhi-bus PACKAGE_kmod-mhi-pci-generic PACKAGE_kmod-wwan \
    PACKAGE_kmod-mhi-wwan-ctrl PACKAGE_kmod-mhi-wwan-mbim \
    PACKAGE_modemmanager PACKAGE_libmbim PACKAGE_mbim-utils \
    PACKAGE_libqmi PACKAGE_qmi-utils PACKAGE_luci-proto-modemmanager \
    PACKAGE_dw5934e-autonet PACKAGE_dw5934e-mm-probe-rule PACKAGE_luci-app-dw5934e PACKAGE_pciutils \
    MODEMMANAGER_WITH_NETIFD MODEMMANAGER_WITH_MBIM MODEMMANAGER_WITH_QMI \
    MODEMMANAGER_WITH_QRTR MODEMMANAGER_WITH_BUILTIN_PLUGINS MODEMMANAGER_WITH_AT_COMMAND_VIA_DBUS
do
    require_y "$sym"
done

require_unset PACKAGE_kmod-mtk-t7xx
require_unset PACKAGE_kmod-mhi-net

if grep -in 'qmodem' "$cfg" >/dev/null; then
    echo "FAIL: QModem-related lines remain in $cfg:" >&2
    grep -in 'qmodem' "$cfg" >&2 || true
    failed=1
else
    echo "ok: no qmodem string in $cfg"
fi

if [ "$failed" -ne 0 ]; then
    echo "RESULT: config check FAILED" >&2
    exit 1
fi
echo "RESULT: config check PASS ($cfg)"
