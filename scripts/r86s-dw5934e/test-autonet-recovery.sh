#!/bin/sh
# Isolated r10 reset-helper regression tests for dw5934e-autonet. Loads the real
# function definitions from AUTONET, but replaces ModemManager/ifup/UCI/logger/time
# and the state dir. The integrated r12 enabled/disabled ordering is covered by
# test-autonet-hybrid.sh; these direct helper assertions must remain unchanged.
# No modem command, network configuration or system file is touched.
# Usage: test-autonet-recovery.sh   (AUTONET=/path/to/script overrides target)
set -u

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
AUTONET=${AUTONET:-$ROOT/package/dw5934e-autonet/files/usr/sbin/dw5934e-autonet}
if [ ! -r "$AUTONET" ]; then echo "FAIL: cannot read $AUTONET" >&2; exit 2; fi
TMP=$(mktemp -d "${TMPDIR:-/tmp}/dw5934e-autonet-test.XXXXXX") || exit 2
trap 'rm -rf "$TMP"' EXIT HUP INT TERM

# The main command dispatcher is intentionally not sourced. Everything before
# the final case statement (including state_set/radio_recovery/maybe_ifup) is
# executed verbatim from the target script.
LIB="$TMP/functions.sh"
sed '/^case "\$1" in/,$d' "$AUTONET" > "$LIB"
if [ ! -s "$LIB" ] || grep -q '^case "\$1" in' "$LIB"; then
	echo 'FAIL: cannot isolate function definitions' >&2; exit 2
fi
. "$LIB"

STATE_DIR="$TMP/state"
STATE_FILE="$STATE_DIR/state" # it is expanded when sourced; redirect it before any write
mkdir -p "$STATE_DIR" || exit 2
MM_CALLS="$TMP/mmcli-calls"
IFUP_CALLS="$TMP/ifup-calls"
FAKE_NOW=10000
IFACE_UP=0
IFACE_PENDING=0
IFUP_COUNT=0
MMCLI_MODE=ok
RADIO_RECOVERY=1
MODEM_STATE=enabled
REG=idle
TECH=''

# Dependency boundaries. The functions under test below are the real ones.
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
	printf '%s %s\n' "$FAKE_NOW" "$MMCLI_MODE" >> "$MM_CALLS"
	case "$MMCLI_MODE" in
		fail-block) FAKE_NOW=$((FAKE_NOW + 45)); return 1 ;;
		recover) REG=home; TECH=lte ;;
	esac
	return 0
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
	MMCLI_MODE=ok; RADIO_RECOVERY=1; MODEM_STATE=enabled; REG=idle; TECH=''
	: > "$MM_CALLS"; : > "$IFUP_CALLS"
	rm -f "$STATE_DIR/radio-stall-since" "$STATE_DIR/last_ifup" \
		"$STATE_DIR/radio-reset-count" "$STATE_DIR/radio-reset-last" "$STATE_DIR/state"
}
mm_times() { awk '{print $1}' "$MM_CALLS"; }
count_lines() { wc -l < "$1" | tr -d ' '; }
tick() {
	# Direct reset-helper model, intentionally excluding the newer MM enable
	# pre-check. Inspect reset recovery first; only a non-action observation
	# reaches maybe_ifup.
	if radio_recovery cellular modem0; then :; else maybe_ifup cellular 60 || true; fi
}
run_until() {
	end="$1"; step="${2:-1}"
	while [ "$FAKE_NOW" -le "$end" ]; do tick; FAKE_NOW=$((FAKE_NOW + step)); done
}

# 1. Regression: a normal 60-second ifup retry must not hide a stall forever.
# r9 failed here with zero resets because each retry moved last_ifup.
reset_world 10000
run_until 10080
assert_eq '60s retry still reaches one bounded reset by 80s' '1' "$(count_lines "$MM_CALLS")"
assert_eq 'reset is requested at the 75s threshold' '10075' "$(mm_times | tr '\n' ' ' | sed 's/ $//')"
if [ "$IFUP_COUNT" -ge 2 ]; then pass "ifup actually retried before reset ($IFUP_COUNT calls)"; else fail "expected at least two ifup retries, got $IFUP_COUNT"; fi

# 2. A live interface clears the stall and starts a fresh timer when it drops.
reset_world 20000
echo 20000 > "$STATE_DIR/radio-stall-since"
FAKE_NOW=20100; IFACE_UP=1
if radio_recovery cellular modem0; then rc=0; else rc=$?; fi
assert_eq 'interface up: recovery declines' '1' "$rc"
if [ ! -e "$STATE_DIR/radio-stall-since" ]; then pass 'interface up clears stall marker'; else fail 'stall marker survived an up interface'; fi
assert_eq 'interface up: no reset' '0' "$(count_lines "$MM_CALLS")"
IFACE_UP=0; FAKE_NOW=20101; tick
FAKE_NOW=20175; tick
assert_eq 'new stall after up uses fresh anchor (not stale)' '0' "$(count_lines "$MM_CALLS")"
FAKE_NOW=20176; tick
assert_eq 'fresh stall resets after its own 75 seconds' '20176' "$(mm_times | tr '\n' ' ' | sed 's/ $//')"

# 3. Registration or any radio technology is a no-go signal; disabled too.
reset_world 30000; echo 30000 > "$STATE_DIR/radio-stall-since"
FAKE_NOW=30100; REG=home; TECH=''
if radio_recovery cellular modem0; then rc=0; else rc=$?; fi
assert_eq 'registered modem declines reset' '1' "$rc"
if [ ! -e "$STATE_DIR/radio-stall-since" ] && [ ! -s "$MM_CALLS" ]; then pass 'registration clears marker and sends no reset'; else fail 'registered protection violated'; fi
reset_world 40000; echo 40000 > "$STATE_DIR/radio-stall-since"
FAKE_NOW=40100; REG=idle; TECH=lte
if radio_recovery cellular modem0; then rc=0; else rc=$?; fi
assert_eq 'radio technology declines reset' '1' "$rc"
if [ ! -e "$STATE_DIR/radio-stall-since" ] && [ ! -s "$MM_CALLS" ]; then pass 'radio technology clears marker and sends no reset'; else fail 'radio-technology protection violated'; fi
reset_world 50000; echo 50000 > "$STATE_DIR/radio-stall-since"
FAKE_NOW=50100; RADIO_RECOVERY=0
if radio_recovery cellular modem0; then rc=0; else rc=$?; fi
assert_eq 'radio_recovery=0 declines reset' '1' "$rc"
if [ ! -e "$STATE_DIR/radio-stall-since" ] && [ ! -s "$MM_CALLS" ]; then pass 'disabled recovery clears marker and sends no reset'; else fail 'disabled recovery still acted'; fi

# 4. Continuous stall: exactly three attempts, spaced by at least 120s.
reset_world 60000
run_until 61000
assert_eq 'three-reset ceiling per boot' '3' "$(count_lines "$MM_CALLS")"
assert_eq 'attempt times follow age/cooldown' '60075 60195 60315' "$(mm_times | tr '\n' ' ' | sed 's/ $//')"
if [ "$(mm_times | awk 'NR==2{a=prev} NR>1{gap=$1-prev; if(gap<120) bad=1} {prev=$1} END{print bad+0}')" = 0 ] && [ "$(count_lines "$MM_CALLS")" -eq 3 ]; then pass 'every cooldown at least 120s'; else fail 'cooldown or cap violated'; fi
assert_eq 'count marker persisted' '3' "$(cat "$STATE_DIR/radio-reset-count" 2>/dev/null)"
assert_eq 'last attempt marker persisted' '60315' "$(cat "$STATE_DIR/radio-reset-last" 2>/dev/null)"

# 5. A blocking, failing official reset is counted before mmcli returns.
# Model a 45s timeout and daemon wakeups 10s after each return; >900s stall.
reset_world 70000; MMCLI_MODE=fail-block
while [ "$FAKE_NOW" -le 71000 ]; do tick; FAKE_NOW=$((FAKE_NOW + 10)); done
assert_eq 'failed blocking resets remain capped at three' '3' "$(count_lines "$MM_CALLS")"
assert_eq 'failure attempts are counted before returning' '70080 70215 70350' "$(mm_times | tr '\n' ' ' | sed 's/ $//')"
if [ "$(awk '$2 !~ /fail-block/{bad=1} END{print bad+0}' "$MM_CALLS")" = 0 ]; then pass 'all three recorded calls exercised the failing path'; else fail 'unexpected mmcli mode in failure test'; fi
assert_eq 'failed reset still leaves bounded persisted count' '3' "$(cat "$STATE_DIR/radio-reset-count" 2>/dev/null)"

# 6. If the official reset restores radio/registration, recovery stops.
reset_world 80000; MMCLI_MODE=recover
run_until 80900
assert_eq 'recovery stops once radio returns' '1' "$(count_lines "$MM_CALLS")"
if [ ! -e "$STATE_DIR/radio-stall-since" ]; then pass 'recovered radio clears stall marker'; else fail 'stall marker survived recovery'; fi

# 7. Preserve r5/r9 ifup policy while changing only the recovery anchor.
reset_world 90000; IFACE_PENDING=1
maybe_ifup cellular 60
assert_eq 'pending setup is not interrupted by ifup' '0' "$IFUP_COUNT"
assert_eq 'pending state/detail preserved' 'state=connecting detail=netifd-setup-in-progress' "$(tr '\n' ' ' < "$STATE_DIR/state" | sed 's/ updated=.*//')"
IFACE_PENDING=0; FAKE_NOW=90010; maybe_ifup cellular 60
assert_eq 'pending cleared: first retry allowed by interval' '1' "$IFUP_COUNT"
FAKE_NOW=90020; maybe_ifup cellular 60
assert_eq 'sub-interval retry remains throttled' '1' "$IFUP_COUNT"
FAKE_NOW=90071; maybe_ifup cellular 60
assert_eq 'retry resumes after 60s' '2' "$IFUP_COUNT"
IFACE_UP=1
assert_eq 'ifup helper reports connected' '0' "$(maybe_ifup cellular 60; echo $?)"
assert_eq 'connected state/detail preserved' 'state=connected detail=netifd-interface-up' "$(tr '\n' ' ' < "$STATE_DIR/state" | sed 's/ updated=.*//')"

echo "RESULT: $PASS_COUNT passed, $FAIL_COUNT failed"
[ "$FAIL_COUNT" -eq 0 ]
