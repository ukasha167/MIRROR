"""Where the cycles go. One tracer at a time, apart from the counter runs. usage: deep.py <cpu|phone|memory|gpu|counters|io> <usb|wifi> [passes] [scenario,...]"""
import sys, shutil, xml.etree.ElementTree as ET, collections, json, signal
sys.argv = [sys.argv[0]]+sys.argv[1:]
import mir
from mir import *
kind, way = sys.argv[1], sys.argv[2]; passes = int(sys.argv[3]) if len(sys.argv) > 3 else 3; only = sys.argv[4].split(",") if len(sys.argv) > 4 else None
_argv = sys.argv; sys.argv = ["suite", "steady", way]
import suite
sys.argv = _argv
TRACES = OUT/"deep"/f"{kind}-{way}"; TRACES.mkdir(parents=True, exist_ok=True)
SECONDS = 12
def acts(*cycle, gap=1.3):
    """Repeats window commands in a thread while the tracer records."""
    import threading
    stop = threading.Event()
    def go():
        while not stop.is_set():
            for c in cycle:
                if stop.is_set(): return
                drive(*c); stop.wait(gap)
    t = threading.Thread(target=go, daemon=True); t.start()
    return lambda: (stop.set(), t.join(5))
none = lambda: None
def scroll(d): suite.open_settings(d); must("scroll", 14, 12, 3); return lambda: drive("stop")
def still_app(d): suite.open_settings(d); return none
def home(d): suite.fresh(d); return none
def sound(d): suite.open_media(d, "audio", "AudioPreviewActivity"); time.sleep(2); return lambda: (adb("input keyevent 86"), suite.fresh(d))
def video(d): suite.open_media(d, "video", "PreviewActivity"); return lambda: (adb("input keyevent 86"), suite.fresh(d))
def big(d):
    suite.open_settings(d); must("size", 1180, 800); time.sleep(3); must("scroll", 14, 12, 3); return lambda: (drive("stop"), drive("menu", "View", "Phone's Shape"), time.sleep(2))
def closed(d): must("close"); time.sleep(6); return lambda: (drive("menu", "Window", "Show Phone"), time.sleep(6))
def typing(d): adb(f"am start --display {d} -a android.settings.APP_SEARCH_SETTINGS"); time.sleep(2.5); must("type", "wireless network display battery storage "*5, 90); return lambda: (time.sleep(3), suite.fresh(d))
def covered(d): suite.open_settings(d); must("cover"); must("scroll", 14, 12, 3); return lambda: (drive("stop"), drive("uncover"))
BIG = OUT/"media/mirror-prof-big.bin"
def sending(d):
    suite.fresh(d); adb("rm -f /sdcard/Download/mirror-prof-big*"); import threading; stop = threading.Event()
    def go():
        while not stop.is_set():
            adb("rm -f /sdcard/Download/mirror-prof-big*"); drive("drop", BIG); stop.wait(10.5 if way == "usb" else 40)
    t = threading.Thread(target=go, daemon=True); t.start(); return lambda: (stop.set(), t.join(12), time.sleep(4 if way == "usb" else 110), adb("rm -f /sdcard/Download/mirror-prof-big*"))
def notices(d):
    suite.fresh(d); adb("(for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18; do cmd notification post -t 'Mirror profile' mirrorprof$i \"Test $i $RANDOM\"; sleep 1; done) >/dev/null 2>&1 &"); return lambda: time.sleep(6)
U = lambda *c, before=still_app: (lambda d: (before(d), acts(*c))[1])
P = lambda x: ("menu", "Phone", x)
SCENES = {"scroll": scroll, "sound": sound, "idle_app": still_app, "idle_home": home, "video": video, "scroll_big": big, "typing": typing, "covered_scrolling": covered, "window_closed": closed,
          "switcher": U(P("App Switcher"), P("Home")), "quick_settings": U(P("Quick Settings"), P("Quick Settings")), "recent_files": U(P("Recent Files"), P("Recent Files")), "search_list": U(P("Search"), P("Home"), before=home),
          "resize": U(("size", 600, 800, "a"), ("size", 353, 781, "a")), "sending": sending, "notices": notices, "settings_window": U(("menu", "Mirror", "Settings..."), ("closesettings",))}

def deref(root):
    ids = {e.get("id"): e for e in root.iter() if e.get("id")}
    return lambda e: ids.get(e.get("ref"), e) if e is not None and e.get("ref") else e
OURS = ("Mirror",)
def time_profile(trace, out):
    xml = sh("xctrace", "export", "--input", trace, "--xpath", '/trace-toc/run[@number="1"]/data/table[@schema="time-profile"]', t=240)
    root = ET.fromstring(xml); R = deref(root); self_, incl, ours, thr, folded, bins = (collections.Counter() for _ in range(6)); total = 0
    for row in root.iter("row"):
        w = R(row.find("weight")); w = float(w.text)/1e6 if w is not None and w.text else 1.; total += w
        th = R(row.find("thread")); tn = re.sub(r"\s*0x[0-9a-f]+.*", "", th.get("fmt", "?")) if th is not None else "?"; thr[tn] += w
        bt = R(row.find("backtrace")); bt = R(row.find("tagged-backtrace")) if bt is None else bt
        if bt is not None and bt.tag == "tagged-backtrace" and bt.find("backtrace") is not None: bt = R(bt.find("backtrace"))
        if bt is None: self_["(no stack)"] += w; continue
        names = []
        for f in bt.findall("frame"):
            f = R(f); b = R(f.find("binary")); names.append((f.get("name") or f.get("addr") or "?", b.get("name") if b is not None else "?"))
        if not names: continue
        self_["%s  [%s]" % names[0]] += w; bins[names[0][1]] += w
        for x in {"%s  [%s]" % n for n in names}: incl[x] += w
        o = next((n for n, b in names if b == "Mirror" and not n.startswith("main")), None); ours[o or "(no Mirror code: %s)" % names[-1][0]] += w
        folded[tn+";"+";".join(n for n, b in reversed(names))] += w
    top = lambda c, n: [[k, round(v, 1), round(100*v/total, 2)] for k, v in c.most_common(n)] if total else []
    json.dump(dict(total_ms=total, threads=top(thr, 30), binaries=top(bins, 30), self=top(self_, 80), nearest_mirror=top(ours, 60), inclusive=top(incl, 150)), open(f"{out}.json", "w"), indent=0)
    Path(f"{out}.folded").write_text("\n".join(f"{k} {v:.0f}" for k, v in folded.most_common()))
    return total
def record(template, pid, out, seconds=SECONDS, extra=()):
    tr = Path(f"{out}.trace"); shutil.rmtree(tr, ignore_errors=True)
    r = subprocess.run(["xctrace", "record", "--template", template, "--attach", str(pid), "--time-limit", f"{seconds}s", "--output", str(tr), *extra], capture_output=True, text=True, timeout=seconds+180)
    return tr if tr.exists() else print("no trace", r.stderr[-300:], flush=True)
FULL = """duration_ms: %d
buffers: { size_kb: 131072 fill_policy: RING_BUFFER }
data_sources: { config: { name: "linux.ftrace" ftrace_config: { buffer_size_kb: 16384 drain_period_ms: 250 symbolize_ksyms: false
 ftrace_events: "sched/sched_switch" ftrace_events: "sched/sched_waking" ftrace_events: "power/cpu_frequency" ftrace_events: "power/cpu_idle" ftrace_events: "power/gpu_frequency" ftrace_events: "power/gpu_work_period" ftrace_events: "block/block_rq_issue" ftrace_events: "block/block_rq_complete"
 atrace_categories: "gfx" atrace_categories: "view" atrace_categories: "video" atrace_categories: "audio" atrace_categories: "binder_driver" atrace_categories: "wm" atrace_categories: "am" atrace_apps: "*" } } }
data_sources: { config: { name: "linux.process_stats" process_stats_config { scan_all_processes_on_start: true proc_stats_poll_ms: 1000 } } }
data_sources: { config: { name: "android.surfaceflinger.frametimeline" } }
data_sources: { config: { name: "android.power" android_power_config { battery_poll_ms: 1000 collect_power_rails: true } } }
"""
def main():
    vol = sh("osascript", "-e", "output muted of (get volume settings)").strip(); sh("osascript", "-e", "set volume with output muted")
    names = [s for s in SCENES if not only or s in only]
    try:
        for n in range(1, passes+1):
            m = None
            for s in names:
                out = TRACES/f"{s}-{n}"
                try:
                    if m is None:
                        if way == "wifi": cable(False)
                        m = Mirror((), TRACES/"mirror.log"); wait_display(); time.sleep(5); must("front")
                        if way not in route(m.pid): print("ROUTE", route(m.pid))
                    d = virtual_display(); end = SCENES[s](d); time.sleep(1.5)
                    if kind == "cpu": tr = record("Time Profiler", m.pid, out)
                    elif kind == "counters": tr = record("CPU Counters", m.pid, out)
                    elif kind == "gpu": tr = record("Metal System Trace", m.pid, out, 6)
                    elif kind == "io": tr = record("File Activity", m.pid, out)
                    elif kind == "memory":
                        for t, c in {"footprint": ["footprint", "-p", m.pid], "vmmap": ["vmmap", "--summary", m.pid], "heap": ["heap", "-s", m.pid], "regions": ["vmmap", m.pid]}.items(): Path(f"{out}.{t}").write_text(sh(*c, t=120))
                    elif kind == "phone":
                        Path("/tmp/full.cfg").write_text(FULL % 8000); sh("adb", "-s", dev(), "push", "/tmp/full.cfg", "/data/misc/perfetto-configs/mirror-full.cfg")
                        adb("perfetto --txt -c /data/misc/perfetto-configs/mirror-full.cfg -o /data/misc/perfetto-traces/mirror-full.pftrace", t=60); sh("adb", "-s", dev(), "pull", "/data/misc/perfetto-traces/mirror-full.pftrace", f"{out}.pftrace", t=120)
                        pids = ",".join(l.split()[0] for l in adb("ps -A -o PID,ARGS").splitlines() if "scrcpy.Server" in l or "helper.Main daemon" in l)
                        adb(f"simpleperf record -p {pids} -e cpu-clock:u -f 2000 -g --duration 8 -o {PHONE}-sp.data >/dev/null 2>&1; simpleperf report -i {PHONE}-sp.data --sort pid,comm,dso,symbol -n > {PHONE}-sp.txt 2>&1; simpleperf report -i {PHONE}-sp.data --sort pid,comm,symbol --children -n > {PHONE}-spc.txt 2>&1", t=150)
                        sh("adb", "-s", dev(), "pull", f"{PHONE}-sp.txt", f"{out}.simpleperf.txt"); sh("adb", "-s", dev(), "pull", f"{PHONE}-spc.txt", f"{out}.children.txt")
                    end()
                    if kind == "cpu" and tr: print(time.strftime("%H:%M:%S"), s, n, "ms of samples", round(time_profile(tr, out)), flush=True); (n > 1 and shutil.rmtree(tr))
                    else: print(time.strftime("%H:%M:%S"), kind, s, n, flush=True)
                except Exception as e:
                    print("PROBLEM", kind, s, n, repr(e), flush=True); drive("stop"); drive("uncover"); m and m.quit(); m = None; time.sleep(3)
            m and m.quit(); cable(True); time.sleep(3)
    finally:
        cable(True); adb(f"input keyevent 86; rm -f {PHONE}-sp* /data/misc/perfetto-traces/mirror-full.pftrace /data/misc/perfetto-configs/mirror-full.cfg")
        if vol != "true": sh("osascript", "-e", "set volume without output muted")
    print("DONE deep", kind, way, flush=True)
if kind == 'parse':
    for t in sorted((OUT/'deep').glob('cpu-*/*.trace')): print(t.name, time_profile(t, t.with_suffix('')))
else: main()
