#!/usr/bin/env python3
"""Isolated tests for dw5934e-ctl. No target, modem, serial port or uci is touched.
Usage: test-luci-backend.py PATH_TO_CTL PATH_TO_JSHN_SH [PATH_TO_HOST_JSHN_BIN_DIR]
"""
import json, os, pathlib, shutil, subprocess, sys, tempfile

ctl = pathlib.Path(sys.argv[1]).resolve()
jshn_sh = pathlib.Path(sys.argv[2]).resolve()
host_jshn_dir = pathlib.Path(sys.argv[3]).resolve() if len(sys.argv) > 3 else None
passed = 0

MOCK_UCI = r'''#!/usr/bin/env python3
import os,pathlib,sys,shutil
r=pathlib.Path(os.environ["MOCK_ROOT"]); a=[x for x in sys.argv[1:] if x!="-q"]
def log(x):
    with open(r/"calls.log","a") as f: f.write("uci "+x+"\n")
def load(p):
    d={}
    if p.exists():
        for s in p.read_text().splitlines():
            if "=" in s:
                k,v=s.split("=",1); d[k]=v
    return d
def save(p,d): p.write_text("".join(k+"="+v+"\n" for k,v in d.items()))
stage=r/"uci.stage"; live=r/"uci.db"
if a[0]=="get":
    k=a[1].split(".")[-1]; d=load(live)
    if k in d: print(d[k]); sys.exit(0)
    sys.exit(1)
if a[0]=="set":
    spec,val=a[1].split("=",1); k=spec.split(".")[-1]; d=load(stage); d[k]=val; save(stage,d); log("set "+k+"="+val); sys.exit(0)
if a[0]=="delete":
    k=a[1].split(".")[-1]; d=load(stage); d.pop(k,None); save(stage,d); log("delete "+k); sys.exit(0)
if a[0]=="commit":
    log("commit "+a[1])
    if os.environ.get("MOCK_FAIL_COMMIT")=="1": sys.exit(1)
    shutil.copyfile(stage,live); sys.exit(0)
sys.exit(2)
'''
MOCK_INIT = r'''#!/usr/bin/env python3
import os,pathlib,sys
r=pathlib.Path(os.environ["MOCK_ROOT"]); a=sys.argv[1] if len(sys.argv)>1 else ""
st=r/"init.state"
with open(r/"calls.log","a") as f: f.write("init "+a+"\n")
if a=="running": sys.exit(0 if st.exists() and st.read_text().strip()=="1" else 1)
if a=="start":
    if os.environ.get("MOCK_FAIL_START_ALWAYS")=="1": sys.exit(1)
    marker=r/"start.failed.once"
    if os.environ.get("MOCK_FAIL_START_ONCE")=="1" and not marker.exists():
        marker.write_text("1"); sys.exit(1)
    st.write_text("1"); sys.exit(0)
if a=="stop": st.write_text("0"); sys.exit(0)
sys.exit(2)
'''
MOCK_MM = r'''#!/usr/bin/env python3
import os,pathlib,sys,time
r=pathlib.Path(os.environ["MOCK_ROOT"]); args=sys.argv[1:]
if "-K" in args:
    print((r/"mm.txt").read_text()); sys.exit(0)
if any(x.startswith("--command=") for x in args):
    with open(r/"calls.log","a") as f: f.write("mmcli at\n")
    mode=(r/"mm_mode").read_text().strip()
    if mode=="success":
        resp=(r/"at.txt").read_text().rstrip("\n")
        print("response: '"+resp+"'"); sys.exit(0)
    if mode=="no-at-port": print("error: command failed: 'No AT port available to run command'",file=sys.stderr); sys.exit(1)
    if mode=="unauthorized": print("error: command failed: 'Unauthorized: Operation only allowed in debug mode'",file=sys.stderr); sys.exit(1)
    if mode=="unsupported": print("error: command failed: 'MobileEquipment.Unknown: Unknown error'",file=sys.stderr); sys.exit(1)
    if mode=="timeout": print("error: command failed: 'Serial.ResponseTimeout: Response timeout'",file=sys.stderr); sys.exit(1)
    if mode=="invalid-format":
        print("response: 'NO DATA'"); sys.exit(0)
sys.exit(2)
'''
MOCK_GUARD = r'''#!/usr/bin/env python3
import os,pathlib
with open(pathlib.Path(os.environ["MOCK_ROOT"])/"calls.log","a") as f: f.write("guard status\n")
print("status=protecting\ndetail=host-runtime-pm-disabled temp=43000 high_count=0\nupdated_epoch=1\nupdated_uptime=10\nmode=protect\nthermal_trips=0\nthermal_trips_bad=9\ntemp_mc=43000")
'''
MM = """  modem.generic.state                             : connected
  modem.3gpp.registration-state                   : home
  modem.generic.access-technologies.value[1]      : 5gnr
"""
AT5 = """RAT:NR5G_SA
mcc:001,mnc:01
nr_band:n78
nr_band_width:100.0MHz
nr_channel:627264
nr_pci:19
nr_rsrp:-89dBm rx_diversity: 15 (-92.6dBm,-88.7dBm,-140dBm,-140dBm)
nr_rsrq:-13dB
nr_snr:1.5dB"""
AT4 = """RAT:LTE
lte_band:B3
lte_band_width:20.0MHz
lte_channel:1650
lte_pci:120
lte_rsrp:-101dBm
lte_rsrq:-14dB
lte_rssi:-75dBm
lte_snr:3.5dB"""
DB = "enabled=1\napn=3gnet\niptype=ipv4v6\nforce_connection=0\nenabled_other_marker=unchanged\n"

class Env:
    def __init__(self):
        self.r = pathlib.Path(tempfile.mkdtemp(prefix="dw5934e-ctl-test-"))
        self.bin = self.r/"bin"; self.bin.mkdir()
        for name,body in {"uci":MOCK_UCI,"dw-init":MOCK_INIT,"mmcli":MOCK_MM,"guard":MOCK_GUARD}.items():
            p=self.bin/name; p.write_text(body); p.chmod(0o755)
        self.db(DB); (self.r/"mm.txt").write_text(MM); (self.r/"at.txt").write_text(AT5); (self.r/"mm_mode").write_text("success"); (self.r/"init.state").write_text("1")
    def db(self,s):
        (self.r/"uci.stage").write_text(s); (self.r/"uci.db").write_text(s)
    def at(self,s): (self.r/"at.txt").write_text(s)
    def run(self,*args,extra=None):
        e=os.environ.copy(); e.update({"MOCK_ROOT":str(self.r),"DW5934E_CTL_TEST_BINDIR":str(self.bin),"DW5934E_JSHN_SH":str(jshn_sh),"DW5934E_CTL_RUN_DIR":str(self.r/"run"),"DW5934E_CTL_LOCK":str(self.r/"lock"),"DW5934E_CTL_INIT":str(self.bin/"dw-init"),"DW5934E_CTL_GUARD":str(self.bin/"guard")})
        if host_jshn_dir: e["PATH"]=str(host_jshn_dir)+":"+e["PATH"]
        if extra: e.update(extra)
        return subprocess.run(["bash",str(ctl),*args],env=e,text=True,capture_output=True,timeout=20)
    def calls(self): return (self.r/"calls.log").read_text().splitlines() if (self.r/"calls.log").exists() else []
    def clear(self):
        p=self.r/"calls.log"
        if p.exists(): p.unlink()

def check(name,fn):
    global passed
    try: fn(); print("ok",name); passed+=1
    except Exception as e: print("FAIL",name,type(e).__name__,e); raise

def js(r):
    try: return json.loads(r.stdout)
    except Exception: raise AssertionError("bad JSON rc=%s stdout=%r stderr=%r"%(r.returncode,r.stdout,r.stderr))

def eq(a,b,msg=""):
    if a!=b: raise AssertionError("%s expected %r got %r"%(msg,b,a))

def test5g():
    x=Env(); j=js(x.run("status")); eq(j["rat"],"5g"); eq(j["rat_source"],"at-debug"); eq(j["band"],"n78"); eq(j["channel"],"627264"); eq(j["channel_type"],"NR-ARFCN"); eq(j["frequency_mhz"],"3408.960"); eq(j["pci"],"19"); eq(j["bandwidth"],"100.0MHz"); eq(j["signal"],{"ok":True,"reason":"","rsrp":"-89","rsrq":"-13","rssi":"","sinr":"1.5"}); eq(j["at"],{"available":True,"reason":""}); eq(j["guard"],{"status":"protecting","temp":"43.0","trips":"0"}); eq(j["autonet"],{"state":"","detail":"","updated":0}); eq(j["apn"],"3gnet"); eq(x.calls(),["init running","guard status","mmcli at"])

def test4g():
    x=Env(); x.at(AT4); j=js(x.run("status")); eq(j["rat"],"4g"); eq(j["band"],"B3"); eq(j["channel"],"1650"); eq(j["channel_type"],"EARFCN"); eq(j["frequency_mhz"],""); eq(j["pci"],"120"); eq(j["signal"]["rsrp"],"-101"); eq(j["signal"]["rsrq"],"-14"); eq(j["signal"]["rssi"],"-75"); eq(j["signal"]["sinr"],"3.5"); eq(j["signal"]["ok"],True)

def testpartial():
    x=Env(); x.at("RAT:lte\nlte_snr:7.5dB"); j=js(x.run("status")); eq(j["rat"],"4g"); eq(j["signal"]["ok"],True); eq(j["signal"]["rsrp"],""); eq(j["signal"]["sinr"],"7.5")

def testsentinel():
    x=Env(); x.at("RAT:NR5G_SA\nnr_rsrp:255\nnr_rsrq:255\nnr_snr:255"); j=js(x.run("status")); eq(j["signal"]["ok"],False); eq(j["signal"]["reason"],"sentinel-only"); eq(j["signal"]["rsrp"],""); eq(j["at"]["available"],True); eq(j["rat"],"5g")

def testunsupported():
    x=Env(); (x.r/"mm_mode").write_text("unsupported"); j=js(x.run("status")); eq(j["at"],{"available":True,"reason":""}); eq(j["signal"]["ok"],False); eq(j["signal"]["reason"],"unsupported"); eq(j["rat"],"5g"); eq(j["rat_source"],"modemmanager"); eq(j["signal"]["rsrp"],"")

def testchannel_errors():
    for mode,reason in [("no-at-port","no-at-port"),("unauthorized","authorization"),("timeout","timeout")]:
        x=Env(); (x.r/"mm_mode").write_text(mode); j=js(x.run("status")); eq(j["at"],{"available":False,"reason":reason}); eq(j["signal"]["ok"],False); eq(j["signal"]["reason"],reason); eq(j["rat"],"5g"); eq(j["rat_source"],"modemmanager")
    x=Env(); (x.r/"mm_mode").write_text("invalid-format"); j=js(x.run("status")); eq(j["at"]["available"],True); eq(j["signal"]["reason"],"invalid-response")

def test_start_stop():
    x=Env(); x.db(DB.replace("enabled=1","enabled=0")); (x.r/"init.state").write_text("0"); j=js(x.run("start")); eq(j,{"ok":True,"code":"started","enabled":True,"apn":"3gnet","iptype":"ipv4v6"}); eq((x.r/"init.state").read_text(),"1"); eq("enabled=1" in (x.r/"uci.db").read_text(),True); x.clear(); j=js(x.run("start")); eq(j["code"],"already-started"); eq(x.calls(),["init running"]); j=js(x.run("stop")); eq(j["code"],"stopped"); eq(j["enabled"],False); eq((x.r/"uci.db").read_text().splitlines()[0],"enabled=0"); assert "init stop" in x.calls() and "init stop" in x.calls(); assert "guard status" not in x.calls(); x.clear(); j=js(x.run("stop")); eq(j["code"],"already-stopped"); eq(x.calls(),["init running"])

def test_apply():
    x=Env(); x.clear(); j=js(x.run("apply","internet","ipv4")); eq(j["ok"],True); eq(j["code"],"applied-restarted"); eq(j["apn"],"internet"); eq(j["iptype"],"ipv4"); assert (x.r/"uci.db").read_text()==DB.replace("apn=3gnet","apn=internet").replace("iptype=ipv4v6","iptype=ipv4"), "only owned fields change"; cs=x.calls(); eq(cs[:2],["uci set apn=internet","uci set iptype=ipv4"]); assert cs[2]=="uci commit dw5934e-autonet" and "init stop" in cs and "init start" in cs and "guard status" not in cs; x.clear(); j=js(x.run("apply","internet","ipv4")); eq(j["code"],"unchanged"); eq(x.calls(),[])

def test_apply_stopped_empty():
    x=Env(); x.db(DB.replace("enabled=1","enabled=0")); (x.r/"init.state").write_text("0"); x.at("RAT:NR5G_SA\nnr_rsrp:-90dBm"); j=js(x.run("apply","","ipv6")); eq(j["code"],"saved-stopped"); eq(j["enabled"],False); eq(j["apn"],""); eq(j["iptype"],"ipv6"); assert "apn=" not in (x.r/"uci.db").read_text(); assert "init start" not in x.calls() and "init stop" not in x.calls(); j=js(x.run("status")); eq(j["apn"],""); eq(j["enabled"],False); eq(j["iptype"],"ipv6"); eq(j["service"]["running"],False)

def test_validation():
    x=Env(); x.clear(); orig=(x.r/"uci.db").read_text()
    for apn,ip,code in [("../x","ipv4","invalid-apn"),("bad apn","ipv4","invalid-apn"),("x"*101,"ipv4","invalid-apn"),("valid_apn-1.ok","ipv4v5","invalid-iptype"),("valid_apn-1.ok","","invalid-iptype")]:
        r=x.run("apply",apn,ip); eq(r.returncode,1); j=js(r); eq(j,{"ok":False,"code":code}); eq((x.r/"uci.db").read_text(),orig); eq(x.calls(),[])
    j=js(x.run("apply","A-z_0.9","ipv4v6")); eq(j["ok"],True); eq(j["apn"],"A-z_0.9")

def test_rollback_start():
    x=Env(); (x.r/"init.state").write_text("1"); x.clear(); r=x.run("apply","newapn","ipv4",extra={"MOCK_FAIL_START_ONCE":"1"}); eq(r.returncode,1); eq(js(r),{"ok":False,"code":"service-start-failed"}); eq((x.r/"uci.db").read_text(),DB); eq((x.r/"uci.stage").read_text(),DB); eq((x.r/"init.state").read_text(),"1"); assert "init start" in x.calls() and x.calls().count("init start")==2

def test_start_failure_disabled():
    x=Env(); x.db(DB.replace("enabled=1","enabled=0")); (x.r/"init.state").write_text("0"); r=x.run("start",extra={"MOCK_FAIL_START_ALWAYS":"1"}); eq(r.returncode,1); eq(js(r),{"ok":False,"code":"service-start-failed"}); eq((x.r/"uci.db").read_text(),DB.replace("enabled=1","enabled=0")); eq((x.r/"init.state").read_text(),"0")

def test_commit_failure():
    x=Env(); r=x.run("apply","other","ipv4",extra={"MOCK_FAIL_COMMIT":"1"}); eq(r.returncode,1); eq(js(r),{"ok":False,"code":"commit-failed"}); eq((x.r/"uci.db").read_text(),DB); assert "init stop" not in x.calls()

def test_lock():
    x=Env(); x.clear(); (x.r/"lock").mkdir(); (x.r/"lock"/"pid").write_text(str(os.getpid())+"\n"); r=x.run("stop"); eq(r.returncode,1); eq(js(r),{"ok":False,"code":"busy"}); eq((x.r/"init.state").read_text(),"1"); eq(x.calls(),[]); (x.r/"lock"/"pid").write_text(""); r=x.run("stop"); eq(r.returncode,1); eq(js(r),{"ok":False,"code":"busy"}); eq((x.r/"init.state").read_text(),"1"); eq(x.calls(),[]); (x.r/"lock"/"pid").write_text("99999999\n"); j=js(x.run("stop")); eq(j["code"],"stopped"); assert not (x.r/"lock").exists()

def test_unknown():
    x=Env(); r=x.run("bogus"); eq(r.returncode,2); eq(js(r),{"ok":False,"code":"unknown-command"})
    r=x.run("apply","onlyone"); eq(r.returncode,1); eq(js(r),{"ok":False,"code":"invalid-argument"})

for name,fn in [("5g_real_format",test5g),("4g_fixture",test4g),("partial_signal",testpartial),("sentinels",testsentinel),("unsupported_command",testunsupported),("channel_unavailable",testchannel_errors),("start_stop_idempotent",test_start_stop),("apply_restarts_once",test_apply),("apply_stopped_empty_apn",test_apply_stopped_empty),("input_validation",test_validation),("rollback_failed_start",test_rollback_start),("start_failure_disabled",test_start_failure_disabled),("commit_failure",test_commit_failure),("concurrent_and_stale_lock",test_lock),("unknown_and_arity",test_unknown)]:
    check(name,fn)
print("RESULT %d passed, 0 failed"%passed)
