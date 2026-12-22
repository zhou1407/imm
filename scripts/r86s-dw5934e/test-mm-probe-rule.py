#!/usr/bin/env python3
"""Offline checks for the DW5934E ModemManager AT probe rule overlay.

This validates the declarative rule (scope, bounded value and parsed conditions).
It is not a substitute for the real device check that ModemManager loaded the rule.
"""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[2]
PKG = ROOT / "package" / "dw5934e-mm-probe-rule"
RULE = PKG / "files" / "78-mm-dw5934e-port-types.rules"
MAKEFILE = PKG / "Makefile"
TOKEN = re.compile(r'^(ACTION|SUBSYSTEM|DRIVERS|ATTR\{type\}|ATTRS\{vendor\}|ATTRS\{device\}|ENV\{ID_MM_TTY_AT_PROBE_TRIES\})(==|!=)"([^"]*)"$')
VALUE = re.compile(r'^ENV\{([A-Z0-9_]+)\}="([^"]*)"$')
passed = 0
failed = 0


def check(name, condition):
    global passed, failed
    if condition:
        passed += 1
        print(f"ok: {name}")
    else:
        failed += 1
        print(f"FAIL: {name}")


raw = RULE.read_bytes()
check("rule file is LF UTF-8 text", b"\r" not in raw and raw.endswith(b"\n"))
rule_lines = [line.strip() for line in raw.decode("utf-8").splitlines() if line.strip() and not line.lstrip().startswith("#")]
check("exactly two active rules, one per PCI endpoint", len(rule_lines) == 2)
parsed = []
shape_ok = True
for line in rule_lines:
    conds = []
    result = None
    for token in line.split(", "):
        vm = VALUE.fullmatch(token)
        if vm:
            if result is not None:
                shape_ok = False
            result = vm.groups()
            continue
        # Non-ENV tokens are solely matching conditions.
        tm = TOKEN.fullmatch(token)
        if not tm:
            shape_ok = False
            continue
        conds.append(tm.groups())
    if result is None:
        shape_ok = False
    parsed.append((conds, result))
check("only allowlisted conditions and one ENV assignment per rule", shape_ok)
expected_conditions = {
    ("ACTION", "==", "add"), ("SUBSYSTEM", "==", "wwan"),
    ("DRIVERS", "==", "mhi-pci-generic"), ("ATTR{type}", "==", "AT"),
    ("ATTRS{vendor}", "==", "105b"),
}
pids = []
for conds, result in parsed:
    pids += [value for key, op, value in conds if key == "ATTRS{device}" and op == "=="]
    check("conditions limit the rule to an add event on a native kernel wwan AT port",
          set(c for c in conds if c[0] != "ATTRS{device}") == expected_conditions)
    check("only the documented bounded retry knob is assigned", result == ("ID_MM_TTY_AT_PROBE_TRIES", "20"))
check("PCI endpoints are exactly DW5934E 105b:e11d and 105b:e11e", sorted(pids) == ["e11d", "e11e"])


def matches(event):
    for conds, result in parsed:
        good = True
        for key, op, value in conds:
            equal = (value in event.get("DRIVERS", [])) if key == "DRIVERS" else (event.get(key) == value)
            if key == "ACTION":
                equal = value in event.get("ACTION", "")
            if (equal if op == "==" else not equal) is False:
                good = False
                break
        if good:
            return result
    return None


def event(pid="e11d", **overrides):
    item = {"ACTION": "add", "SUBSYSTEM": "wwan", "DRIVERS": ["mhi-pci-generic"],
            "ATTR{type}": "AT", "ATTRS{vendor}": "105b", "ATTRS{device}": pid}
    item.update(overrides)
    return item


for pid in ("e11d", "e11e"):
    check(f"native DW5934E {pid} AT port receives exactly the bounded 20-try setting",
          matches(event(pid)) == ("ID_MM_TTY_AT_PROBE_TRIES", "20"))
for name, modified in [("remove event", {"ACTION": "remove"}), ("non-wwan subsystem", {"SUBSYSTEM": "usb"}),
                       ("non-native driver", {"DRIVERS": ["mhi_q"]}), ("missing driver", {"DRIVERS": []}),
                       ("MBIM port", {"ATTR{type}": "MBIM"}), ("QCDM port", {"ATTR{type}": "QCDM"}),
                       ("missing type", {"ATTR{type}": None}), ("wrong vendor", {"ATTRS{vendor}": "0489"}),
                       ("other Foxconn endpoint", {"ATTRS{device}": "e0d9"}), ("missing PCI id", {"ATTRS{device}": None}),
                       ("uppercase PCI id is not a wildcard", {"ATTRS{device}": "E11D"})]:
    check(f"rule does not match {name}", matches(event(**modified)) is None)

mktext = MAKEFILE.read_text(encoding="utf-8")
check("package is arch-independent and depends on ModemManager", "PKGARCH:=all" in mktext and "DEPENDS:=+modemmanager" in mktext)
check("only declarative rules are installed at the accepted prefix",
      mktext.count("$(INSTALL_DATA)") == 1 and
      "$(INSTALL_DATA) ./files/78-mm-dw5934e-port-types.rules $(1)/lib/udev/rules.d/78-mm-dw5934e-port-types.rules" in mktext)
check("package has no executable hook, script or firmware action",
      not any((PKG / name).exists() for name in ("files/usr", "files/etc", "postinst", "prerm")))
print(f"RESULT: {passed} passed, {failed} failed")
sys.exit(1 if failed else 0)
