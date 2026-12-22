#!/bin/sh
# Deterministic clock/budget tests for the r13 ModemManager recovery state machine.
# Sources the real functions from AUTONET and replaces only clocks, MM, netifd, UCI and logging.
# No modem command, device node, network configuration or real state directory is touched.
# Usage: test-autonet-recovery.sh   (AUTONET=/path/to/script overrides target)
set -u

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
AUTONET=${AUTONET:-$ROOT/package/dw5934e-autonet/files/usr/sbin/dw5934e-autonet}
if [ ! -r "$AUTONET" ]; then echo "FAIL: cannot read $AUTONET" >&2; exit 2; fi
TMP=$(mktemp -d "${TMPDIR:-/tmp}/dw5934e-autonet-test.XXXXXX") || exit 2
trap 'rm -rf "$TMP"' EXIT HUP INT TERM

LIB="$TMP/functions.sh"
sed '/^case "\$1" in/,$d' "$AUTONET" > "$LIB"
if [ ! -s "$LIB" ] || grep -q '^case "\$1" in' "$LIB"; then
	echo 'FAIL: cannot isolate function definitions' >&2; exit 2
fi
. "$LIB"

# r15 uses a fixed sysfs location in production; point only its reads at a fixture.
SYS_WWAN="$TMP/wwan"

STATE_DIR="$TMP/state"
STATE_FILE="$STATE_DIR/state"
mkdir -p "$STATE_DIR" || exit 2
MM_CALLS="$TMP/mmcli-calls"
IFUP_CALLS="$TMP/ifup-calls"
FAKE_NOW=10000
IFACE_UP=0
IFACE_PENDING=0
IFUP_COUNT=0
MM_ENABLE_MODE=ok
MM_RESET_MODE=ok
RESTART_CALLS="$TMP/mm-restart-calls"
MM_RESTART_MODE=ok
MM_PORTS_MODE=healthy
RADIO_RECOVERY=1
MODEM_STATE=disabled
REG=unknown
TECH=''

logger() { :; }
date() { printf '%s\n' "$FAKE_NOW"; }
cfg_get() { [ "$1" = radio_recovery ] && printf '%s\n' "$RADIO_RECOVERY"; }
interface_up() { [ "$IFACE_UP" = 1 ]; }
interface_pending() { [ "$IFACE_PENDING" = 1 ]; }
modem_facts() {
	printf 'modem.generic.state                          : %s\n' "$MODEM_STATE"
	printf 'modem.3gpp.registration-state                : %s\n' "$REG"
	printf 'modem.generic.access-technologies.value[1]  : %s\n' "$TECH"
	case "$MM_PORTS_MODE" in
		healthy)
			printf 'modem.generic.ports.value[1]                     : wwan0 (net)\n'
			printf 'modem.generic.ports.value[2]                     : wwan0mbim0 (mbim)\n'
			printf 'modem.generic.ports.value[3]                     : wwan0at0 (at)\n'
			;;
		missing-at)
			printf 'modem.generic.ports.value[1]                     : wwan0 (net)\n'
			printf 'modem.generic.ports.value[2]                     : wwan0mbim0 (mbim)\n'
			printf 'modem.generic.ports.value[3]                     : wwan0qcdm0 (ignored)\n'
			;;
		no-list) : ;;
	esac
}
mmcli() {
	printf '%s %s\n' "$FAKE_NOW" "$*" >> "$MM_CALLS"
	case "$*" in
		*--enable*)
			case "$MM_ENABLE_MODE" in
				fail-block) FAKE_NOW=$((FAKE_NOW + 45)); return 1 ;;
				fail) return 1 ;;
			esac
			return 0
			;;
		*--reset*) [ "$MM_RESET_MODE" = fail ] && return 1; return 0 ;;
	esac
	return 1
}
mm_service_restart() {
	printf '%s\n' "$FAKE_NOW" >> "$RESTART_CALLS"
	[ "$MM_RESTART_MODE" = ok ]
}
ifup() {
	IFUP_COUNT=$((IFUP_COUNT + 1))
	printf '%s\n' "$FAKE_NOW" >> "$IFUP_CALLS"
	IFACE_PENDING=${AFTER_IFUP_PENDING:-0}
}

PASS_COUNT=0
FAIL_COUNT=0
pass() { PASS_COUNT=$((PASS_COUNT + 1)); echo "ok: $*"; }
fail() { FAIL_COUNT=$((FAIL_COUNT + 1)); echo "FAIL: $*"; }
assert_eq() {
	if [ "$2" = "$3" ]; then pass "$1 ($2)"; else fail "$1: expected [$2], got [$3]"; fi
}
reset_world() {
	FAKE_NOW="$1"
	IFACE_UP=0; IFACE_PENDING=0; IFUP_COUNT=0
	MM_ENABLE_MODE=ok; MM_RESET_MODE=ok; MM_RESTART_MODE=ok; RADIO_RECOVERY=1
	MM_PORTS_MODE=healthy
	MODEM_STATE=disabled; REG=unknown; TECH=''
	: > "$MM_CALLS"; : > "$IFUP_CALLS"; : > "$RESTART_CALLS"
	rm -f "$STATE_DIR"/*
}
mm_count() { wc -l < "$MM_CALLS" | tr -d ' '; }
restart_count() { wc -l < "$RESTART_CALLS" | tr -d ' '; }
mm_times() { awk '{print $1}' "$MM_CALLS"; }
mm_actions() { awk '{$1=""; sub(/^ /, ""); print}' "$MM_CALLS"; }
state_summary() { tr '\n' ' ' < "$STATE_FILE" | sed 's/ updated=.*//'; }
tick() {
	# Same order and fallback as the real run_once tail after configure_interface.
	if modemmanager_recovery cellular modem0; then :; elif radio_recovery cellular modem0; then :; else maybe_ifup cellular 60 || true; fi
}

# 1. Each MM transitional state is observed, never interrupted, and clears stale anchors.
reset_world 1000
echo 900 > "$STATE_DIR/radio-stall-since"
echo 950 > "$STATE_DIR/mm-enable-stall-since"
for st in initializing enabling disabling disconnecting connecting; do
	MODEM_STATE="$st"
	tick
	assert_eq "transition $st is non-disruptive" "state=connecting detail=modemmanager-$st" "$(state_summary)"
done
assert_eq 'transition states issue no mmcli action' '0' "$(mm_count)"
assert_eq 'transition states issue no ifup' '0' "$IFUP_COUNT"
if [ ! -e "$STATE_DIR/radio-stall-since" ] && [ ! -e "$STATE_DIR/mm-enable-stall-since" ]; then pass 'transition clears both stale recovery anchors'; else fail 'transition retained a stale anchor'; fi

# 2. An old stall does not leak across a transition into the r10 reset layer.
reset_world 3000
echo 3000 > "$STATE_DIR/radio-stall-since"
echo 3000 > "$STATE_DIR/mm-enable-stall-since"
FAKE_NOW=3100; MODEM_STATE=enabling; tick
MODEM_STATE=enabled; REG=idle; TECH=''
FAKE_NOW=3101; tick
assert_eq 'post-transition r10 anchor starts on first enabled idle observation' '3101' "$(cat "$STATE_DIR/radio-stall-since" 2>/dev/null)"
assert_eq 'post-transition no reset at start' '0' "$(mm_count)"
FAKE_NOW=3175; tick
assert_eq 'post-transition no reset at 74s' '0' "$(mm_count)"
FAKE_NOW=3176; tick
assert_eq 'post-transition reset at fresh 75s threshold' '3176 -m modem0 --timeout=45 --reset' "$(cat "$MM_CALLS")"

# 3. A settled disabled modem gets a 30s grace, then exactly one official enable.
reset_world 10000
tick
assert_eq 'disabled first observation reports grace' 'state=waiting-reconnect detail=modemmanager-disabled-grace' "$(state_summary)"
assert_eq 'disabled grace stores first observation' '10000' "$(cat "$STATE_DIR/mm-enable-stall-since" 2>/dev/null)"
assert_eq 'disabled first observation issues no action' '0' "$(mm_count)"
FAKE_NOW=10029; tick
assert_eq 'disabled grace still quiet at 29s' '0' "$(mm_count)"
FAKE_NOW=10030; tick
assert_eq 'disabled enable requested at 30s' '10030 -m modem0 --timeout=45 --enable' "$(cat "$MM_CALLS")"
assert_eq 'successful enable completion is explicit' 'state=recovering-radio detail=modemmanager-enable-completed' "$(state_summary)"
assert_eq 'enable attempt counted before return' '1' "$(cat "$STATE_DIR/mm-enable-count" 2>/dev/null)"
assert_eq 'enable attempt timestamp persisted' '10030' "$(cat "$STATE_DIR/mm-enable-last" 2>/dev/null)"
assert_eq 'handled disabled state never issues ifup' '0' "$IFUP_COUNT"
if [ ! -e "$STATE_DIR/mm-enable-stall-since" ]; then pass 'attempt consumption clears grace anchor'; else fail 'grace anchor survived an attempted enable'; fi

# 4. After the request, MM's enabling/connecting phase is respected without double-driving.
MODEM_STATE=enabling; FAKE_NOW=10031; tick
assert_eq 'enabling after requested enable is not double-driven' 'state=connecting detail=modemmanager-enabling' "$(state_summary)"
MODEM_STATE=connecting; FAKE_NOW=10032; tick
assert_eq 'connecting after requested enable is not double-driven' 'state=connecting detail=modemmanager-connecting' "$(state_summary)"
assert_eq 'transition after enable adds no command' '1' "$(mm_count)"
assert_eq 'transition after enable adds no ifup' '0' "$IFUP_COUNT"
if [ ! -e "$STATE_DIR/mm-enable-stall-since" ]; then pass 'transition after enable clears grace anchor'; else fail 'grace anchor survived post-enable transition'; fi

# 5. Fast-failing enable: three attempts per boot, exactly 120s apart, then quiet.
reset_world 200000
MM_ENABLE_MODE=fail
while [ "$FAKE_NOW" -le 201000 ]; do tick; FAKE_NOW=$((FAKE_NOW + 1)); done
assert_eq 'failing enables capped at three per boot' '3' "$(mm_count)"
assert_eq 'failing enable attempts respect 30s grace and 120s cooldown' '200030 200150 200270' "$(mm_times | tr '\n' ' ' | sed 's/ $//')"
if [ "$(awk '$0 !~ /--enable/ || $0 !~ /--timeout=45/{bad=1} END{print bad+0}' "$MM_CALLS")" = 0 ]; then pass 'every attempt used the official bounded enable form'; else fail 'unexpected command in enable failure test'; fi
assert_eq 'failing enable attempts are persisted' '3' "$(cat "$STATE_DIR/mm-enable-count" 2>/dev/null)"
assert_eq 'last failed enable timestamp persisted' '200270' "$(cat "$STATE_DIR/mm-enable-last" 2>/dev/null)"
assert_eq 'spent enable budget ends in quiet terminal state' 'state=waiting-modemmanager detail=enable-recovery-exhausted' "$(state_summary)"
assert_eq 'exhausted enable budget does not reach ifup storm' '0' "$IFUP_COUNT"

# 6. Interface recovery and later drops do not silently refill the per-boot budget.
IFACE_UP=1; FAKE_NOW=202000; tick
assert_eq 'interface up reports connected after enable budget exhaustion' 'state=connected detail=netifd-interface-up' "$(state_summary)"
IFACE_UP=0; FAKE_NOW=202001; tick
assert_eq 'new disabled episode after exhaustion starts grace quietly' 'state=waiting-reconnect detail=modemmanager-disabled-grace' "$(state_summary)"
FAKE_NOW=202031; tick
assert_eq 'new disabled episode still exhausted in same boot' 'state=waiting-modemmanager detail=enable-recovery-exhausted' "$(state_summary)"
MODEM_STATE=enabling; FAKE_NOW=202032; tick
assert_eq 'new transition still makes no enable call after exhaustion' '3' "$(mm_count)"
MODEM_STATE=disabled; FAKE_NOW=202033; tick
FAKE_NOW=202063; tick
assert_eq 'budget remains three after another disabled episode' '3' "$(mm_count)"
assert_eq 'enable budget remains persisted three' '3' "$(cat "$STATE_DIR/mm-enable-count" 2>/dev/null)"

# 7. A blocking failed D-Bus call is counted before return; wall-clock progress cannot exceed cap.
reset_world 300000
MM_ENABLE_MODE=fail-block
while [ "$FAKE_NOW" -le 310000 ]; do tick; FAKE_NOW=$((FAKE_NOW + 10)); done
assert_eq 'blocking failed enables remain capped at three' '3' "$(mm_count)"
assert_eq 'blocking failed attempts include return delay and 120s spacing' '300030 300155 300280' "$(mm_times | tr '\n' ' ' | sed 's/ $//')"
assert_eq 'blocking failures counted before returning' '3' "$(cat "$STATE_DIR/mm-enable-count" 2>/dev/null)"
assert_eq 'blocking failures end exhausted' 'state=waiting-modemmanager detail=enable-recovery-exhausted' "$(state_summary)"
assert_eq 'blocking failures cause no ifup storm' '0' "$IFUP_COUNT"

# 8. A later separate disabled episode reuses remaining budget only after cooldown.
reset_world 400000
tick
FAKE_NOW=400030; tick
assert_eq 'separate episode first enable succeeds' '1' "$(mm_count)"
MODEM_STATE=enabling; FAKE_NOW=400031; tick
IFACE_UP=1; MODEM_STATE=connected; FAKE_NOW=400032; tick
IFACE_UP=0; MODEM_STATE=disabled; FAKE_NOW=400040; tick
assert_eq 'successful link clears enable observation anchor' '400040' "$(cat "$STATE_DIR/mm-enable-stall-since" 2>/dev/null)"
FAKE_NOW=400070; tick
assert_eq 'grace elapsed but cooldown blocks second enable' 'state=waiting-reconnect detail=enable-recovery-cooldown' "$(state_summary)"
assert_eq 'cooldown blocking keeps one attempt so far' '1' "$(mm_count)"
FAKE_NOW=400150; tick
assert_eq 'second enable allowed at 120s from first' '2' "$(mm_count)"
assert_eq 'second attempt timestamp is exact' '400150' "$(mm_times | tail -n 1)"
assert_eq 'remaining budget consumed only on actual second attempt' '2' "$(cat "$STATE_DIR/mm-enable-count" 2>/dev/null)"

# 9. The existing radio_recovery=0 master switch disables both recovery actions.
reset_world 500000
echo 500000 > "$STATE_DIR/mm-enable-stall-since"
echo 500000 > "$STATE_DIR/radio-stall-since"
RADIO_RECOVERY=0
tick
assert_eq 'radio_recovery=0 issues no enable or reset' '0' "$(mm_count)"
if [ ! -e "$STATE_DIR/mm-enable-stall-since" ]; then pass 'radio_recovery=0 clears disabled observation anchor'; else fail 'disabled switch retained enable observation anchor'; fi
if [ ! -e "$STATE_DIR/radio-stall-since" ]; then pass 'radio_recovery=0 preserves r10 clearing reset anchor'; else fail 'disabled switch retained reset anchor'; fi
assert_eq 'disabled recovery switch does not block legacy ifup path' '1' "$IFUP_COUNT"

# 10. The enable path never fires for a registered modem; no healthy or failed-state guessing.
reset_world 510000
MODEM_STATE=registered; REG=home; TECH=lte
tick
assert_eq 'registered modem gets no enable/reset request' '0' "$(mm_count)"
assert_eq 'registered modem still reaches ordinary ifup policy' '1' "$IFUP_COUNT"
reset_world 511000
MODEM_STATE=failed; REG=unknown; TECH=''
tick
assert_eq 'failed state is not reclassified as disabled' '0' "$(mm_count)"
assert_eq 'failed state has no enable request and falls back to legacy ifup' '1' "$IFUP_COUNT"

# 11. The two independent budgets can each act once in sequence without sharing timers or counters.
reset_world 600000
MODEM_STATE=enabled; REG=idle; TECH=''
tick
FAKE_NOW=600074; tick
assert_eq 'integrated enabled idle no reset at 74s' '0' "$(mm_count)"
MODEM_STATE=disabled; FAKE_NOW=600075; tick
if [ ! -e "$STATE_DIR/radio-stall-since" ]; then pass 'disabled observation cancels stale enabled-idle reset anchor'; else fail 'disabled observation left reset anchor'; fi
assert_eq 'disabled observation stores separate enable grace' '600075' "$(cat "$STATE_DIR/mm-enable-stall-since" 2>/dev/null)"
FAKE_NOW=600105; tick
assert_eq 'disabled grace invokes enable only' '600105 -m modem0 --timeout=45 --enable' "$(cat "$MM_CALLS")"
MODEM_STATE=enabled; REG=idle; TECH=''; FAKE_NOW=600106; tick
assert_eq 'after enable, r10 reset timer starts fresh at enabled idle observation' '600106' "$(cat "$STATE_DIR/radio-stall-since" 2>/dev/null)"
FAKE_NOW=600180; tick
assert_eq 'after enable, reset wait is 74s not inherited' '1' "$(mm_count)"
FAKE_NOW=600181; tick
assert_eq 'after enable, r10 reset fires at its own 75s threshold' '600181 -m modem0 --timeout=45 --reset' "$(mm_times | tail -n 1) -m modem0 --timeout=45 --reset"
assert_eq 'enable and reset counters are independent' '1 1' "$(cat "$STATE_DIR/mm-enable-count") $(cat "$STATE_DIR/radio-reset-count")"
assert_eq 'reset budget never enabled the modem' '1' "$(awk '/--enable/{n++} END{print n+0}' "$MM_CALLS")"
assert_eq 'enable budget never reset the modem' '1' "$(awk '/--reset/{n++} END{print n+0}' "$MM_CALLS")"
assert_eq 'successful enable does not silently clear reset timestamp policy' '600181' "$(cat "$STATE_DIR/radio-reset-last" 2>/dev/null)"

# 12. Corrupt grace marker is not trusted as an old timestamp.
reset_world 700000
MM_ENABLE_MODE=fail
printf 'not-a-time\n' > "$STATE_DIR/mm-enable-stall-since"
tick
assert_eq 'corrupt grace marker is replaced by first numeric observation' '700000' "$(cat "$STATE_DIR/mm-enable-stall-since" 2>/dev/null)"
assert_eq 'corrupt grace marker causes no immediate enable' '0' "$(mm_count)"
FAKE_NOW=700030; tick
assert_eq 'numeric observation still reaches enable after real grace' '1' "$(mm_count)"

# ---- r13: the searching-without-radio gap observed after a successful enable. ----
# 13. A searching modem with no registration/radio reuses the existing bounded
# reset budget; the timer is fresh and never inferred from last_ifup or enable.
reset_world 800000
MODEM_STATE=searching; REG=searching; TECH=''; IFACE_PENDING=1
tick
assert_eq 'searching without registration starts a fresh r13 reset timer' '800000' "$(cat "$STATE_DIR/radio-stall-since" 2>/dev/null)"
assert_eq 'first searching observation issues no reset' '0' "$(mm_count)"
FAKE_NOW=800074; tick
assert_eq 'searching still quiet before 75s' '0' "$(mm_count)"
FAKE_NOW=800075; tick
assert_eq 'searching without radio resets at 75s using existing reset command' '800075 -m modem0 --timeout=45 --reset' "$(cat "$MM_CALLS")"
assert_eq 'r13 searching reset uses the shared reset budget' '1' "$(cat "$STATE_DIR/radio-reset-count" 2>/dev/null)"
assert_eq 'r13 searching reset does not consume independent enable budget' '0' "$(cat "$STATE_DIR/mm-enable-count" 2>/dev/null || echo 0)"
assert_eq 'r13 searching reset does not request an enable' '0' "$(awk '/--enable/{n++} END{print n+0}' "$MM_CALLS")"

# 14. Registration or a reported radio technology is still a veto in searching.
reset_world 810000
MODEM_STATE=searching; REG=home; TECH=''; IFACE_PENDING=1
echo 800000 > "$STATE_DIR/radio-stall-since"
tick
assert_eq 'searching but registered is not reset' '0' "$(mm_count)"
if [ ! -e "$STATE_DIR/radio-stall-since" ]; then pass 'registered searching state clears reset stall anchor'; else fail 'registered searching state retained reset stall anchor'; fi
reset_world 811000
MODEM_STATE=searching; REG=searching; TECH='nr5g'; IFACE_PENDING=1
echo 800000 > "$STATE_DIR/radio-stall-since"
tick
assert_eq 'searching with a reported radio technology is not reset' '0' "$(mm_count)"
if [ ! -e "$STATE_DIR/radio-stall-since" ]; then pass 'radio-present searching state clears reset stall anchor'; else fail 'radio-present searching state retained reset stall anchor'; fi
reset_world 812000
MODEM_STATE=registered; REG=home; TECH=''; IFACE_PENDING=1
echo 800000 > "$STATE_DIR/radio-stall-since"
tick
assert_eq 'registered modem state remains excluded from reset' '0' "$(mm_count)"

# 15. Native MHI present but MM misses it: fresh 90s grace then one service-only
# restart. Models are injected, so these tests never call the host init script.
reset_world 900000
modemmanager_service_recovery pci0 /sys/bus/pci/drivers/mhi-pci-generic
assert_eq 'missing MM first observation is explicit grace' 'state=waiting-modemmanager detail=modemmanager-missing-grace' "$(state_summary)"
assert_eq 'missing MM first observation stores its own anchor' '900000' "$(cat "$STATE_DIR/mm-missing-since" 2>/dev/null)"
assert_eq 'missing MM first observation makes no restart' '0' "$(restart_count)"
FAKE_NOW=900089; modemmanager_service_recovery pci0 /sys/bus/pci/drivers/mhi-pci-generic
assert_eq 'missing MM still quiet at 89s' '0' "$(restart_count)"
FAKE_NOW=900090; modemmanager_service_recovery pci0 /sys/bus/pci/drivers/mhi-pci-generic
assert_eq 'missing MM restarts service exactly at 90s' '900090' "$(cat "$RESTART_CALLS")"
assert_eq 'successful MM service restart is explicit' 'state=recovering-modemmanager detail=modemmanager-service-restart-completed' "$(state_summary)"
assert_eq 'MM service restart counted before return' '1' "$(cat "$STATE_DIR/mm-service-restart-count" 2>/dev/null)"
assert_eq 'MM service restart timestamp persisted' '900090' "$(cat "$STATE_DIR/mm-service-restart-last" 2>/dev/null)"
assert_eq 'MM service restart never issues mmcli enable or reset' '0' "$(mm_count)"
if [ ! -e "$STATE_DIR/mm-missing-since" ]; then pass 'service restart clears its consumed grace anchor'; else fail 'service restart retained consumed grace anchor'; fi

# 16. Still-missing episodes: 180s restart cooldown, per-boot cap two, then quiet.
FAKE_NOW=900091; modemmanager_service_recovery pci0 /sys/bus/pci/drivers/mhi-pci-generic
assert_eq 'still-missing episode starts new grace anchor' '900091' "$(cat "$STATE_DIR/mm-missing-since" 2>/dev/null)"
FAKE_NOW=900180; modemmanager_service_recovery pci0 /sys/bus/pci/drivers/mhi-pci-generic
assert_eq 'second missing episode still in its own 90s grace at 89s' 'state=waiting-modemmanager detail=modemmanager-missing-grace' "$(state_summary)"
FAKE_NOW=900181; modemmanager_service_recovery pci0 /sys/bus/pci/drivers/mhi-pci-generic
assert_eq 'restart cooldown reports explicit waiting state' 'state=waiting-modemmanager detail=modemmanager-restart-cooldown' "$(state_summary)"
assert_eq 'restart cooldown keeps only the first restart so far' '1' "$(restart_count)"
FAKE_NOW=900270; modemmanager_service_recovery pci0 /sys/bus/pci/drivers/mhi-pci-generic
assert_eq 'second restart allowed exactly 180s after first' '900090 900270' "$(tr '\n' ' ' < "$RESTART_CALLS" | sed 's/ $//')"
assert_eq 'second restart count persisted' '2' "$(cat "$STATE_DIR/mm-service-restart-count" 2>/dev/null)"
FAKE_NOW=900271; modemmanager_service_recovery pci0 /sys/bus/pci/drivers/mhi-pci-generic
FAKE_NOW=901000; modemmanager_service_recovery pci0 /sys/bus/pci/drivers/mhi-pci-generic
assert_eq 'missing enumeration eventually becomes quiet exhausted terminal state' 'state=waiting-modemmanager detail=modemmanager-restart-exhausted' "$(state_summary)"
assert_eq 'MM service restart cap stays at two per boot' '2' "$(restart_count)"
assert_eq 'service restart budget is independent from reset and enable counters' '0 0' "$(cat "$STATE_DIR/radio-reset-count" 2>/dev/null || echo 0) $(cat "$STATE_DIR/mm-enable-count" 2>/dev/null || echo 0)"

# 17. Immediately failing restarts are still attempted only twice and counted first.
reset_world 910000
MM_RESTART_MODE=fail
modemmanager_service_recovery pci0 /sys/bus/pci/drivers/mhi-pci-generic
FAKE_NOW=910090; modemmanager_service_recovery pci0 /sys/bus/pci/drivers/mhi-pci-generic
assert_eq 'failed MM restart reports explicit failure' 'state=recovering-modemmanager detail=modemmanager-service-restart-failed' "$(state_summary)"
assert_eq 'failed MM restart counted' '1' "$(cat "$STATE_DIR/mm-service-restart-count" 2>/dev/null)"
FAKE_NOW=910091; modemmanager_service_recovery pci0 /sys/bus/pci/drivers/mhi-pci-generic
FAKE_NOW=910270; modemmanager_service_recovery pci0 /sys/bus/pci/drivers/mhi-pci-generic
FAKE_NOW=910271; modemmanager_service_recovery pci0 /sys/bus/pci/drivers/mhi-pci-generic
FAKE_NOW=911000; modemmanager_service_recovery pci0 /sys/bus/pci/drivers/mhi-pci-generic
assert_eq 'failed restarts never exceed per-boot cap' '2' "$(restart_count)"
assert_eq 'failed restart cap ends exhausted' 'state=waiting-modemmanager detail=modemmanager-restart-exhausted' "$(state_summary)"

# 18. Corrupt grace marker is replaced; master switch, driver scope and reset veto hold.
reset_world 920000
printf 'not-a-time\n' > "$STATE_DIR/mm-missing-since"
modemmanager_service_recovery pci0 /sys/bus/pci/drivers/mhi-pci-generic
assert_eq 'corrupt missing anchor is replaced with numeric first observation' '920000' "$(cat "$STATE_DIR/mm-missing-since" 2>/dev/null)"
assert_eq 'corrupt missing anchor causes no immediate restart' '0' "$(restart_count)"
FAKE_NOW=920090; modemmanager_service_recovery pci0 /sys/bus/pci/drivers/mhi-pci-generic
assert_eq 'numeric missing anchor reaches its own 90s grace' '1' "$(restart_count)"
reset_world 921000
echo 920000 > "$STATE_DIR/mm-missing-since"
RADIO_RECOVERY=0
if modemmanager_service_recovery pci0 /sys/bus/pci/drivers/mhi-pci-generic; then rc=0; else rc=$?; fi
assert_eq 'radio_recovery=0 declines missing-MM recovery' '1' "$rc"
assert_eq 'radio_recovery=0 never restarts MM service' '0' "$(restart_count)"
if [ ! -e "$STATE_DIR/mm-missing-since" ]; then pass 'disabled master switch clears missing-MM anchor'; else fail 'disabled master switch retained missing-MM anchor'; fi
reset_world 922000
echo 920000 > "$STATE_DIR/mm-missing-since"
if modemmanager_service_recovery pci0 /sys/bus/pci/drivers/mhi_q; then rc=0; else rc=$?; fi
assert_eq 'out-of-tree mhi_q is outside service recovery scope' '1' "$rc"
assert_eq 'out-of-tree mhi_q never restarts MM service' '0' "$(restart_count)"
if [ ! -e "$STATE_DIR/mm-missing-since" ]; then pass 'out-of-tree driver clears stale missing-MM anchor'; else fail 'out-of-tree driver retained missing-MM anchor'; fi

# ---- r14: native MHI pre-mission initialization stall recovery. ----
# All PCI/MHI files below are synthetic regular files below TMP.  No real
# sysfs path, reset attribute, device node or driver binding is used.
SYS_PCI="$TMP/sys-pci"
MHI_DEBUGFS="$TMP/mhi-debug"
FAKE_BDF='0000:04:00.0'
NATIVE_DRIVER='/sys/bus/pci/drivers/mhi-pci-generic'
RESET_FILE="$SYS_PCI/$FAKE_BDF/reset"
fake_native_stall() {
	rm -rf "$SYS_PCI" "$MHI_DEBUGFS" "$TMP/fake-drivers"
	mkdir -p "$SYS_PCI/$FAKE_BDF/mhi0" "$MHI_DEBUGFS/mhi0" "$TMP/fake-drivers/mhi-pci-generic" "$TMP/fake-drivers/mhi_q"
	printf '0x105b\n' > "$SYS_PCI/$FAKE_BDF/vendor"
	printf '0xe11d\n' > "$SYS_PCI/$FAKE_BDF/device"
	ln -s "$TMP/fake-drivers/mhi-pci-generic" "$SYS_PCI/$FAKE_BDF/driver"
	printf 'PM state: POWER ON RESET Device: Inactive MHI state: READY EE: INVALID_EE wake: false\n' > "$MHI_DEBUGFS/mhi0/state"
	: > "$RESET_FILE"
}
assert_no_reset_action() {
	[ ! -s "$RESET_FILE" ] && pass "$1 reset attribute untouched" || fail "$1 wrote reset attribute"
	[ ! -e "$STATE_DIR/mhi-init-reset-count" ] && pass "$1 did not spend reset budget" || fail "$1 counted a reset attempt"
}

# 19. Exact stall is observed, then one standard reset after a fresh 180s grace.
reset_world 1000000
fake_native_stall
mhi_initialization_recovery "$FAKE_BDF" "$NATIVE_DRIVER"
assert_eq 'MHI ready/invalid first observation is visible grace' 'state=waiting-mhi-init detail=native-mhi-init-grace' "$(state_summary)"
assert_eq 'MHI initialization grace starts at first observation' '1000000' "$(cat "$STATE_DIR/mhi-init-stall-since" 2>/dev/null)"
assert_no_reset_action 'first stall observation'
FAKE_NOW=1000179; mhi_initialization_recovery "$FAKE_BDF" "$NATIVE_DRIVER"
assert_eq 'MHI reset still quiet at 179s' 'state=waiting-mhi-init detail=native-mhi-init-grace' "$(state_summary)"
assert_no_reset_action '179s observation'
FAKE_NOW=1000180; mhi_initialization_recovery "$FAKE_BDF" "$NATIVE_DRIVER"
assert_eq 'standard PCI function reset completes at 180s' 'state=recovering-mhi-init detail=native-pci-function-reset-completed' "$(state_summary)"
assert_eq 'only value 1 is written to PCI reset attribute' '1' "$(cat "$RESET_FILE")"
assert_eq 'MHI reset attempt counted before return' '1' "$(cat "$STATE_DIR/mhi-init-reset-count" 2>/dev/null)"
assert_eq 'MHI reset timestamp persisted' '1000180' "$(cat "$STATE_DIR/mhi-init-reset-last" 2>/dev/null)"
assert_eq 'MHI recovery issues no MM enable/reset command' '0' "$(mm_count)"
assert_eq 'MHI recovery issues no ifup or MM service restart' '0 0' "$(restart_count) $IFUP_COUNT"
[ ! -e "$STATE_DIR/mhi-init-stall-since" ] && pass 'attempt consumption clears MHI initialization anchor' || fail 'consumed MHI anchor survived'
[ ! -e "$STATE_DIR/radio-reset-count" ] && [ ! -e "$STATE_DIR/mm-enable-count" ] && [ ! -e "$STATE_DIR/mm-service-restart-count" ] && pass 'MHI initialization budget is separate from all MM budgets' || fail 'MHI initialization reset charged another budget'

# 20. Once spent in this boot, it stays quiet even on the same stalled input.
printf 'UNTOUCHED\n' > "$RESET_FILE"
FAKE_NOW=1000200; mhi_initialization_recovery "$FAKE_BDF" "$NATIVE_DRIVER"
assert_eq 'spent MHI initialization budget is explicit and quiet' 'state=waiting-mhi-init detail=native-mhi-reset-exhausted' "$(state_summary)"
assert_eq 'spent budget writes nothing to reset attribute' 'UNTOUCHED' "$(cat "$RESET_FILE")"
assert_eq 'budget stays one after another stalled observation' '1' "$(cat "$STATE_DIR/mhi-init-reset-count" 2>/dev/null)"

# 21. Both exact supported DW5934E IDs qualify, but only when MHI is truly ready/invalid.
reset_world 1010000
fake_native_stall
printf '0xe11e\n' > "$SYS_PCI/$FAKE_BDF/device"
mhi_initialization_recovery "$FAKE_BDF" "$NATIVE_DRIVER"
FAKE_NOW=1010180; mhi_initialization_recovery "$FAKE_BDF" "$NATIVE_DRIVER"
assert_eq 'e11e variant accepts the same exact stalled endpoint' '1' "$(cat "$STATE_DIR/mhi-init-reset-count" 2>/dev/null)"
assert_eq 'e11e variant writes only bounded reset value' '1' "$(cat "$RESET_FILE")"
reset_world 1020000
fake_native_stall
printf '0x9999\n' > "$SYS_PCI/$FAKE_BDF/device"
printf '1090000\n' > "$STATE_DIR/mhi-init-stall-since"
FAKE_NOW=1020000
if mhi_initialization_recovery "$FAKE_BDF" "$NATIVE_DRIVER"; then rc=0; else rc=$?; fi
assert_eq 'unknown device ID declines MHI reset' '1' "$rc"
assert_no_reset_action 'unknown device ID'
[ ! -e "$STATE_DIR/mhi-init-stall-since" ] && pass 'unknown device ID clears stale MHI anchor' || fail 'unknown device ID kept anchor'
reset_world 1030000
fake_native_stall
printf 'PM state: M0 Device: Active MHI state: M0 EE: MISSION MODE wake: false\n' > "$MHI_DEBUGFS/mhi0/state"
printf '1020000\n' > "$STATE_DIR/mhi-init-stall-since"
FAKE_NOW=1030000
if mhi_initialization_recovery "$FAKE_BDF" "$NATIVE_DRIVER"; then rc=0; else rc=$?; fi
assert_eq 'active mission-mode MHI is outside initialization recovery scope' '1' "$rc"
assert_no_reset_action 'active mission-mode MHI'
[ ! -e "$STATE_DIR/mhi-init-stall-since" ] && pass 'healthy mission-mode observation clears stale MHI anchor' || fail 'healthy MHI observation kept anchor'
reset_world 1040000
fake_native_stall
printf 'PM state: READY Device: Inactive MHI state: READY EE: SBL MODE wake: false\n' > "$MHI_DEBUGFS/mhi0/state"
printf '1030000\n' > "$STATE_DIR/mhi-init-stall-since"
FAKE_NOW=1040000
if mhi_initialization_recovery "$FAKE_BDF" "$NATIVE_DRIVER"; then rc=0; else rc=$?; fi
assert_eq 'READY with another execution environment is never reset' '1' "$rc"
assert_no_reset_action 'READY/SBL MHI'

# 22. Driver, switch, debugfs availability and malformed BDF are strict vetoes.
reset_world 1050000
fake_native_stall
printf '1040000\n' > "$STATE_DIR/mhi-init-stall-since"
FAKE_NOW=1050000
if mhi_initialization_recovery "$FAKE_BDF" /sys/bus/pci/drivers/mhi_q; then rc=0; else rc=$?; fi
assert_eq 'out-of-tree driver argument is outside MHI initialization recovery' '1' "$rc"
assert_no_reset_action 'mhi_q driver argument'
reset_world 1051000
fake_native_stall
printf '1040000\n' > "$STATE_DIR/mhi-init-stall-since"
rm -f "$SYS_PCI/$FAKE_BDF/driver"
ln -s "$TMP/fake-drivers/mhi_q" "$SYS_PCI/$FAKE_BDF/driver"
FAKE_NOW=1051000
if mhi_initialization_recovery "$FAKE_BDF" "$NATIVE_DRIVER"; then rc=0; else rc=$?; fi
assert_eq 'changed driver is rechecked before reset and vetoed' '1' "$rc"
assert_no_reset_action 'driver changed during grace'
reset_world 1060000
fake_native_stall
printf '1050000\n' > "$STATE_DIR/mhi-init-stall-since"
FAKE_NOW=1060000; RADIO_RECOVERY=0
if mhi_initialization_recovery "$FAKE_BDF" "$NATIVE_DRIVER"; then rc=0; else rc=$?; fi
assert_eq 'radio_recovery=0 disables native MHI initialization reset' '1' "$rc"
assert_no_reset_action 'disabled recovery master switch'
[ ! -e "$STATE_DIR/mhi-init-stall-since" ] && pass 'disabled master switch clears MHI anchor' || fail 'disabled master switch kept MHI anchor'
reset_world 1070000
fake_native_stall
rm -rf "$MHI_DEBUGFS/mhi0"
printf '1060000\n' > "$STATE_DIR/mhi-init-stall-since"
FAKE_NOW=1070000
if mhi_initialization_recovery "$FAKE_BDF" "$NATIVE_DRIVER"; then rc=0; else rc=$?; fi
assert_eq 'missing MHI debugfs evidence is not a reset reason' '1' "$rc"
assert_no_reset_action 'missing debugfs evidence'
reset_world 1080000
fake_native_stall
printf '1070000\n' > "$STATE_DIR/mhi-init-stall-since"
FAKE_NOW=1080000
if mhi_initialization_recovery '../../etc' "$NATIVE_DRIVER"; then rc=0; else rc=$?; fi
assert_eq 'malformed BDF path is rejected' '1' "$rc"
assert_no_reset_action 'malformed BDF'

# 23. A stale anchor is discarded when the condition breaks; later recovery restarts grace.
reset_world 1090000
fake_native_stall
mhi_initialization_recovery "$FAKE_BDF" "$NATIVE_DRIVER"
FAKE_NOW=1090179
printf 'PM state: M0 Device: Active MHI state: M0 EE: MISSION MODE wake: false\n' > "$MHI_DEBUGFS/mhi0/state"
mhi_initialization_recovery "$FAKE_BDF" "$NATIVE_DRIVER" || true
assert_no_reset_action 'transient recovery before threshold'
printf 'PM state: POWER ON RESET Device: Inactive MHI state: READY EE: INVALID_EE wake: false\n' > "$MHI_DEBUGFS/mhi0/state"
FAKE_NOW=1090180; mhi_initialization_recovery "$FAKE_BDF" "$NATIVE_DRIVER"
assert_eq 'stall returning after healthy observation needs fresh 180s grace' 'state=waiting-mhi-init detail=native-mhi-init-grace' "$(state_summary)"
assert_eq 'fresh MHI grace anchor is the later observation' '1090180' "$(cat "$STATE_DIR/mhi-init-stall-since" 2>/dev/null)"
assert_no_reset_action 'interrupted grace total age'
FAKE_NOW=1090359; mhi_initialization_recovery "$FAKE_BDF" "$NATIVE_DRIVER"
assert_no_reset_action 'fresh grace at 179s'
FAKE_NOW=1090360; mhi_initialization_recovery "$FAKE_BDF" "$NATIVE_DRIVER"
assert_eq 'contiguous fresh grace performs one reset at its own threshold' '1' "$(cat "$STATE_DIR/mhi-init-reset-count" 2>/dev/null)"

# 24. Corrupt markers fail closed or restart a safe numeric grace; failed reset still spends the budget.
reset_world 1100000
fake_native_stall
printf 'bad-time\n' > "$STATE_DIR/mhi-init-stall-since"
mhi_initialization_recovery "$FAKE_BDF" "$NATIVE_DRIVER"
assert_eq 'corrupt MHI grace is replaced by first numeric observation' '1100000' "$(cat "$STATE_DIR/mhi-init-stall-since" 2>/dev/null)"
assert_no_reset_action 'corrupt grace marker'
reset_world 1101000
fake_native_stall
printf 'not-a-count\n' > "$STATE_DIR/mhi-init-reset-count"
printf '1100000\n' > "$STATE_DIR/mhi-init-stall-since"
FAKE_NOW=1101000; mhi_initialization_recovery "$FAKE_BDF" "$NATIVE_DRIVER"
assert_eq 'corrupt MHI reset counter fails closed as exhausted' 'state=waiting-mhi-init detail=native-mhi-reset-exhausted' "$(state_summary)"
[ ! -s "$RESET_FILE" ] && pass 'corrupt MHI counter never permits reset' || fail 'corrupt MHI counter reset device'
reset_world 1102000
fake_native_stall
rm -f "$RESET_FILE"; mkdir "$RESET_FILE"
printf '1100000\n' > "$STATE_DIR/mhi-init-stall-since"
FAKE_NOW=1102000; mhi_initialization_recovery "$FAKE_BDF" "$NATIVE_DRIVER"
assert_eq 'failed sysfs reset is reported explicitly' 'state=recovering-mhi-init detail=native-pci-function-reset-failed' "$(state_summary)"
assert_eq 'failed reset is still charged before returning' '1' "$(cat "$STATE_DIR/mhi-init-reset-count" 2>/dev/null)"
assert_eq 'failed reset timestamp persisted' '1102000' "$(cat "$STATE_DIR/mhi-init-reset-last" 2>/dev/null)"
FAKE_NOW=1102300; mhi_initialization_recovery "$FAKE_BDF" "$NATIVE_DRIVER"
assert_eq 'failed MHI reset is never retried in the same boot' 'state=waiting-mhi-init detail=native-mhi-reset-exhausted' "$(state_summary)"

# 25. r15-r17: paired modem lacking its kernel-present AT port is re-enumerated
# without radio reset/enable calls, with a fresh 30s grace and a shared,
# two-per-boot service-restart budget. All clocks, MM and port lists are fake.
AT_BDF='0000:04:00.0'
AT_DRIVER='/sys/bus/pci/drivers/mhi-pci-generic'
AT_TARGET="$TMP/sys/devices/pci/$AT_BDF/mhi0/wwan/wwan0at0"
mkdir -p "$AT_TARGET" "$SYS_WWAN"
printf 'AT\n' > "$AT_TARGET/type"
ln -s "$AT_TARGET" "$SYS_WWAN/wwan0at0"
truth() { if "$@"; then echo yes; else echo no; fi; }
assert_eq 'healthy MM port list is recognized as containing AT' 'yes' "$(truth modem_has_at_port "$(MM_PORTS_MODE=healthy modem_facts modem0)")"
assert_eq 'paired modem missing AT is recognized from a complete port list' 'no' "$(truth modem_has_at_port "$(MM_PORTS_MODE=missing-at modem_facts modem0)")"
assert_eq 'missing AT with a complete port list still counts as a port-list observation' 'yes' "$(truth modem_port_list_present "$(MM_PORTS_MODE=missing-at modem_facts modem0)")"
assert_eq 'empty port-list observation is not treated as a missing AT socket' 'no' "$(truth modem_port_list_present "$(MM_PORTS_MODE=no-list modem_facts modem0)")"

reset_world 1200000
MM_PORTS_MODE=missing-at
MODEM_STATE=enabled; REG=idle; TECH=''
if modemmanager_at_port_recovery cellular modem0 "$AT_BDF" "$AT_DRIVER"; then rc=0; else rc=$?; fi
assert_eq 'paired modem without MM AT port is a handled waiting observation' '0' "$rc"
assert_eq 'missing AT first observation reports a dedicated grace' 'state=waiting-modemmanager detail=modemmanager-at-port-grace' "$(state_summary)"
assert_eq 'missing AT grace starts its own anchor' '1200000' "$(cat "$STATE_DIR/mm-at-port-missing-since" 2>/dev/null)"
assert_eq 'missing AT at first observation does not restart MM' '0' "$(restart_count)"
FAKE_NOW=1200029; modemmanager_at_port_recovery cellular modem0 "$AT_BDF" "$AT_DRIVER"
assert_eq 'missing AT still quiet at 29s' '0' "$(restart_count)"
FAKE_NOW=1200030; modemmanager_at_port_recovery cellular modem0 "$AT_BDF" "$AT_DRIVER"
assert_eq 'missing AT restarts ModemManager only at a fresh 30s' '1200030' "$(cat "$RESTART_CALLS")"
assert_eq 'missing AT successful service recovery is explicitly reported' 'state=recovering-modemmanager detail=modemmanager-at-port-restart-completed' "$(state_summary)"
assert_eq 'missing AT restart shares the persisted service counter' '1' "$(cat "$STATE_DIR/mm-service-restart-count" 2>/dev/null)"
assert_eq 'missing AT restart persists its cooldown timestamp' '1200030' "$(cat "$STATE_DIR/mm-service-restart-last" 2>/dev/null)"
assert_eq 'missing AT recovery never issues enable/reset mmcli calls' '0' "$(mm_count)"
assert_eq 'missing AT recovery never issues ifup' '0' "$IFUP_COUNT"
[ ! -e "$STATE_DIR/mm-at-port-missing-since" ] && pass 'missing AT restart clears its consumed grace anchor' || fail 'missing AT recovery retained consumed grace anchor'

FAKE_NOW=1200031; modemmanager_at_port_recovery cellular modem0 "$AT_BDF" "$AT_DRIVER"
assert_eq 'persistent missing AT after restart requires a new grace' '1200031' "$(cat "$STATE_DIR/mm-at-port-missing-since" 2>/dev/null)"
FAKE_NOW=1200060; modemmanager_at_port_recovery cellular modem0 "$AT_BDF" "$AT_DRIVER"
assert_eq 'persistent missing AT still quiet during grace at 29s' 'state=waiting-modemmanager detail=modemmanager-at-port-grace' "$(state_summary)"
FAKE_NOW=1200061; modemmanager_at_port_recovery cellular modem0 "$AT_BDF" "$AT_DRIVER"
assert_eq 'shared restart cooldown prevents a second service restart early' 'state=waiting-modemmanager detail=modemmanager-at-port-restart-cooldown' "$(state_summary)"
assert_eq 'missing AT cooldown keeps only the first restart so far' '1' "$(restart_count)"
FAKE_NOW=1200209; modemmanager_at_port_recovery cellular modem0 "$AT_BDF" "$AT_DRIVER"
assert_eq 'missing AT remains in cooldown one second before shared cooldown expires' 'state=waiting-modemmanager detail=modemmanager-at-port-restart-cooldown' "$(state_summary)"
FAKE_NOW=1200210; modemmanager_at_port_recovery cellular modem0 "$AT_BDF" "$AT_DRIVER"
assert_eq 'missing AT permits second restart after 180s shared cooldown' '1200030 1200210' "$(tr '\n' ' ' < "$RESTART_CALLS" | sed 's/ $//')"
assert_eq 'missing AT second restart count is persisted' '2' "$(cat "$STATE_DIR/mm-service-restart-count" 2>/dev/null)"
FAKE_NOW=1200212; modemmanager_at_port_recovery cellular modem0 "$AT_BDF" "$AT_DRIVER"
FAKE_NOW=1200242; modemmanager_at_port_recovery cellular modem0 "$AT_BDF" "$AT_DRIVER"
assert_eq 'exhausted missing-AT service budget is reported after grace' 'state=waiting-modemmanager detail=modemmanager-at-port-restart-exhausted' "$(state_summary)"
assert_eq 'missing AT restart cap stays at two per boot' '2' "$(restart_count)"
FAKE_NOW=1299999; modemmanager_at_port_recovery cellular modem0 "$AT_BDF" "$AT_DRIVER"
assert_eq 'missing AT remains bounded after a long quiet period' '2' "$(restart_count)"
echo 1299000 > "$STATE_DIR/mm-missing-since"
FAKE_NOW=1300000; modemmanager_service_recovery "$AT_BDF" "$AT_DRIVER"
assert_eq 'missing modem and missing AT branches share the same exhausted service budget' 'state=waiting-modemmanager detail=modemmanager-restart-exhausted' "$(state_summary)"
assert_eq 'shared exhausted budget never permits a third service restart' '2' "$(restart_count)"
assert_eq 'service recoveries never touch radio/enable budgets' '0 0' "$(cat "$STATE_DIR/radio-reset-count" 2>/dev/null || echo 0) $(cat "$STATE_DIR/mm-enable-count" 2>/dev/null || echo 0)"

# 26. Only the exact recoverable presentation is acted on; healthy/ambiguous
# observations and unsafe contexts clear the contiguous observation.
reset_world 1400000
MM_PORTS_MODE=missing-at; MODEM_STATE=enabled
FAKE_NOW=1400000; modemmanager_at_port_recovery cellular modem0 "$AT_BDF" "$AT_DRIVER"
FAKE_NOW=1400050; MM_PORTS_MODE=healthy
if modemmanager_at_port_recovery cellular modem0 "$AT_BDF" "$AT_DRIVER"; then rc=0; else rc=$?; fi
assert_eq 'AT port becoming visible returns to the normal recovery layers' '1' "$rc"
[ ! -e "$STATE_DIR/mm-at-port-missing-since" ] && pass 'healthy AT observation clears stale missing-AT anchor' || fail 'healthy AT retained missing-AT anchor'
assert_eq 'healthy AT observation issues no restart' '0' "$(restart_count)"
MM_PORTS_MODE=missing-at; FAKE_NOW=1400051; modemmanager_at_port_recovery cellular modem0 "$AT_BDF" "$AT_DRIVER"
assert_eq 'missing AT returning after healthy observation starts fresh grace' '1400051' "$(cat "$STATE_DIR/mm-at-port-missing-since" 2>/dev/null)"

reset_world 1410000
MODEM_STATE=enabled
MM_PORTS_MODE=no-list
echo 1409999 > "$STATE_DIR/mm-at-port-missing-since"
if modemmanager_at_port_recovery cellular modem0 "$AT_BDF" "$AT_DRIVER"; then rc=0; else rc=$?; fi
assert_eq 'partial or empty mmcli port facts are not evidence for a restart' '1' "$rc"
assert_eq 'partial facts cause no service restart' '0' "$(restart_count)"
[ ! -e "$STATE_DIR/mm-at-port-missing-since" ] && pass 'partial facts clear missing-AT anchor' || fail 'partial facts retained missing-AT anchor'

reset_world 1420000
MM_PORTS_MODE=missing-at; MODEM_STATE=connected; IFACE_UP=1
if modemmanager_at_port_recovery cellular modem0 "$AT_BDF" "$AT_DRIVER"; then rc=0; else rc=$?; fi
assert_eq 'connected data with missing AT is still a recoverable telemetry fault' '0' "$rc"
assert_eq 'connected-without-AT starts a fresh service-reenumeration grace' '1420000' "$(cat "$STATE_DIR/mm-at-port-missing-since" 2>/dev/null)"
assert_eq 'connected-without-AT first observation does not immediately restart MM' '0' "$(restart_count)"
FAKE_NOW=1420029; modemmanager_at_port_recovery cellular modem0 "$AT_BDF" "$AT_DRIVER"
assert_eq 'connected-without-AT still quiet at 29s' '0' "$(restart_count)"
FAKE_NOW=1420030; modemmanager_at_port_recovery cellular modem0 "$AT_BDF" "$AT_DRIVER"
assert_eq 'connected-without-AT restarts only ModemManager after a contiguous 30s' '1420030' "$(cat "$RESTART_CALLS")"
assert_eq 'connected-without-AT service recovery is explicitly reported' 'state=recovering-modemmanager detail=modemmanager-at-port-restart-completed' "$(state_summary)"
assert_eq 'connected-without-AT recovery consumes the shared service budget once' '1' "$(cat "$STATE_DIR/mm-service-restart-count" 2>/dev/null)"
assert_eq 'connected-without-AT recovery never calls radio enable or reset' '0' "$(mm_count)"

reset_world 1430000
MM_PORTS_MODE=missing-at; MODEM_STATE=enabled; RADIO_RECOVERY=0; echo 1429999 > "$STATE_DIR/mm-at-port-missing-since"
if modemmanager_at_port_recovery cellular modem0 "$AT_BDF" "$AT_DRIVER"; then rc=0; else rc=$?; fi
assert_eq 'master radio_recovery=0 disables missing-AT service recovery' '1' "$rc"
assert_eq 'disabled master switch issues no restart' '0' "$(restart_count)"
[ ! -e "$STATE_DIR/mm-at-port-missing-since" ] && pass 'disabled master switch clears missing-AT anchor' || fail 'disabled master switch retained missing-AT anchor'

reset_world 1440000
MM_PORTS_MODE=missing-at; MODEM_STATE=enabled; echo 1439999 > "$STATE_DIR/mm-at-port-missing-since"
if modemmanager_at_port_recovery cellular modem0 "$AT_BDF" '/sys/bus/pci/drivers/mhi_q'; then rc=0; else rc=$?; fi
assert_eq 'out-of-tree mhi_q is outside missing-AT restart scope' '1' "$rc"
assert_eq 'out-of-tree driver never triggers missing-AT service restart' '0' "$(restart_count)"
[ ! -e "$STATE_DIR/mm-at-port-missing-since" ] && pass 'out-of-tree driver clears missing-AT anchor' || fail 'out-of-tree driver retained missing-AT anchor'

reset_world 1450000
MM_PORTS_MODE=missing-at; MODEM_STATE=enabled; echo 1449999 > "$STATE_DIR/mm-at-port-missing-since"
if modemmanager_at_port_recovery cellular modem0 '0000:05:00.0' "$AT_DRIVER"; then rc=0; else rc=$?; fi
assert_eq 'AT port under a different PCI endpoint is not evidence for target restart' '1' "$rc"
assert_eq 'wrong endpoint issues no restart' '0' "$(restart_count)"
[ ! -e "$STATE_DIR/mm-at-port-missing-since" ] && pass 'wrong endpoint clears target missing-AT anchor' || fail 'wrong endpoint retained missing-AT anchor'

reset_world 1460000
MM_PORTS_MODE=missing-at; MODEM_STATE=enabled; echo 1459999 > "$STATE_DIR/mm-at-port-missing-since"; printf 'MBIM\n' > "$AT_TARGET/type"
if modemmanager_at_port_recovery cellular modem0 "$AT_BDF" "$AT_DRIVER"; then rc=0; else rc=$?; fi
assert_eq 'MBIM-class WWAN port is not mistaken for an AT port' '1' "$rc"
assert_eq 'non-AT WWAN type issues no restart' '0' "$(restart_count)"
[ ! -e "$STATE_DIR/mm-at-port-missing-since" ] && pass 'non-AT port type clears missing-AT anchor' || fail 'non-AT port type retained missing-AT anchor'
printf 'AT\n' > "$AT_TARGET/type"; rm -f "$SYS_WWAN/wwan0at0"
reset_world 1470000
MM_PORTS_MODE=missing-at; MODEM_STATE=enabled; echo 1469999 > "$STATE_DIR/mm-at-port-missing-since"
if modemmanager_at_port_recovery cellular modem0 "$AT_BDF" "$AT_DRIVER"; then rc=0; else rc=$?; fi
assert_eq 'absent kernel AT node means missing-AT restart is not applicable' '1' "$rc"
assert_eq 'absent kernel AT node issues no restart' '0' "$(restart_count)"
[ ! -e "$STATE_DIR/mm-at-port-missing-since" ] && pass 'absent kernel AT node clears missing-AT anchor' || fail 'absent kernel AT node retained missing-AT anchor'
ln -s "$AT_TARGET" "$SYS_WWAN/wwan0at0"

reset_world 1480000
MM_PORTS_MODE=missing-at
for st in initializing enabling disabling disconnecting connecting disabled; do
	MODEM_STATE="$st"; echo 1479999 > "$STATE_DIR/mm-at-port-missing-since"
	if modemmanager_at_port_recovery cellular modem0 "$AT_BDF" "$AT_DRIVER"; then rc=0; else rc=$?; fi
	assert_eq "state $st is left to the existing non-disruptive recovery layers" '1' "$rc"
	if [ ! -e "$STATE_DIR/mm-at-port-missing-since" ]; then pass "state $st clears missing-AT grace"; else fail "state $st retained missing-AT grace"; fi
done
assert_eq 'transition/disabled observations never restart MM for missing AT' '0' "$(restart_count)"
MODEM_STATE=enabled; FAKE_NOW=1480001; modemmanager_at_port_recovery cellular modem0 "$AT_BDF" "$AT_DRIVER"
assert_eq 'settled enabled state after transition starts fresh missing-AT grace' '1480001' "$(cat "$STATE_DIR/mm-at-port-missing-since" 2>/dev/null)"
REG=registered; FAKE_NOW=1480010; modemmanager_at_port_recovery cellular modem0 "$AT_BDF" "$AT_DRIVER"
assert_eq 'registered-without-AT remains eligible for contiguous grace' 'state=waiting-modemmanager detail=modemmanager-at-port-grace' "$(state_summary)"

reset_world 1490000
MM_PORTS_MODE=missing-at; MODEM_STATE=searching; MM_RESTART_MODE=fail
modemmanager_at_port_recovery cellular modem0 "$AT_BDF" "$AT_DRIVER"
FAKE_NOW=1490030; modemmanager_at_port_recovery cellular modem0 "$AT_BDF" "$AT_DRIVER"
assert_eq 'failed missing-AT service restart is reported explicitly' 'state=recovering-modemmanager detail=modemmanager-at-port-restart-failed' "$(state_summary)"
assert_eq 'failed missing-AT restart still consumes shared budget' '1' "$(cat "$STATE_DIR/mm-service-restart-count" 2>/dev/null)"
assert_eq 'failed missing-AT recovery used exactly one service attempt' '1490030' "$(cat "$RESTART_CALLS")"
assert_eq 'failed missing-AT recovery issues no enable/reset or ifup' '0 0' "$(mm_count) $IFUP_COUNT"

reset_world 1500000
MM_PORTS_MODE=missing-at; MODEM_STATE=enabled; printf 'bad-time\n' > "$STATE_DIR/mm-at-port-missing-since"
modemmanager_at_port_recovery cellular modem0 "$AT_BDF" "$AT_DRIVER"
assert_eq 'corrupt missing-AT anchor restarts a safe numeric grace' '1500000' "$(cat "$STATE_DIR/mm-at-port-missing-since" 2>/dev/null)"
assert_eq 'corrupt missing-AT anchor causes no immediate restart' '0' "$(restart_count)"
FAKE_NOW=1500030; modemmanager_at_port_recovery cellular modem0 "$AT_BDF" "$AT_DRIVER"
assert_eq 'numeric missing-AT anchor still reaches one bounded restart' '1' "$(restart_count)"

echo "RESULT: $PASS_COUNT passed, $FAIL_COUNT failed"
[ "$FAIL_COUNT" -eq 0 ]
