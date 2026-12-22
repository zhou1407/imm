#!/usr/bin/env python3
"""Isolated rpcd bridge tests. Uses a mock ctl only; no router, uci or modem access.
Usage: test-luci-rpcd.py PATH_TO_RPCD PATH_TO_HOST_JSHN_SH PATH_TO_HOST_JSHN_BIN_DIR
"""
import json, os, pathlib, subprocess, sys, tempfile
rpcd = pathlib.Path(sys.argv[1]).resolve()
jshn_sh = pathlib.Path(sys.argv[2]).resolve()
host_jshn_dir = pathlib.Path(sys.argv[3]).resolve()
root = pathlib.Path(tempfile.mkdtemp(prefix="dw5934e-rpcd-test-"))
log = root / "args.jsonl"
ctl = root / "mock-ctl"
ctl.write_text('''#!/usr/bin/env python3
import json, os, pathlib, sys
with open(pathlib.Path(os.environ["MOCK_ROOT"]) / "args.jsonl", "a") as f:
    f.write(json.dumps(sys.argv[1:]) + "\\n")
if os.environ.get("MOCK_RETURN_EMPTY") == "1":
    sys.exit(2)
print(json.dumps({"ok": True, "code": "mock-ctl", "args": sys.argv[1:]}))
''')
ctl.chmod(0o755)
passed = 0

def run(*args, stdin="", extra=None):
    e = os.environ.copy()
    e.update({"DW5934E_RPCD_CTL": str(ctl), "DW5934E_RPCD_JSHN": str(jshn_sh), "MOCK_ROOT": str(root)})
    e["PATH"] = str(host_jshn_dir) + ":" + e["PATH"]
    if extra: e.update(extra)
    return subprocess.run(["bash", str(rpcd), *args], input=stdin, text=True, capture_output=True, env=e, timeout=20)

def calls():
    return [json.loads(line) for line in log.read_text().splitlines()] if log.exists() else []

def clear():
    if log.exists(): log.unlink()

def eq(a, b, message=""):
    if a != b: raise AssertionError("%s expected %r got %r" % (message, b, a))

def check(name, fn):
    global passed
    try:
        fn(); print("ok", name); passed += 1
    except Exception as e:
        print("FAIL", name, type(e).__name__, e); raise

def result(r):
    eq(r.returncode, 0, "rpcd exit rc=%r stderr=%r" % (r.returncode, r.stderr))
    try: return json.loads(r.stdout)
    except Exception: raise AssertionError("bad JSON stdout=%r stderr=%r" % (r.stdout, r.stderr))

def test_list():
    clear(); j = result(run("list")); eq(sorted(j), ["apply", "start", "status", "stop"]); eq(j["apply"], {"apn": "str", "iptype": "str"}); eq(j["start"], {}); eq(calls(), [])

def test_noarg_verbs():
    for verb in ("status", "start", "stop"):
        clear(); r = run("call", verb); eq(r.returncode, 0); eq(json.loads(r.stdout)["args"], [verb]); eq(calls(), [[verb]])

def test_apply_fields():
    for payload, expected in [({"apn": "my.apn-1_x", "iptype": "ipv4v6"}, ["apply", "my.apn-1_x", "ipv4v6"]), ({"apn": "", "iptype": "ipv6"}, ["apply", "", "ipv6"]), ({"apn": "a", "iptype": "ipv4"}, ["apply", "a", "ipv4"])]:
        clear(); r = result(run("call", "apply", stdin=json.dumps(payload))); eq(calls(), [expected]); eq(r["args"], expected)

def test_injection_literal():
    clear(); payload = {"apn": "$(touch " + str(root/"pwned") + ");id", "iptype": "ipv4$(id)"}
    result(run("call", "apply", stdin=json.dumps(payload))); eq(calls(), [["apply", payload["apn"], payload["iptype"]]]); eq((root/"pwned").exists(), False)

def test_bad_input():
    for raw in ("", "not-json", "{", '{"apn":', "null", "[]"):
        clear(); r = result(run("call", "apply", stdin=raw)); eq(r.get("ok"), False); eq(r.get("code"), "invalid-argument", "stdin %r"%raw); eq(calls(), [])

def test_missing_fields():
    clear(); result(run("call", "apply", stdin='{"apn":"only-apn"}')); eq(calls(), [["apply", "only-apn", ""]])

def test_unknown():
    clear(); r = result(run("call", "reboot")); eq(r, {"ok": False, "code": "unknown-method"}); eq(calls(), [])
    clear(); r = result(run("call", "status", "extra")); eq(r, {"ok": False, "code": "invalid-argument"}); eq(calls(), [])

def test_empty_backend():
    clear(); r = run("call", "status", extra={"MOCK_RETURN_EMPTY": "1"}); eq(r.returncode, 0); eq(json.loads(r.stdout), {"ok": False, "code": "backend-failed"})

check("list_contract", test_list)
check("status_start_stop_delegate", test_noarg_verbs)
check("apply_fields_preserved", test_apply_fields)
check("injection_remains_literal_argument", test_injection_literal)
check("malformed_json_rejected_without_ctl", test_bad_input)
check("missing_fields_become_empty_strings", test_missing_fields)
check("unknown_or_extra_args_rejected", test_unknown)
check("empty_backend_output_fallback", test_empty_backend)
print("RESULT", passed, "passed, 0 failed")
