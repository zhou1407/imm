#!/bin/sh
# Static hygiene checks for the source tree. Does not build or touch a device.
# Usage: check-source.sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
cd "$ROOT"
failed=0
note_fail() { echo "FAIL: $*" >&2; failed=1; }

feeds_template=configs/r86s-dw5934e-imm.feeds.conf
if [ ! -f "$feeds_template" ]; then
    note_fail "missing branch-owned feeds template: $feeds_template"
elif ! grep -qE '^[[:space:]]*(src-git|src-link)[[:space:]]+' "$feeds_template"; then
    note_fail "branch-owned feeds template has no feed sources: $feeds_template"
elif grep -qE '^[[:space:]]*src-git[[:space:]]+qmodem([[:space:];]|$)' "$feeds_template"; then
    note_fail "branch-owned feeds template still contains a qmodem feed"
else
    echo "ok: branch-owned feeds template has no qmodem feed"
fi

if [ -e feeds.conf ]; then
    if [ -f "$feeds_template" ] && cmp -s "$feeds_template" feeds.conf; then
        echo "ok: local feeds.conf matches branch-owned template"
    else
        note_fail "local feeds.conf differs from branch-owned template; move it aside and rerun build-image.sh"
    fi
else
    echo "ok: no divergent local feeds.conf (build-image.sh creates it from the branch template)"
fi

for stale in feeds/qmodem.index feeds/qmodem package/feeds/qmodem; do
    [ ! -e "$stale" ] || note_fail "stale QModem feed item exists: $stale (remove feeds/package links and rerun feeds)"
done

leftovers=$(find package target/linux -type f \( -iname '*qmodem*' -o -iname '*t7xx*' -o -iname '*fm350*' \) -print 2>/dev/null || true)
if [ -n "$leftovers" ]; then
    printf '%s\n' "$leftovers" | sed 's/^/FAIL: leftover file: /' >&2
    failed=1
else
    echo "ok: no QModem/T7xx/FM350 files under package/ or target/linux/"
fi

patch_file=target/linux/x86/patches-6.18/950-bus-mhi-host-pci_generic-dw5934e-autosuspend-5000ms.patch
[ -f "$patch_file" ] || note_fail "missing x86 autosuspend patch: $patch_file"
if [ -f "$patch_file" ]; then
    grep -q '^+#define AUTOSUSPEND_DELAY_MS 2000' "$patch_file" || note_fail "patch lacks AUTOSUSPEND_DELAY_MS change"
    grep -qE '^\+[[:space:]]*\.autosuspend_delay = 5000,' "$patch_file" || note_fail "patch lacks DW5934e 5000 ms delay"
fi

if grep -q 'skip wireless interfaces' package/dw5934e-autonet/Makefile 2>/dev/null; then
    note_fail "package Makefile still contains the BPI-R4 ModemManager hotplug gate"
fi

autonet_conf=package/dw5934e-autonet/files/etc/config/dw5934e-autonet
if [ "$(sed -n "s/^[[:space:]]*option apn '\([^']*\)'.*/\1/p" "$autonet_conf" 2>/dev/null)" = '3gnet' ]; then
    echo "ok: autonet default APN is China Unicom 3gnet"
else
    note_fail "autonet default APN is not 3gnet: $autonet_conf"
fi

autonet_script=package/dw5934e-autonet/files/usr/sbin/dw5934e-autonet
if [ "$(sed -n "s/^[[:space:]]*option iptype '\([^']*\)'.*/\1/p" "$autonet_conf" 2>/dev/null)" = 'ipv4v6' ] && \
   grep -Fq 'network_set_if_changed "$iface.iptype" "$iptype"' "$autonet_script" 2>/dev/null && \
   grep -Fq "state_set 'configuration-error' 'invalid-iptype'" "$autonet_script" 2>/dev/null; then
    echo 'ok: autonet default requests IPv4/IPv6 and propagates a validated iptype setting'
else
    note_fail "autonet default/iptype propagation is missing: $autonet_script"
fi

if [ "$(sed -n "s/^[[:space:]]*option force_connection '\([^']*\)'.*/\1/p" "$autonet_conf" 2>/dev/null)" = '0' ] && \
   grep -Fq 'network_set_if_changed "$iface.force_connection" "$force"' "$autonet_script" 2>/dev/null && \
   grep -Fq "state_set 'configuration-error' 'invalid-force-connection'" "$autonet_script" 2>/dev/null && \
   grep -Fq 'configure_interface "$iface" "$sysdev" "$apn" "$pin" "$roaming" "$iptype" "$force"' "$autonet_script" 2>/dev/null; then
    echo 'ok: autonet new default disables force_connection tight restart; r9 propagates validated value'
else
    note_fail "autonet force_connection default/propagation is missing: $autonet_script"
fi

if grep -Fq 'sub(/[[:space:]]+$/, "", key)' "$autonet_script" 2>/dev/null && \
   grep -Fq 'wan_zone_section()' "$autonet_script" 2>/dev/null && \
   grep -Fq 'uci add_list "firewall.$section.network=$iface"' "$autonet_script" 2>/dev/null; then
    echo "ok: autonet r4 has mmcli key-padding trim and WAN zone name lookup"
else
    note_fail "autonet missing R86S r4 parser or WAN zone lookup fix: $autonet_script"
fi

if grep -Fq 'interface_pending()' "$autonet_script" 2>/dev/null && \
   grep -Fq 'action=add,name=$name,subsystem=wwan' "$autonet_script" 2>/dev/null && \
   grep -Fq '[ "$failed" = 0 ] && echo 1 > "$STATE_DIR/target-coldplug-reported"' "$autonet_script" 2>/dev/null; then
    echo 'ok: autonet r5 retries WWAN port reports and guards pending netifd setup'
else
    note_fail "autonet missing R86S r5 cold-plug or pending retry fix: $autonet_script"
fi

if grep -Fq 'radio_recovery()' "$autonet_script" 2>/dev/null && \
   grep -Fq '"$count" -lt 3 ] || return 1' "$autonet_script" 2>/dev/null && \
   grep -Fq 'mmcli -m "$modem" --timeout=45 --reset' "$autonet_script" 2>/dev/null && \
   grep -Fq 'watch="$STATE_DIR/radio-stall-since"' "$autonet_script" 2>/dev/null && \
   grep -Fq 'echo "$watch_since" > "$watch" || return 1' "$autonet_script" 2>/dev/null && \
   grep -Fq 'age=$((now - watch_since))' "$autonet_script" 2>/dev/null && \
   grep -Fq 'local iface="$1" modem="$2" facts state reg tech now=0 age count=0 last_reset=0 watch_since=0' "$autonet_script" 2>/dev/null && \
   ! grep -Fq 'anchor="$last"' "$autonet_script" 2>/dev/null; then
    echo 'ok: autonet r10 times bounded official MM reset from contiguous stall, independent of ifup retries'
else
    note_fail "autonet missing R86S r10 stall timer or bounded cold-boot radio recovery: $autonet_script"
fi

if grep -Fq 'modemmanager_recovery()' "$autonet_script" 2>/dev/null && \
   grep -Fq 'if modemmanager_recovery "$iface" "$modem"; then return 0; fi' "$autonet_script" 2>/dev/null && \
   grep -Fq 'if radio_recovery "$iface" "$modem"; then return 0; fi' "$autonet_script" 2>/dev/null && \
   grep -Fq 'initializing|enabling|disabling|disconnecting|connecting)' "$autonet_script" 2>/dev/null && \
   grep -Fq 'state_set '"'"'connecting'"'"' "modemmanager-$state"' "$autonet_script" 2>/dev/null && \
   grep -Fq 'watch="$STATE_DIR/mm-enable-stall-since"' "$autonet_script" 2>/dev/null && \
   grep -Fq '[ "$age" -lt 30 ]' "$autonet_script" 2>/dev/null && \
   grep -Fq '[ "$count" -ge 3 ]' "$autonet_script" 2>/dev/null && \
   grep -Fq '[ $((now - last_enable)) -lt 120 ]' "$autonet_script" 2>/dev/null && \
   grep -Fq 'echo $((count + 1)) > "$STATE_DIR/mm-enable-count"' "$autonet_script" 2>/dev/null && \
   grep -Fq 'echo "$now" > "$STATE_DIR/mm-enable-last"' "$autonet_script" 2>/dev/null && \
   grep -Fq "state_set 'waiting-modemmanager' 'enable-recovery-exhausted'" "$autonet_script" 2>/dev/null && \
   grep -Fq 'mmcli -m "$modem" --timeout=45 --enable' "$autonet_script" 2>/dev/null && \
   [ "$(grep -Ev '^[[:space:]]*#' "$autonet_script" | grep -c -E -- '--(enable|reset)([[:space:]]|$)' )" -eq 2 ] && \
   [ "$(grep -Fc ' --enable' "$autonet_script")" -eq 1 ] && \
   grep -Fq 'option radio_recovery '"'"'1'"'"'' "$autonet_conf" 2>/dev/null; then
    echo 'ok: autonet r12 preserves MM transition states, bounds official enable separately from reset, and settles exhausted attempts'
else
    note_fail "autonet missing R86S r12 transition guard or bounded separate enable recovery: $autonet_script"
fi

if grep -Fq 'modemmanager_service_recovery()' "$autonet_script" 2>/dev/null && \
   grep -Fq 'case "$state" in enabled|searching) : ;; *) rm -f "$watch"; return 1;; esac' "$autonet_script" 2>/dev/null && \
   grep -Fq 'case "$reg" in idle|unknown|searching|'"'"'--'"'"'|'"'"''"'"') ;; *) rm -f "$watch"; return 1;; esac' "$autonet_script" 2>/dev/null && \
   grep -Fq 'mm_service_restart() {' "$autonet_script" 2>/dev/null && \
   grep -Fq '/etc/init.d/modemmanager restart >/dev/null 2>&1' "$autonet_script" 2>/dev/null && \
   [ "$(grep -Fc '/etc/init.d/modemmanager restart' "$autonet_script" 2>/dev/null)" -eq 1 ] && \
   grep -Fq 'watch="$STATE_DIR/mm-missing-since"' "$autonet_script" 2>/dev/null && \
   grep -Fq '[ "$age" -lt 90 ]' "$autonet_script" 2>/dev/null && \
   grep -Fq 'driver##*/' "$autonet_script" 2>/dev/null && grep -Fq "= 'mhi-pci-generic' ]" "$autonet_script" 2>/dev/null && \
   grep -Fq '[ "$count" -ge 2 ]' "$autonet_script" 2>/dev/null && \
   grep -Fq '[ $((now - last_restart)) -lt 180 ]' "$autonet_script" 2>/dev/null && \
   grep -Fq 'echo $((count + 1)) > "$STATE_DIR/mm-service-restart-count" || return 1' "$autonet_script" 2>/dev/null && \
   grep -Fq 'echo "$now" > "$STATE_DIR/mm-service-restart-last" || return 1' "$autonet_script" 2>/dev/null && \
   grep -Fq 'modemmanager-missing-grace' "$autonet_script" 2>/dev/null && \
   grep -Fq 'modemmanager-restart-cooldown' "$autonet_script" 2>/dev/null && \
   grep -Fq 'modemmanager-restart-exhausted' "$autonet_script" 2>/dev/null && \
   grep -Fq 'modemmanager-service-restart-requested' "$autonet_script" 2>/dev/null && \
   grep -Fq 'modemmanager-service-restart-completed' "$autonet_script" 2>/dev/null && \
   grep -Fq 'modemmanager-service-restart-failed' "$autonet_script" 2>/dev/null && \
   grep -Fq 'if ! pair="$(find_dw_modem "$bdf")"; then' "$autonet_script" 2>/dev/null && \
   grep -Fq 'modemmanager_service_recovery "$bdf" "$driver" || state_set' "$autonet_script" 2>/dev/null && \
   grep -Fq 'rm -f "$STATE_DIR/mm-missing-since"' "$autonet_script" 2>/dev/null && \
   [ "$(grep -Fc ' mmcli -m "$modem" --timeout=45 --reset ' "$autonet_script" 2>/dev/null)" -eq 1 ] && \
   [ "$(grep -Fc ' --enable ' "$autonet_script" 2>/dev/null)" -eq 1 ]; then
    echo 'ok: autonet r13 resets searching-without-radio in the shared budget and bounds native-only ModemManager service recovery'
else
    note_fail "autonet missing R86S r13 searching stall or bounded missing-enumeration recovery: $autonet_script"
fi

if grep -Fq 'mhi_initialization_recovery() {' "$autonet_script" 2>/dev/null && \
   grep -Fq 'valid_target_pci() {' "$autonet_script" 2>/dev/null && \
   grep -Fq 'mhi_ready_stall() {' "$autonet_script" 2>/dev/null && \
   grep -Fq 'local reset="$SYS_PCI/$bdf/reset"' "$autonet_script" 2>/dev/null && \
   grep -Fq 'valid_target_pci "$bdf" || { rm -f "$watch"; return 1; }' "$autonet_script" 2>/dev/null && \
   grep -Fq '[ -w "$reset" ] || { rm -f "$watch"; return 1; }' "$autonet_script" 2>/dev/null && \
   grep -Fq 'mhi_ready_stall "$bdf" || { rm -f "$watch"; return 1; }' "$autonet_script" 2>/dev/null && \
   grep -Fq "MHI state: READY" "$autonet_script" 2>/dev/null && \
   grep -Fq "EE: INVALID_EE" "$autonet_script" 2>/dev/null && \
   grep -Fq '[ "$age" -lt 180 ]' "$autonet_script" 2>/dev/null && \
   grep -Fq 'if [ "$count" -ge 1 ]; then' "$autonet_script" 2>/dev/null && \
   grep -Fq 'echo $((count + 1)) > "$STATE_DIR/mhi-init-reset-count" || { rm -f "$watch"; return 1; }' "$autonet_script" 2>/dev/null && \
   grep -Fq 'echo "$now" > "$STATE_DIR/mhi-init-reset-last" || { rm -f "$watch"; return 1; }' "$autonet_script" 2>/dev/null && \
   grep -Fq "state_set 'waiting-mhi-init' 'native-mhi-init-grace'" "$autonet_script" 2>/dev/null && \
   grep -Fq "state_set 'waiting-mhi-init' 'native-mhi-reset-exhausted'" "$autonet_script" 2>/dev/null && \
   grep -Fq "state_set 'recovering-mhi-init' 'native-pci-function-reset-requested'" "$autonet_script" 2>/dev/null && \
   grep -Fq "state_set 'recovering-mhi-init' 'native-pci-function-reset-completed'" "$autonet_script" 2>/dev/null && \
   grep -Fq "state_set 'recovering-mhi-init' 'native-pci-function-reset-failed'" "$autonet_script" 2>/dev/null && \
   grep -Fq 'if mhi_initialization_recovery "$bdf" "$driver"; then return 0; fi' "$autonet_script" 2>/dev/null && \
   grep -Fq 'rm -f "$STATE_DIR/mhi-init-stall-since"' "$autonet_script" 2>/dev/null && \
   grep -Fq "'waiting-mhi-init': '等待 MHI 初始化'" package/luci-app-dw5934e/htdocs/luci-static/resources/view/dw5934e.js 2>/dev/null && \
   grep -Fq "'recovering-mhi-init': '正在恢复 MHI 启动'" package/luci-app-dw5934e/htdocs/luci-static/resources/view/dw5934e.js 2>/dev/null && \
   [ "$(grep -Fc '> "$reset"' "$autonet_script" 2>/dev/null)" -eq 1 ] && \
   ! grep -Ev '^[[:space:]]*#' "$autonet_script" 2>/dev/null | grep -Eq 'driver_override|/drivers/[^ ]*/(un)?bind|firmware[[:space:]]+flash'; then
    echo 'ok: autonet r14 handles native MHI pre-mission READY/INVALID_EE once per boot only after exact endpoint, driver, debugfs and duration checks'
else
    note_fail "autonet missing R86S r14 bounded native MHI initialization recovery or exact endpoint guards: $autonet_script"
fi

if grep -Fq 'target_has_wwan_at() {' "$autonet_script" 2>/dev/null && \
   grep -Fq 'modem_has_at_port() {' "$autonet_script" 2>/dev/null && \
   grep -Fq 'modem_port_list_present() {' "$autonet_script" 2>/dev/null && \
   grep -Fq 'modemmanager_at_port_recovery() {' "$autonet_script" 2>/dev/null && \
   grep -Fq 'case "$path" in */sys/devices/*"$bdf"*) return 0;; esac' "$autonet_script" 2>/dev/null && \
   grep -Fq 'enabled|searching|registered|connected)' "$autonet_script" 2>/dev/null && \
   grep -Fq 'modem_port_list_present "$facts" || { rm -f "$watch"; return 1; }' "$autonet_script" 2>/dev/null && \
   grep -Fq 'if modemmanager_at_port_recovery "$iface" "$modem" "$bdf" "$driver"; then return 0; fi' "$autonet_script" 2>/dev/null && \
   grep -Fq 'watch="$STATE_DIR/mm-at-port-missing-since"' "$autonet_script" 2>/dev/null && \
   grep -Fq 'watch_since="$now"' "$autonet_script" 2>/dev/null && \
   grep -Fq '[ "$age" -lt 30 ]' "$autonet_script" 2>/dev/null && \
   grep -Fq '[ "$count" -ge 2 ]' "$autonet_script" 2>/dev/null && \
   grep -Fq '[ $((now - last_restart)) -lt 180 ]' "$autonet_script" 2>/dev/null && \
   grep -Fq 'echo $((count + 1)) > "$STATE_DIR/mm-service-restart-count" || return 1' "$autonet_script" 2>/dev/null && \
   grep -Fq 'echo "$now" > "$STATE_DIR/mm-service-restart-last" || return 1' "$autonet_script" 2>/dev/null && \
   grep -Fq "state_set 'waiting-modemmanager' 'modemmanager-at-port-grace'" "$autonet_script" 2>/dev/null && \
   grep -Fq "state_set 'waiting-modemmanager' 'modemmanager-at-port-restart-cooldown'" "$autonet_script" 2>/dev/null && \
   grep -Fq "state_set 'waiting-modemmanager' 'modemmanager-at-port-restart-exhausted'" "$autonet_script" 2>/dev/null && \
   grep -Fq "state_set 'recovering-modemmanager' 'modemmanager-at-port-restart-requested'" "$autonet_script" 2>/dev/null && \
   grep -Fq "state_set 'recovering-modemmanager' 'modemmanager-at-port-restart-completed'" "$autonet_script" 2>/dev/null && \
   grep -Fq "state_set 'recovering-modemmanager' 'modemmanager-at-port-restart-failed'" "$autonet_script" 2>/dev/null && \
   grep -Fq '$STATE_DIR/mm-at-port-missing-since' "$autonet_script" 2>/dev/null && \
   [ "$(grep -Fc ' --enable ' "$autonet_script" 2>/dev/null)" -eq 1 ] && \
   [ "$(grep -Fc ' mmcli -m "$modem" --timeout=45 --reset ' "$autonet_script" 2>/dev/null)" -eq 1 ]; then
    echo 'ok: autonet r15-r17 bounds native-only missing-AT service recovery with a 30s contiguous observation, shared two-per-boot / 180s budget and exact kernel-port guards'
else
    note_fail "autonet missing R86S r15-r17 bounded missing-AT service recovery, exact endpoint/port evidence or shared restart guards: $autonet_script"
fi

luci_pkg=package/luci-app-dw5934e
luci_ctl=$luci_pkg/root/usr/sbin/dw5934e-ctl
luci_rpcd=$luci_pkg/root/usr/libexec/rpcd/dw5934e
luci_view=$luci_pkg/htdocs/luci-static/resources/view/dw5934e.js
if [ -f "$luci_pkg/Makefile" ] && \
   grep -Fq "LUCI_DEPENDS:=+dw5934e-autonet +luci-base +rpcd +jshn" "$luci_pkg/Makefile" 2>/dev/null && \
   [ -f "$luci_pkg/root/usr/share/luci/menu.d/luci-app-dw5934e.json" ] && \
   [ -f "$luci_pkg/root/usr/share/rpcd/acl.d/luci-app-dw5934e.json" ]; then
    echo "ok: LuCI package is built on dw5934e-autonet and ships its menu, view and rpcd ACL"
else
    note_fail "missing LuCI package metadata or dependency on owned autonet package: $luci_pkg"
fi

if [ -f "$luci_ctl" ] && \
   grep -Fq -- '--command="AT+debug?"' "$luci_ctl" 2>/dev/null && \
   [ "$(grep -Ev '^[[:space:]]*#' "$luci_ctl" 2>/dev/null | grep -F -- '--command=' | wc -l)" -eq 1 ] && \
   ! grep -Ev '^[[:space:]]*#' "$luci_ctl" 2>/dev/null | grep -Eq 'fox_ap_qmi|libfxc|/data/|efs|modem->at|stty |raw[[:space:]]+/dev/wwan'; then
    echo "ok: LuCI backend issues only the single whitelisted read-only AT diagnostic through ModemManager"
else
    note_fail "LuCI backend AT query is missing or not a single whitelisted read-only query: $luci_ctl"
fi

if [ -f "$luci_rpcd" ] && [ -f "$luci_view" ] && \
   grep -Fq "method: 'status'" "$luci_view" && grep -Fq "method: 'start'" "$luci_view" && \
   grep -Fq "method: 'stop'" "$luci_view" && grep -Fq "method: 'apply'" "$luci_view" && \
   grep -Fq '"status":{},"start":{},"stop":{},"apply":{"apn":"str","iptype":"str"}' "$luci_rpcd"; then
    echo "ok: LuCI view and rpcd expose only the four owned status/start/stop/apply operations"
else
    note_fail "LuCI rpcd/view operation contract is incomplete: $luci_rpcd $luci_view"
fi

probe_rule_pkg=package/dw5934e-mm-probe-rule
probe_rule=$probe_rule_pkg/files/78-mm-dw5934e-port-types.rules
if [ -f "$probe_rule_pkg/Makefile" ] && [ -f "$probe_rule" ] && \
   grep -Fq 'DEPENDS:=+modemmanager' "$probe_rule_pkg/Makefile" && \
   grep -Fq '$(INSTALL_DATA) ./files/78-mm-dw5934e-port-types.rules $(1)/lib/udev/rules.d/78-mm-dw5934e-port-types.rules' "$probe_rule_pkg/Makefile" && \
   grep -Fqx 'ACTION=="add", SUBSYSTEM=="wwan", DRIVERS=="mhi-pci-generic", ATTR{type}=="AT", ATTRS{vendor}=="105b", ATTRS{device}=="e11d", ENV{ID_MM_TTY_AT_PROBE_TRIES}="20"' "$probe_rule" && \
   grep -Fqx 'ACTION=="add", SUBSYSTEM=="wwan", DRIVERS=="mhi-pci-generic", ATTR{type}=="AT", ATTRS{vendor}=="105b", ATTRS{device}=="e11e", ENV{ID_MM_TTY_AT_PROBE_TRIES}="20"' "$probe_rule" && \
   [ "$(grep -Ev '^[[:space:]]*(#|$)' "$probe_rule" | wc -l)" -eq 2 ] && \
   ! grep -Ev '^[[:space:]]*(#|$)' "$probe_rule" | grep -Eq 'RUN|IMPORT|PROGRAM|SYMLINK|WAIT_FOR|MODE=|OWNER='; then
    echo 'ok: bounded AT probe rule is scoped to native DW5934E wwan AT ports and only raises the existing 20-try maximum'
else
    note_fail "missing, overbroad or unsafe DW5934E AT probe rules overlay: $probe_rule"
fi

guard_script=package/dw5934e-autonet/files/usr/sbin/dw5934e-pm-guard
guard_init=package/dw5934e-autonet/files/etc/init.d/dw5934e-pm-guard
guard_conf=package/dw5934e-autonet/files/etc/config/dw5934e-pm-guard
if grep -Fq 'validate_target()' "$guard_script" 2>/dev/null && \
   grep -Fq "printf 'on\\n' > \"\$DEVICE_PATH/power/control\"" "$guard_script" 2>/dev/null && \
   grep -Fq "printf 'auto\\n' > \"\$DEVICE_PATH/power/control\"" "$guard_script" 2>/dev/null && \
   grep -Fq "trap 'stopping=1' TERM INT HUP" "$guard_script" 2>/dev/null && \
   grep -Fq "option device_path '/sys/bus/pci/devices/0000:04:00.0'" "$guard_conf" 2>/dev/null && \
   grep -Fq "option max_temp_mc '80000'" "$guard_conf" 2>/dev/null && \
   grep -Fq "option max_trips '3'" "$guard_conf" 2>/dev/null && \
   grep -Fq 'START=65' "$guard_init" 2>/dev/null; then
    echo 'ok: r8 guard pins one PCI function, reapplies on and restores auto on stop or bounded host thermal trips'
else
    note_fail "guard missing R86S r8 target validation, auto rollback, thermal limits or init ordering"
fi

for f in \
    package/dw5934e-mm-probe-rule/Makefile \
    package/dw5934e-mm-probe-rule/files/78-mm-dw5934e-port-types.rules \
    scripts/r86s-dw5934e/test-mm-probe-rule.py \
    package/dw5934e-autonet/Makefile \
    package/dw5934e-autonet/files/etc/config/dw5934e-autonet \
    package/dw5934e-autonet/files/etc/init.d/dw5934e-autonet \
    package/dw5934e-autonet/files/usr/sbin/dw5934e-autonet \
    package/dw5934e-autonet/files/usr/sbin/dw5934e-autonet-status \
    package/dw5934e-autonet/files/etc/config/dw5934e-pm-guard \
    package/dw5934e-autonet/files/etc/init.d/dw5934e-pm-guard \
    package/dw5934e-autonet/files/usr/sbin/dw5934e-pm-guard \
    package/luci-app-dw5934e/Makefile \
    package/luci-app-dw5934e/htdocs/luci-static/resources/view/dw5934e.js \
    package/luci-app-dw5934e/root/usr/sbin/dw5934e-ctl \
    package/luci-app-dw5934e/root/usr/libexec/rpcd/dw5934e \
    package/luci-app-dw5934e/root/usr/share/luci/menu.d/luci-app-dw5934e.json \
    package/luci-app-dw5934e/root/usr/share/rpcd/acl.d/luci-app-dw5934e.json \
    configs/r86s-dw5934e-imm.feeds.conf \
    configs/r86s-dw5934e-imm.config \
    scripts/r86s-dw5934e/build-image.sh \
    scripts/r86s-dw5934e/check-config.sh \
    scripts/r86s-dw5934e/check-source.sh \
    scripts/r86s-dw5934e/check-upstream-sync.sh \
    scripts/r86s-dw5934e/simulate-upstream-sync.sh \
    scripts/r86s-dw5934e/collect-diag.sh \
    scripts/r86s-dw5934e/r86s-flash.sh \
    scripts/r86s-dw5934e/test-autonet-hybrid.sh
do
    [ -f "$f" ] || note_fail "missing required file: $f"
done

for f in package/dw5934e-autonet/files/etc/init.d/dw5934e-autonet \
         package/dw5934e-autonet/files/usr/sbin/dw5934e-autonet \
         package/dw5934e-autonet/files/usr/sbin/dw5934e-autonet-status \
         package/dw5934e-autonet/files/etc/init.d/dw5934e-pm-guard \
         package/dw5934e-autonet/files/usr/sbin/dw5934e-pm-guard \
         package/luci-app-dw5934e/root/usr/sbin/dw5934e-ctl \
         package/luci-app-dw5934e/root/usr/libexec/rpcd/dw5934e \
         scripts/r86s-dw5934e/check-config.sh \
         scripts/r86s-dw5934e/check-source.sh \
         scripts/r86s-dw5934e/check-upstream-sync.sh \
         scripts/r86s-dw5934e/simulate-upstream-sync.sh \
         scripts/r86s-dw5934e/collect-diag.sh \
         scripts/r86s-dw5934e/r86s-flash.sh \
         scripts/r86s-dw5934e/test-autonet-hybrid.sh
do
    if [ -f "$f" ]; then
        sh -n "$f" || note_fail "POSIX shell syntax error: $f"
    fi
done

if [ -f scripts/r86s-dw5934e/build-image.sh ]; then
    if command -v bash >/dev/null 2>&1; then
        bash -n scripts/r86s-dw5934e/build-image.sh || note_fail "bash syntax error: scripts/r86s-dw5934e/build-image.sh"
    fi
fi

if [ -f configs/r86s-dw5934e-imm.config ]; then
    scripts/r86s-dw5934e/check-config.sh configs/r86s-dw5934e-imm.config || failed=1
fi

if [ "$failed" -ne 0 ]; then
    echo "RESULT: source check FAILED" >&2
    exit 1
fi
echo "RESULT: source check PASS"
