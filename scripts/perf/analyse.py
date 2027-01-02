"""Cuts the recordings into windows. usage: analyse.py [run...]  Writes windows.json (everything) and prints a table."""
import json, sys, bisect, re, subprocess, statistics as st, io, csv
from pathlib import Path
from place import OUT
TP = Path.home()/".local/bin/trace_processor_shell"
def lerp(ts, vs, t):
    i = bisect.bisect_left(ts, t)
    if i <= 0: return vs[0]
    if i >= len(ts): return vs[-1]
    a, b = ts[i-1], ts[i]; return vs[i-1]+(vs[i]-vs[i-1])*(t-a)/(b-a) if b > a else vs[i]
def diff(series, t0, t1):
    """Growth of a counter from t0 to t1. A process that started inside counts from its first sample."""
    ts, vs = series; return max(0, lerp(ts, vs, t1)-lerp(ts, vs, t0)) if len(ts) > 1 and ts[-1] >= t0 and ts[0] <= t1 else 0
def add(d, k, t, v): a = d.setdefault(k, ([], [])); a[0].append(t); a[1].append(v)
FIELDS = "user sys puser psys ins cyc pcyc nj foot peak rss rd wr lwr pgin idlewk intwk csw sysc mach nthr flt".split()
def mac(path):
    P, T, G, E, O, names, tn = {}, {}, {}, {}, {}, {}, {}
    for l in open(path):
        try: d = json.loads(l)
        except ValueError: continue
        t = d["wall"]
        for p in d["p"]:
            names[p["pid"]] = p["name"] or names.get(p["pid"], "")
            for f in FIELDS:
                if f in p: add(P, (p["pid"], f), t, p[f])
            for i, (id, nm, u, s, pri) in enumerate(p.get("thr", [])): tn[(p["pid"], id)] = nm or ("(main)" if i == 0 else ""); add(T, (p["pid"], id), t, (u+s)/1e6)
        for k, v in d.get("gpu_ns", {}).items(): add(G, k, t, v)
        for k, v in d.get("energy", {}).items(): add(E, k, t, v)
        if "gpu" in d:
            for k, v in d["gpu"].items(): add(O, "gpu_"+k, t, v)
            [add(O, "smc_"+k, t, v) for k, v in d.get("smc", {}).items()]
            add(O, "therm", t, d["therm"]); [add(O, "host%d" % i, t, v) for i, v in enumerate(d["host"])]
            for k, v in d["vm"].items(): add(O, "vm_"+k, t, v)
            for g, ss in d.get("states", {}).items():
                for k, v in ss.items(): add(O, f"state_{g}|{k}", t, v)
    return dict(P=P, T=T, G=G, E=E, O=O, names=names, tn=tn)
def phone(path, off):
    P, H, IO, M, N, O, names, tn = {}, {}, {}, {}, {}, {}, {}, {}; t = 0
    for l in open(path, errors="replace"):
        x = l.split()
        if not x: continue
        try:
            if x[0] == "T": t = float(x[1])-off
            elif x[0] == "p":
                pid = int(x[1]); names[pid] = x[8]; add(P, pid, t, (int(x[2])+int(x[3]))*10.); add(O, ("maj", pid), t, int(x[5])); add(O, ("rss", pid), t, int(x[7]))
            elif x[0] == "t": add(H, (int(x[1]), x[2]), t, int(x[3])/1e6); tn[(int(x[1]), x[2])] = x[6] if len(x) > 6 else "?"
            elif x[0] == "i": [add(IO, (int(x[1]), i), t, int(v)) for i, v in enumerate(x[2:8])]
            elif x[0] == "m": add(M, int(x[1]), t, int(x[2])/1024)
            elif x[0] == "g": add(M, ("gpu", int(x[1])), t, int(x[2])/2**20)
            elif x[0] == "n": add(N, (x[1], "rx"), t, int(x[2])); add(N, (x[1], "tx"), t, int(x[4]))
            elif x[0] == "C": v = list(map(int, x[2:])); add(O, "busy", t, (sum(v[:3])+sum(v[5:8]))*10.)
            elif x[0] == "q": add(O, "gpufreq", t, int(x[1]))
            elif x[0] == "d": add(O, ("dr", x[1]), t, int(x[2])*512); add(O, ("dw", x[1]), t, int(x[3])*512)
            elif x[0] == "f":
                for q in " ".join(x[2:]).split(","):
                    if q.strip(): f, v = q.split(); add(O, ("freq", x[1], int(f)), t, int(v)*10.)
        except (ValueError, IndexError): continue
    return dict(P=P, H=H, IO=IO, M=M, N=N, O=O, names=names, tn=tn)
def rails(path, off):
    """Energy of each rail of the phone, and GPU time of each app id, on the Mac's clock."""
    if not path.exists() or not TP.exists(): return {}
    q = "select 'r' k, t.name n, c.value v, TO_REALTIME(c.ts)/1e9 s from counter c join counter_track t on c.track_id=t.id where t.name glob 'power.rails.*' or t.name glob 'batt.c*' order by c.ts"
    out = subprocess.run([TP, "-Q", q, path], capture_output=True, text=True).stdout; R = {}
    for x in csv.reader(io.StringIO(out)):
        if len(x) == 4 and x[0] == "r" and x[2] != "[NULL]": add(R, x[1], float(x[3])-off, float(x[2]))
    return R
def mean(s, t0, t1):
    v = [b for a, b in zip(*s) if t0 <= a <= t1]; return sum(v)/len(v) if v else lerp(*s, (t0+t1)/2) if s[0] else None
def frames(path, w0, w1):
    if not path.exists(): return {}
    x = [(float(a), b) for a, b in (l.strip().split(",") for l in open(path) if "," in l)]
    p = [a for a, b in x if b == "p"]; g = sorted((b-a)*1000 for a, b in zip(p, p[1:])); s = w1-w0
    o = {"pictures_per_s": len(p)/s, "commits_per_s": sum(b == "c" for a, b in x)/s, "metal_per_s": sum(b == "m" for a, b in x)/s}
    if len(g) > 20:
        o.update(gap_median_ms=g[len(g)//2], gap_p99_ms=g[int(len(g)*.99)], gap_max_ms=g[-1], gaps_over_25ms=sum(v > 25 for v in g), gap_jitter_ms=st.pstdev([v for v in g if v < 25] or [0]), missed_pct=100*sum(round(v/16.67)-1 for v in g if 25 < v < 250)/max(1, sum(round(v/16.67) for v in g if v < 250)))
    return o
def window(m, M, P, R, d):
    a, b = m["t0"], m["t1"]; s = b-a; o = {"scenario": m["scenario"], "pass": m["pass"], "seconds": s, "frames": frames(d/f"{m['scenario']}-{m['pass']}.frames", a, b), "route": m.get("route")}
    procs = {}
    for pid, nm in M["names"].items():
        g = lambda f: diff(M["P"][(pid, f)], a, b) if (pid, f) in M["P"] else 0
        cpu = g("user")+g("sys")
        if (pid, "foot") not in M["P"] or M["P"][(pid, "foot")][0][-1] < a or M["P"][(pid, "foot")][0][0] > b: continue
        x = dict(cpu=cpu/s/10, sys=g("sys")/s/10, pcore=100*(g("puser")+g("psys"))/cpu if cpu else 0, mcyc=g("cyc")/s/1e6, mins=g("ins")/s/1e6, mw=g("nj")/s/1e6, foot=mean(M["P"][(pid, "foot")], a, b)/2**20, foot_end=lerp(*M["P"][(pid, "foot")], b)/2**20, foot_start=lerp(*M["P"][(pid, "foot")], a)/2**20,
                 rd_kb=g("rd")/1024, wr_kb=g("wr")/1024, lwr_kb=g("lwr")/1024, pagein=g("pgin"), wake=(g("idlewk")+g("intwk"))/s, idlewake=g("idlewk")/s, csw=g("csw")/s, sysc=g("sysc")/s, mach=g("mach")/s, flt=g("flt")/s)
        v = [q for t, q in zip(*M["P"][(pid, "foot")]) if a <= t <= b]; x["foot_max"] = max(v)/2**20 if v else x["foot"]
        if (pid, "nthr") in M["P"]: x["threads"] = mean(M["P"][(pid, "nthr")], a, b)
        th = {}
        for k, sr in M["T"].items():
            if k[0] == pid: c = diff(sr, a, b); nmt = M["tn"][k] or "(pool)"; th[nmt] = th.get(nmt, 0)+c/s/10
        if th: x["thr"] = {k: round(v, 3) for k, v in sorted(th.items(), key=lambda z: -z[1]) if v > .004}
        x["pid"] = pid; procs.setdefault(nm, []).append(x)
    o["mac"] = {k: max(v, key=lambda x: (x["cpu"], x["foot"])) for k, v in procs.items()}
    o["mac_all"] = procs
    try: o["driver_cpu"], o["scroll_handler_cpu"] = [float(x)/s/10 for x in m.get("driver_ms", "").split()]
    except ValueError: pass
    if o.get("driver_cpu") and "Mirror" in o["mac"]: o["mac"]["Mirror"]["cpu_raw"] = o["mac"]["Mirror"]["cpu"]; o["mac"]["Mirror"]["cpu"] -= o["driver_cpu"]
    o["ws"] = {k: 100*(m["ws1"][k]-m["ws0"][k])/s for k in m.get("ws1", {}) if k in m.get("ws0", {})}
    o["gpu"] = {k.split(", ")[-1]: diff(v, a, b)/s/1e7 for k, v in M["G"].items() if diff(v, a, b) > 1e5}
    unit = {"mJ": 1, "uJ": 1e-3, "nJ": 1e-6}
    o["power_mw"] = {k.split("|")[0]: diff(v, a, b)*unit.get(k.split("|")[1], 1)/s for k, v in M["E"].items() if "DTL" not in k}; o["power_mw"] = {k: round(v, 2) for k, v in o["power_mw"].items() if v > .5}
    for k in ("smc_system", "smc_dc_in", "gpu_dev", "gpu_inuse", "therm", "vm_comp"): 
        if k in M["O"]: o[k] = mean(M["O"][k], a, b)
    for k in ("vm_swapout", "vm_compr"): o[k] = diff(M["O"][k], a, b) if k in M["O"] else None
    h = [diff(M["O"]["host%d" % i], a, b) for i in range(4)] if "host0" in M["O"] else [0]*4; o["mac_busy"] = 100*(h[0]+h[1]+h[3])/max(1, sum(h))
    fr = {}
    for k, v in M["O"].items():
        if k.startswith("state_"): g, n = k[6:].split("|"); fr.setdefault(g, {})[n] = diff(v, a, b)
    o["states"] = {g: {k: round(100*v/sum(x.values()), 1) for k, v in x.items() if v > .005*sum(x.values())} for g, x in fr.items() if sum(x.values())}
    if P:
        c = {}
        for pid, v in P["P"].items(): c[P["names"][pid]] = c.get(P["names"][pid], 0)+diff(v, a, b)/s/10
        o["phone"] = {k: round(v, 2) for k, v in sorted(c.items(), key=lambda z: -z[1]) if v >= .05}; o["phone_busy"] = diff(P["O"]["busy"], a, b)/s/10
        th = {}
        for k, v in P["H"].items(): q = f"{P['names'].get(k[0], '?')}/{P['tn'][k]}"; th[q] = th.get(q, 0)+diff(v, a, b)/s/10
        o["phone_thr"] = {k: round(v, 3) for k, v in sorted(th.items(), key=lambda z: -z[1]) if v > .03}
        o["phone_io"] = {}
        for (pid, i), v in P["IO"].items():
            x = o["phone_io"].setdefault(P["names"].get(pid, "?"), [0]*6); x[i] += diff(v, a, b)/s
        o["phone_mem"] = {(P["names"].get(k, "?") if not isinstance(k, tuple) else "gpu:"+P["names"].get(k[1], "?")): round(mean(v, a, b), 1) for k, v in P["M"].items() if v[0][0] <= b and v[0][-1] >= a-6}
        o["net_mbit"] = {f"{k[0]}_{k[1]}": round(diff(v, a, b)*8/s/1e6, 3) for k, v in P["N"].items() if diff(v, a, b) > 1000}
        o["phone_disk_kb"] = [sum(diff(v, a, b) for k, v in P["O"].items() if isinstance(k, tuple) and k[0] == w)/1024 for w in ("dr", "dw")]
        o["phone_gpu_mhz"] = (mean(P["O"]["gpufreq"], a, b) or 0)/1000
        f = {}
        for k, v in P["O"].items():
            if isinstance(k, tuple) and k[0] == "freq": x = f.setdefault(k[1], [0, 0]); q = diff(v, a, b); x[0] += q; x[1] += q*k[2]
        o["phone_cpu_mhz"] = {k: round(y/x/1000) for k, (x, y) in f.items() if x}
    if R: o["rails_mw"] = {k.replace("power.rails.", ""): round(diff(v, a, b)/1000/s, 1) for k, v in R.items() if k.startswith("power")}
    return o
def load(name):
    d = OUT/"data"/name; j = json.load(open(d/"marks.json")); off = j["meta"]["clock"]["offset"]
    M = mac(d/"mac.jsonl"); P = phone(d/"phone.txt", off) if (d/"phone.txt").exists() else None
    try: R = rails(d/"rails.pftrace", off)
    except Exception as e: print("rails", e); R = {}
    return [dict(window(m, M, P, R or {}, d), run=name) for m in j["marks"] if not m.get("prompt")]
if __name__ == "__main__":
    runs = sys.argv[1:] or sorted(p.parent.name for p in (OUT/"data").glob("*/marks.json"))
    from concurrent.futures import ProcessPoolExecutor
    with ProcessPoolExecutor(3) as ex: all = [w for r in ex.map(load, runs) for w in r]
    if not sys.argv[1:]: json.dump(all, open(OUT/"windows.json", "w"))
    print(f"{'scenario':24}{'n':>3}{'fps':>6}{'miss%':>6}{'cpu%':>7}{'MB':>6}{'maxMB':>6}{'gpu%':>6}{'wsCPU':>6}{'wsGPU':>6}{'VTcpu':>6}{'VTMB':>6}{'adb':>6}{'wake/s':>7}{'mW':>6} | {'scrcpy':>6}{'helper':>6}{'sflng':>6}{'comp':>6}{'busy%':>6}{'Mbit':>6}{'rails':>7}")
    for w in all:
        q = w["mac"].get("Mirror") or w["mac"].get("mirror-desk") or {}; v = w["mac"].get("VTDecoderXPCService", {}); p = w.get("phone", {}); f = w["frames"]; n = w.get("net_mbit", {})
        gm = sum(x for k, x in w["gpu"].items() if k == "Mirror")
        print(f"{w['scenario']:24}{w['pass']:>3}{f.get('pictures_per_s',0):6.1f}{f.get('missed_pct',0):6.2f}{q.get('cpu',0):7.2f}{q.get('foot',0):6.0f}{q.get('foot_max',0):6.0f}{gm:6.2f}{w['ws'].get('WindowServer',0):6.1f}{w['gpu'].get('WindowServer',0):6.1f}{v.get('cpu',0):6.2f}{v.get('foot',0):6.0f}{w['ws'].get('adb',0):6.1f}{q.get('wake',0):7.0f}{q.get('mw',0):6.0f} | {p.get('scrcpy',0):6.1f}{p.get('dev.mirror.helper',0):6.1f}{p.get('surfaceflinger',0):6.1f}{p.get('dev.mirror.companion',0):6.1f}{w.get('phone_busy',0):6.0f}{max([x for k,x in n.items()] or [0]):6.1f}{sum(w.get('rails_mw',{}).values()):7.0f}")
