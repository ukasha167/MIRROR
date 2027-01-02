"""Shared pieces: the phone, the profiling copy of Mirror, its test driver and the two samplers."""
import json, os, re, signal, socket, subprocess, time
from pathlib import Path
from place import OUT, APP, phone as find_phone
S = find_phone()
SOCK = "/tmp/mirror-drive.sock"
PHONE = "/data/local/tmp/mirror-prof"
NAMES = ["Mirror", "mirror-desk", "mirror-window", "VTDecoderXPCService", "adb", "MirrorWidget", "coreaudiod", "usernoted", "NotificationCenter"]

def sh(*a, t=40):
    try: return subprocess.run([str(x) for x in a], capture_output=True, text=True, timeout=t).stdout
    except subprocess.TimeoutExpired: return ""
W = None
def dev():
    """The cable, or wireless adb while the cable is detached."""
    return W or S
def adb(cmd, t=40): return sh("adb", "-s", dev(), "shell", cmd, t=t)
def devices(): return dict(l.split("\t")[:2] for l in sh("adb", "devices").splitlines() if "\t" in l)
def cable(on):
    """Detaches or attaches the phone's USB in the adb server, which runs with ADB_LIBUSB=1."""
    global W
    sh("adb", "-s", S, "attach" if on else "detach")
    for _ in range(40):
        d = devices(); wireless = [k for k, v in d.items() if "tls-connect" in k and v == "device"]
        if on and d.get(S) == "device": W = None; return
        if not on and d.get(S) == "detached" and wireless: W = wireless[0]; return
        time.sleep(.5)
    raise RuntimeError(f"cable {on}: {list(devices().values())}")
def route(pid):
    o = sh("lsof", "-Pan", "-p", pid, "-i", "TCP") or sh("lsof", "-Pan", "-p", pid, "-i", "TCP"); r = {}
    for l in o.splitlines()[1:]:
        if "ESTAB" in l and ":5037" not in l:
            k = "wifi" if ":47113" in l else "usb" if "127.0.0.1" in l else "other"; r[k] = r.get(k, 0)+1
    return r

def drive(*a, t=20):
    s = socket.socket(socket.AF_UNIX); s.settimeout(t)
    try:
        s.connect(SOCK); s.sendall("|".join(map(str, a)).encode()); out = b""
        while True:
            b = s.recv(65536)
            if not b: return out.decode()
            out += b
    except OSError as e: return f"ERR {e}"
    finally: s.close()

def must(*a):
    r = drive(*a)
    if r.startswith("ERR"): raise RuntimeError(f"{a}: {r}")
    return r

class Mirror:
    def __init__(self, args=(), log="/dev/null"):
        env = dict(os.environ, DYLD_INSERT_LIBRARIES=str(OUT/"bin/drive.dylib"), MIRROR_DRIVE=SOCK)
        if os.path.exists(SOCK): os.unlink(SOCK)
        self.started = time.time()
        self.p = subprocess.Popen([APP/"Mirror.app/Contents/MacOS/Mirror", "-Session.authPolicy", "whileUnlocked", *args],
                                  env=env, stdout=open(log, "a"), stderr=subprocess.STDOUT)
        self.pid = self.p.pid
        for _ in range(100):
            if os.path.exists(SOCK) and not drive("info").startswith("ERR"): break
            time.sleep(.05)
    def quit(self):
        if self.p.poll() is None:
            self.p.send_signal(signal.SIGTERM)
            try: self.p.wait(8)
            except subprocess.TimeoutExpired: self.p.kill()

def virtual_display():
    out = adb("dumpsys display | grep -oE 'displayId [0-9]+' | sort -u")
    ids = [int(x.split()[1]) for x in out.splitlines() if x.split()[1] != "0"]
    return max(ids) if ids else None
def wait_display(t=20):
    end = time.time()+t
    while time.time() < end:
        d = virtual_display()
        if d: return d
        time.sleep(.3)
    raise RuntimeError("no display on the phone")

def front(display):
    """The app in front on that display, without Mirror's own corner."""
    out = adb(f"dumpsys activity activities | sed -n '/^Display #{display} /,/^Display #/p' | grep topResumedActivity=")
    for l in out.splitlines():
        m = re.search(r"u0 (\S+)", l)
        if m and "CornerActivity" not in m[1]: return m[1]
    return ""

def link_log(since):
    t = time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(since))
    return [l for l in sh("/usr/bin/log", "show", "--start", t, "--predicate", 'subsystem == "dev.mirror.link"', "--style", "compact", "--info").splitlines() if "dev.mirror.link" in l]

def clock_offset():
    """Phone clock minus Mac clock, from the fastest of 8 tries."""
    best = None
    for _ in range(8):
        a = time.time(); v = adb("date +%s%N").strip(); b = time.time()
        if v.isdigit() and (best is None or b-a < best[0]): best = (b-a, int(v)/1e9-(a+b)/2)
    return {"offset": best[1], "rtt": best[0]}

PERFETTO = """duration_ms: %d
write_into_file: true
file_write_period_ms: 10000
buffers: { size_kb: 8192 fill_policy: RING_BUFFER }
data_sources: { config: { name: "android.power" target_buffer: 0 android_power_config: { battery_poll_ms: 1000 battery_counters: BATTERY_COUNTER_CURRENT battery_counters: BATTERY_COUNTER_VOLTAGE collect_power_rails: true } } }
data_sources: { config: { name: "linux.ftrace" target_buffer: 0 ftrace_config: { ftrace_events: "power/gpu_work_period" ftrace_events: "power/gpu_frequency" drain_period_ms: 1000 } } }
"""

class Run:
    """One recording. Counters only: no tracer runs during it."""
    def __init__(self, name, seconds):
        self.dir = OUT/"data"/name; self.dir.mkdir(parents=True, exist_ok=True)
        for f in self.dir.glob("*"): f.unlink()
        self.marks = []; self.meta = {"name": name, "start": time.time()}
        self.seconds = seconds; self.pid = None
    def __enter__(self):
        self.meta["clock"] = clock_offset()
        self.meta["before"] = self.state()
        (self.dir/"pf.cfg").write_text(PERFETTO % (self.seconds*1000))
        sh("adb", "-s", dev(), "push", self.dir/"pf.cfg", "/data/misc/perfetto-configs/mirror-prof.cfg")
        adb(f"rm -f {PHONE}.txt /data/misc/perfetto-traces/mirror-prof.pftrace; "
            f"setsid {PHONE}-sampler {PHONE}.txt 1000 {self.seconds} </dev/null >/dev/null 2>&1 & "
            f"setsid perfetto --txt -c /data/misc/perfetto-configs/mirror-prof.cfg -o /data/misc/perfetto-traces/mirror-prof.pftrace </dev/null >/dev/null 2>&1 & sleep 0.3")
        self.mac = subprocess.Popen([OUT/"bin/macsample", self.dir/"mac.jsonl", "250", *NAMES])
        time.sleep(1); return self
    def state(self):
        return {"battery": adb("dumpsys battery | grep -E 'level|temperature|voltage'").split(), "thermal": adb("dumpsys thermalservice | grep -A30 'Current temperatures' | grep -oE 'mValue=[0-9.]+, mType=[0-9]+, mName=[A-Za-z0-9_-]+'").splitlines(),
                "wifi": adb("dumpsys wifi | grep mWifiInfo | grep -oE 'RSSI: -[0-9]+|Link speed: [0-9]+Mbps|Frequency: [0-9]+MHz' | sort -u").splitlines(), "top": sh("ps", "-Ao", "pcpu,comm", "-r").splitlines()[1:8]}
    def window(self, scenario, n, seconds, warm=0, note=None):
        """Measures `seconds` of whatever goes on now."""
        if warm: time.sleep(warm)
        m = {"scenario": scenario, "pass": n, "note": note}
        m["ws0"] = self.ws(); drive("frames"); drive("cost"); m["t0"] = time.time()
        time.sleep(seconds)
        m["t1"] = time.time(); m["driver_ms"] = drive("cost"); m["ws1"] = self.ws()
        m["frames"] = drive("frames", self.dir/f"{scenario}-{n}.frames")
        m["info"] = drive("info"); m["route"] = route(self.pid) if self.pid else None; self.marks.append(m); self.save()
        if scenario.startswith(("scroll", "video", "typing")) and re.search(r"PhoneWindow \S+ \S+ \S+ \S+ vis1 occ0", m["info"]): print("COVERED: another window hides Mirror, so this does not count", flush=True)
        print(time.strftime("%H:%M:%S"), scenario, n, "frames", m["frames"], m["route"], flush=True)
        return m
    def begin(self, scenario, n, note=None):
        m = {"scenario": scenario, "pass": n, "note": note, "ws0": self.ws()}; drive("frames"); m["t0"] = time.time(); return m
    def end(self, m, **more):
        m["t1"] = time.time(); m["ws1"] = self.ws(); m["frames"] = drive("frames", self.dir/f"{m['scenario']}-{m['pass']}.frames"); m["info"] = drive("info"); m["route"] = route(self.pid) if self.pid else None; m.update(more)
        self.marks.append(m); self.save(); print(time.strftime("%H:%M:%S"), m["scenario"], m["pass"], "frames", m["frames"], more, flush=True)
    def ws(self):
        out = sh("ps", "-Ao", "pid,time,comm"); d = {}
        for l in out.splitlines():
            x = l.split(None, 2)
            if len(x) == 3 and x[2].split("/")[-1] in ("WindowServer", "adb", "coreaudiod", "bluetoothd", "kernel_task", "launchservicesd", "logd", "usernoted", "NotificationCenter"):
                s = 0.
                for p in x[1].split(":"): s = s*60+float(p)
                k = x[2].split("/")[-1]; d[k] = d.get(k, 0)+s
        return d
    def find_prompts(self):
        """Marks what was measured while macOS asked for the login password. analyse.py leaves it out."""
        since = time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(self.meta["start"]))
        seen = []
        for l in sh("/usr/bin/log", "show", "--start", since, "--style", "compact", "--predicate", 'process == "securityd" AND (eventMessage BEGINSWITH "displaying keychain prompt" OR eventMessage BEGINSWITH "user approved" OR eventMessage BEGINSWITH "user denied")', t=90).splitlines():
            try: t = time.mktime(time.strptime(l[:19], "%Y-%m-%d %H:%M:%S"))+float(l[19:23])
            except ValueError: continue
            if "displaying" in l: seen.append([t, None])
            elif seen and seen[-1][1] is None: seen[-1][1] = t
        for a, b in seen:
            for m in self.marks:
                # Without an answer in the log it may have stayed up for a minute.
                if m["t0"] < (b or a+60) and a < m["t1"]: m["prompt"] = True; print("PASSWORD PROMPT during", m["scenario"], m["pass"], "so it does not count", flush=True)
    def footprint(self, pid, tag):
        (self.dir/f"{tag}.footprint").write_text(sh("footprint", "-p", pid))
    def save(self): (self.dir/"marks.json").write_text(json.dumps({"meta": self.meta, "marks": self.marks}, indent=1))
    def __exit__(self, *e):
        self.meta["error"] = repr(e[1]) if e[1] else None
        time.sleep(1.5); self.mac.terminate()
        cable(True)
        adb("pkill -INT -f mirror-prof-sample[r]; pkill -INT -x perfetto; sleep 1")
        sh("adb", "-s", S, "pull", f"{PHONE}.txt", self.dir/"phone.txt", t=120); sh("adb", "-s", S, "pull", "/data/misc/perfetto-traces/mirror-prof.pftrace", self.dir/"rails.pftrace", t=120)
        self.find_prompts()
        self.meta["after"] = self.state(); self.meta["clock_after"] = clock_offset(); self.meta["end"] = time.time(); self.save()
        adb(f"rm -f {PHONE}.txt /data/misc/perfetto-traces/mirror-prof.pftrace /data/misc/perfetto-configs/mirror-prof.cfg")
        return False

MINE = ("com.android.settings", "com.google.android.settings.intelligence", "com.google.android.calculator", "com.google.android.apps.nbu.files", "com.google.android.deskclock", "dev.mirror.companion ", "dev.mirror.companion}")
def tasks():
    out = adb("dumpsys activity activities | grep -E '^Display #0|^  \\* Task\\{'")
    # An empty answer would make the owner's own tasks look like ours.
    if "Display #0" not in out: raise RuntimeError("the phone did not tell its tasks. Is it on the cable?")
    found = (re.search(r"#(\d+) type=standard A=\d+:(\S+)", l) for l in out.splitlines())
    return [(int(m[1]), m[2]) for m in found if m]
# What the owner had open.
THEIRS = {id for id, _ in tasks()}
def end_my_tasks():
    """Ends the test apps' tasks that were not there when this program started."""
    for id, app in tasks():
        if id not in THEIRS and any(app.startswith(p.strip(" }")) for p in MINE) and "corner" not in app: adb(f"am stack remove {id}")
