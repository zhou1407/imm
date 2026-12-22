# DW5934E bounded AT probing rule

This OpenWrt overlay installs `/lib/udev/rules.d/78-mm-dw5934e-port-types.rules`.
It changes only how long ModemManager 1.24 may try to identify an existing kernel AT port:
the stock `ID_MM_TTY_AT_PROBE_TRIES` property is raised from its default 6 to 20, for at most 20 × 3 s.
The rule matches only `wwan`, `mhi-pci-generic`, `AT`, and PCI 105b:e11d/e11e on action `add`.
Other ports and other hardware are unchanged. There is no direct AT open, radio command, driver change or firmware write.

This is a rules overlay package, not a rebuilt ModemManager binary.
If the target port still does not answer within the bounded window, the kernel port stays present but MM can still omit it; recover from that state through the existing, separately bounded autonet path.

## Bounds and verification

The upstream cap is 20 attempts. Each AT probe command has a 3-second timeout; 20 is therefore a ceiling, not a promise that every probe waits that long. A successful probe ends early and a nontransient error ends the probe immediately.

`scripts/r86s-dw5934e/test-mm-probe-rule.py` checks the declarative rule offline: exact endpoints/driver/port type, bounded value, rejected nonmatching cases, and that only the declarative rules file is installed. Passing that test proves the rule semantics, not that a particular running ModemManager process has applied them.

On the R86S, verify the installed file and that a restarted ModemManager reports the `wwan0at0(at)` port. The rule itself has no service hook; an already-running ModemManager must be restarted once to read it.

## Observed on R86S (partial result, 2026-12-22 UTC)

After installing only this rule package and manually restarting ModemManager to load it, the live four-port table included `wwan0at0 (at)` and retained it through later re-enumeration. The ModemManager binary hash was unchanged. This verifies the intended AT-port recognition path, not stable connectivity: the device subsequently lost its interface and returned to enabled/idle, `AT+debug?` returned `MobileEquipment.Unknown` while idle, and the complete signal fields were not captured in a real r18 browser session. Manual official reset/enable actions were used for recovery attempts and consumed no autonet budget; their crash/reapply costs and the offline final state are documented in the report.

See the [r18 R86S validation report with partial results](../../docs/r86s-dw5934e-imm/r18受限AT探测重试规则实测.md).
