#!/bin/sh
# Read-only diagnostics for an R86S / DW5934E target. Prints to stdout.
# Usage on the target: sh collect-diag.sh > /tmp/r86s-dw5934e-diag.txt 2>&1
# WARNING: mmcli output can contain IMEI/IMSI/ICCID. Redact before sharing.
set -u
PATH=/usr/sbin:/usr/bin:/sbin:/bin

section() { printf '\n===== %s =====\n' "$1"; }
show_file() {
    if [ -r "$1" ]; then
        printf '%s: ' "$1"
        cat "$1" 2>/dev/null || true
    else
        echo "$1: <absent>"
    fi
}

section "host"
echo "collected_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || true)"
uname -a 2>&1 || true
show_file /etc/openwrt_release
show_file /etc/os-release
show_file /proc/cmdline
uptime 2>&1 || true

section "PCI"
if command -v lspci >/dev/null 2>&1; then
    lspci -nn 2>&1 || true
else
    echo "lspci not installed"
fi
for dev in /sys/bus/pci/devices/*; do
    [ -r "$dev/vendor" ] || continue
    vendor=$(cat "$dev/vendor" 2>/dev/null) || continue
    device=$(cat "$dev/device" 2>/dev/null) || continue
    bdf=${dev##*/}
    case "$vendor:$device" in
        0x105b:0xe11d|0x105b:0xe11e|0x105b:0xe118|0x17cb:0x0309)
            echo "--- $bdf $vendor:$device ---"
            for f in driver modalias power/control power/runtime_status power/autosuspend_delay_ms; do
                if [ -e "$dev/$f" ]; then
                    value=$(readlink "$dev/$f" 2>/dev/null || cat "$dev/$f" 2>/dev/null || true)
                    printf '%s: %s\n' "$f" "$value"
                else
                    printf '%s: <absent>\n' "$f"
                fi
            done
            if command -v lspci >/dev/null 2>&1; then
                lspci -vv -s "$bdf" 2>&1 | sed -n '1,100p' || true
            fi
            ;;
        0x105b:*)
            echo "other Foxconn PCI function: $bdf $vendor:$device (not targeted by autonet)"
            ;;
    esac
done

section "kernel modules"
lsmod 2>/dev/null | grep -Ei 'mhi|wwan|t7xx|qmi|cdc_mbim' || true
for m in mhi mhi_pci_generic wwan mhi_wwan_ctrl mhi_wwan_mbim mtk_t7xx; do
    if [ -d "/sys/module/$m" ]; then echo "loaded: $m"; else echo "not loaded: $m"; fi
done

section "dmesg (filtered, last 200 lines)"
dmesg 2>&1 | grep -Ei 'mhi|wwan|dw5934|t99w640|modemmanager|qmi|mbim' | tail -n 200 || true

section "wwan devices"
ls -l /dev/wwan* 2>&1 || true
for w in /sys/class/wwan/*; do
    [ -e "$w" ] || continue
    echo "sysfs: $w"
    for f in uevent device; do
        [ -e "$w/$f" ] && { echo "  $f:"; sed -n '1,30p' "$w/$f" 2>/dev/null || true; }
    done
done

section "ModemManager"
if command -v mmcli >/dev/null 2>&1; then
    mmcli -L 2>&1 || true
    ids=$(mmcli -L 2>/dev/null | sed -n 's#.*/Modem/\([0-9][0-9]*\).*#\1#p')
    for id in $ids; do
        echo "--- mmcli -m $id -K ---"
        mmcli -m "$id" -K 2>&1 || true
    done
else
    echo "mmcli not installed"
fi

section "dw5934e-autonet"
if command -v dw5934e-autonet >/dev/null 2>&1; then
    dw5934e-autonet status 2>&1 || true
else
    echo "dw5934e-autonet not installed"
fi
show_file /var/run/dw5934e-autonet/state

section "UCI"
if command -v uci >/dev/null 2>&1; then
    echo "--- dw5934e-autonet ---"
    uci -q show dw5934e-autonet || true
    echo "--- network.cellular ---"
    uci -q show network.cellular || true
    echo "--- firewall.wan.network ---"
    uci -q get firewall.wan.network || true
else
    echo "uci not found"
fi

section "network"
if command -v ip >/dev/null 2>&1; then
    ip addr 2>&1 || true
    echo "--- routes ---"
    ip route 2>&1 || true
fi
if command -v ubus >/dev/null 2>&1; then
    echo "--- ubus network.interface.cellular status ---"
    ubus call network.interface.cellular status 2>&1 || true
fi

section "installed packages and services"
if command -v apk >/dev/null 2>&1; then
    apk list --installed 2>/dev/null | grep -Ei 'modemmanager|mhi|wwan|dw5934|qmodem|qmi|libmbim|pciutils' || true
fi
ls -l /etc/rc.d 2>/dev/null | grep -E 'modemmanager|dw5934e|qmodem' || true
ls /etc/init.d 2>/dev/null | grep -Ei 'modemmanager|dw5934e|qmodem' || true

section "logread (filtered, last 120 lines)"
logread 2>/dev/null | grep -Ei 'dw5934e|ModemManager|mhi|wwan' | tail -n 120 || true

echo
echo "Done. Review/redact subscriber identifiers before sharing this file."
