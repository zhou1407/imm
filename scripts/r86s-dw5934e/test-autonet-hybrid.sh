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

echo "RESULT: $PASS_COUNT passed, $FAIL_COUNT failed"
[ "$FAIL_COUNT" -eq 0 ]
