import re,json
from mir import *
out=[]; PK="dev.mirror.companion"
def mem():
    t=adb(f"dumpsys meminfo {PK}"); return {k:int(m[1]) for k,p in {"pss":r"TOTAL PSS:\s+(\d+)","java":r"Java Heap:\s+(\d+)","native":r"Native Heap:\s+(\d+)","code":r"Code:\s+(\d+)","graphics":r"Graphics:\s+(\d+)","stack":r"Stack:\s+(\d+)"}.items() if (m:=re.search(p,t))}
def cpu():
    p=adb(f"pidof {PK}").split()[0]; f=adb(f"cat /proc/{p}/stat").rsplit(")",1)[1].split(); return (int(f[11])+int(f[12]))*10
def in_front(): return PK in front(0)
for n in (1,2,3):
    adb("input keyevent 3"); time.sleep(3); a=cpu(); time.sleep(30); out.append(dict(scene="background",n=n,cpu_pct=(cpu()-a)/300,mem=mem()))
    s=adb(f"am start -W -n {PK}/.MainActivity"); time.sleep(2); out.append(dict(scene="open",n=n,ms=int((re.search(r"TotalTime: (\d+)",s) or [0,-1])[1]),state=(re.search(r"LaunchState: (\w+)",s) or [0,"?"])[1]))
    if not in_front(): print("not in front", front(0)); continue
    a=cpu(); time.sleep(10); out.append(dict(scene="open_still",n=n,cpu_pct=(cpu()-a)/100,mem=mem()))
    adb(f"dumpsys gfxinfo {PK} reset >/dev/null"); a=cpu(); t=time.time()
    for i in range(6):
        if not in_front(): break
        adb("input swipe 700 2300 700 900 250; input swipe 700 900 700 2300 250")
    s=time.time()-t; g=adb(f"dumpsys gfxinfo {PK}")
    f=lambda p:(re.search(p,g) or [0,"?"])[1]
    out.append(dict(scene="scroll",n=n,cpu_pct=(cpu()-a)/10/s,frames=f(r"Total frames rendered: (\d+)"),janky=f(r"Janky frames: (.+)"),p50=f(r"50th percentile: (\w+)"),p90=f(r"90th percentile: (\w+)"),p99=f(r"99th percentile: (\w+)"),gpu90=f(r"90th gpu percentile: (\w+)")))
adb("input keyevent 3"); (OUT/"data/companion").mkdir(parents=True,exist_ok=True); (OUT/"data/companion/result.json").write_text(json.dumps(out,indent=1)); [print(x) for x in out]
