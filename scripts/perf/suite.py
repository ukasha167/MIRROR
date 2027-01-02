"""Counter runs. usage: suite.py <block> <usb|wifi> [passes]"""
import sys, random
import mir
from mir import *
block, way = sys.argv[1], sys.argv[2]; passes = int(sys.argv[3]) if len(sys.argv) > 3 else 3
SETTINGS = "am start -f 0x10008000 --display %d -a android.settings.SETTINGS"
HOMEKEY = ("menu", "Phone", "Home")
FILES = "com.google.android.apps.nbu.files/.gateway.preview."
MEDIA = "/sdcard/Download/mirror-prof"

def ids(name): return [l for l in adb(f"content query --uri content://media/external/{name}/media --projection _id:_data").splitlines() if "mirror-prof" in l]
def uri(kind):
    for l in ids(kind):
        m = re.search(r"_id=(\d+)", l)
        if m: return f"content://media/external/{kind}/media/{m[1]}"
def open_settings(d):
    adb(SETTINGS % d); time.sleep(1.5)
    if "com.android.settings" not in front(d): raise RuntimeError("front is "+front(d))
def open_media(d, kind, view): adb(f"am start --display {d} -a android.intent.action.VIEW -d {uri(kind)} -t {kind}/mp4 -n {FILES}{view} --grant-read-uri-permission"); time.sleep(2)
def guard(d, name):
    f = front(d)
    if name not in f: raise RuntimeError(f"{name} is not in front: {f}")
def fresh(d): must(*HOMEKEY); time.sleep(1.2)

def start(run, args=()):
    m = Mirror(args, run.dir/"mirror.log"); run.pid = m.pid; d = wait_display(); time.sleep(4); must("front")
    r = route(m.pid); 
    if way not in r: raise RuntimeError(f"wanted {way}, got {r}")
    return m, d

def steady():
    L, M = 20, 15
    def idle_home(r, d, n): fresh(d); r.window("idle_home", n, L, 3)
    def idle_app(r, d, n): open_settings(d); r.window("idle_app", n, L, 3)
    def scroll(r, d, n, name="scroll_phone"):
        open_settings(d); must("scroll", 14, 12, 3); r.window(name, n, M, 2); drive("stop"); guard(d, "settings")
    def scroll_slow(r, d, n): open_settings(d); must("scroll", 3, 40, 3); r.window("scroll_slow", n, M, 2); drive("stop")
    def big(r, d, n):
        open_settings(d); must("size", 1180, 800); time.sleep(3); r.window("idle_big", n, 10); scroll(r, d, n, "scroll_big"); drive("menu", "View", "Phone's Shape"); time.sleep(2)
    def full(r, d, n):
        open_settings(d); must("menu", "View", "Enter or Leave Full Screen"); time.sleep(4); scroll(r, d, n, "scroll_full"); drive("menu", "View", "Enter or Leave Full Screen"); time.sleep(4)
    def video(r, d, n):
        open_media(d, "video", "PreviewActivity"); r.window("video_30fps_sound", n, M, 3); guard(d, "nbu.files"); adb("input keyevent 86"); fresh(d)
    def sound(r, d, n):
        open_media(d, "audio", "AudioPreviewActivity"); r.window("sound_only", n, M, 4); adb("input keyevent 86"); fresh(d)
    def mini(r, d, n): open_settings(d); must("mini"); r.window("minimized", n, L, 4); must("demini"); time.sleep(2); must("front")
    def covered(r, d, n): open_settings(d); must("cover"); r.window("covered", n, L, 3); must("uncover")
    def covered_moving(r, d, n): open_settings(d); must("cover"); must("scroll", 14, 12, 3); r.window("covered_scrolling", n, M, 2); drive("stop"); must("uncover")
    def typing(r, d, n):
        adb(f"am start --display {d} -a android.settings.APP_SEARCH_SETTINGS"); time.sleep(2.5); note = front(d); must("type", "wireless network display battery storage sound apps "*3, 100); r.window("typing_10_per_s", n, 12, .5, note); time.sleep(2)
        r.window("idle_cursor", n, 10, 1); drive("menu", "Phone", "Back"); time.sleep(.5); fresh(d)
    def hover(r, d, n):
        open_settings(d); m = r.begin("pointer_moves", n); t = time.time()
        while time.time()-t < 10: x = (time.time()-t)*.7 % 1; drive("hover", f"{.1+.8*x:.3f}", ".5"); time.sleep(1/70)
        r.end(m)
    def background(r, d, n): open_settings(d); subprocess.run(["open", "-a", "Finder"]); r.window("not_in_front", n, L, 2); must("front")
    jobs = [idle_home, idle_app, scroll, scroll_slow, big, full, video, sound, mini, covered, covered_moving, typing, hover, background]
    only = sys.argv[4].split(",") if len(sys.argv) > 4 else None
    for n in range(1, passes+1):
        with Run(f"steady{os.environ.get("RUN_TAG", "")}-{way}-{n}", 900) as r:
            if way == "wifi": cable(False)
            m, d = start(r); order = [j for j in jobs if not only or j.__name__ in only]; random.Random(n).shuffle(order)
            try:
                for j in order:
                    for attempt in (1, 2):
                        try: d = virtual_display() or d; j(r, d, n); break
                        except Exception as e:
                            print("PROBLEM", j.__name__, n, repr(e), flush=True); drive("stop"); drive("uncover"); drive("demini"); drive("front"); r.meta.setdefault("problems", []).append([j.__name__, repr(e)]); time.sleep(3)
                    drive("stop")
                r.footprint(m.pid, "end")
            finally: m.quit()

def idle():
    """Window closed, and no phone."""
    for n in range(1, passes+1):
        with Run(f"idle-{way}-{n}", 600) as r:
            if way == "wifi": cable(False)
            m, d = start(r); must("close"); time.sleep(8); r.footprint(m.pid, f"closed-{n}"); r.window("window_closed", n, 75); m.quit(); time.sleep(3)
            if way == "usb":
                m = Mirror(["-MirrorLink.enabled", "NO"], r.dir/"mirror.log"); r.pid = m.pid; time.sleep(6); must("front"); r.window("no_phone_screen", n, 30)
                must("mini"); r.window("no_phone_minimized", n, 20, 3); must("demini"); time.sleep(1); must("close"); r.window("no_phone_closed", n, 30, 3); m.quit()

def ui():
    """Each action five times, 1.4 s apart, in the real window."""
    acts = {"switcher": [("menu","Phone","App Switcher"),("menu","Phone","Home")], "quick_settings": [("menu","Phone","Quick Settings"),("menu","Phone","Quick Settings")],
            "search_list": [("menu","Phone","Search"),("menu","Phone","Home")], "recent_files": [("menu","Phone","Recent Files"),("menu","Phone","Recent Files")],
            "resize": [("size",600,800,"a"),("size",353,781,"a")], "larger_smaller": [("menu","View","Smaller"),("menu","View","Larger")], "full_screen": [("menu","View","Enter or Leave Full Screen")]*2,
            "settings_window": None, "app_open_home": None, "back": None, "minimize_restore": [("mini",),("demini",)]}
    for n in range(1, passes+1):
        with Run(f"ui-{way}-{n}", 600) as r:
            if way == "wifi": cable(False)
            m, d = start(r); names = list(acts); random.Random(n).shuffle(names)
            try:
                for a in names:
                    try:
                        gap = 2.6 if a in ("full_screen", "minimize_restore") else 1.4; d = virtual_display() or d
                        open_settings(d) if a not in ("search_list", "app_open_home") else fresh(d)
                        x = r.begin("ui_"+a, n); errs = []
                        for i in range(5):
                            if a == "app_open_home": adb(f"am start --display {d} -n com.google.android.calculator/com.android.calculator2.Calculator"); time.sleep(gap); errs.append(drive(*HOMEKEY)); time.sleep(gap)
                            elif a == "back": adb(SETTINGS % d); time.sleep(.3); errs.append(drive("click", .5, .47)); time.sleep(gap); errs.append(drive("menu","Phone","Back")); time.sleep(gap)
                            elif a == "settings_window": errs.append(drive("menu","Mirror","Settings...")); time.sleep(gap); errs.append(drive("closesettings")); time.sleep(gap)
                            else:
                                for c in acts[a]: errs.append(drive(*c)); time.sleep(gap)
                        r.end(x, cycles=5, errors=[e for e in errs if e.startswith("ERR")])
                    except Exception as e: print("PROBLEM", a, n, repr(e), flush=True); r.meta.setdefault("problems", []).append([a, repr(e)])
                    drive("menu","Phone","Home"); drive("menu","View","Phone's Shape"); time.sleep(2)
                r.footprint(m.pid, "end")
            finally: m.quit()

def connect():
    for n in range(1, passes+1):
        with Run(f"connect-{way}-{n}", 420) as r:
            if way == "wifi": cable(False)
            for i in range(3):
                x = r.begin("launch_to_settled", (n-1)*3+i+1); r.pid = None
                m = Mirror((), r.dir/"mirror.log"); r.pid = m.pid; t0 = m.started; wait_display(); time.sleep(8 if i else 12); log = link_log(t0); r.end(x, started=t0, log=log)
                time.sleep(2)
                for k in range(3):
                    must("close"); time.sleep(3); x = r.begin("window_reopened", (n-1)*9+i*3+k+1); t = time.time(); drive("menu","Window","Show Phone"); time.sleep(5); r.end(x, started=t, log=link_log(t))
                if i == 2 and way == "usb":
                    must("front")
                    for k in range(2):
                        d = virtual_display(); open_settings(d); must("scroll",14,12,3); x = r.begin("usb_to_wifi", (n-1)*2+k+1); t = time.time(); cable(False); time.sleep(10); r.end(x, started=t, log=link_log(t))
                        x = r.begin("wifi_to_usb", (n-1)*2+k+1); t = time.time(); cable(True); time.sleep(10); r.end(x, started=t, log=link_log(t)); drive("stop")
                m.quit(); time.sleep(4)

def data():
    """Files, clipboard and notifications. Everything is named mirror-prof and removed again."""
    big, small = OUT/"media/mirror-prof-big.bin", OUT/"media/mirror-prof-small"
    if not big.exists(): big.write_bytes(os.urandom(1<<20)*300 if way == "usb" else os.urandom(1<<20)*300)
    if not small.exists():
        small.mkdir(); [(small/f"f{i:03}.bin").write_bytes(os.urandom(40_000)) for i in range(300)]
    size = lambda: adb("stat -c %s /sdcard/Download/mirror-prof-big.bin 2>/dev/null").strip()
    count = lambda: adb("ls /sdcard/Download/mirror-prof-small 2>/dev/null | wc -l").strip()
    wipe = lambda: adb("rm -rf /sdcard/Download/mirror-prof-big.bin /sdcard/Download/mirror-prof-small")
    def until(check, want, limit):
        end = time.time()+limit
        while time.time() < end:
            if check() == want: return True
            time.sleep(.4)
        return False
    for n in range(1, passes+1):
        with Run(f"data-{way}-{n}", 900) as r:
            if way == "wifi": cable(False)
            m, d = start(r)
            try:
                fresh(d); wipe()
                x = r.begin("send_300MB", n); a = drive("drop", big); ok = until(size, str(300<<20), 200); r.end(x, bytes=300<<20, done=ok, answer=a); time.sleep(4); wipe(); time.sleep(3)
                x = r.begin("adb_push_300MB", n); sh("adb", "-s", dev(), "push", big, "/sdcard/Download/mirror-prof-big.bin", t=300); r.end(x, bytes=300<<20); wipe(); time.sleep(3)
                x = r.begin("send_300_files", n); a = drive("drop", small); ok = until(count, "300", 120); time.sleep(.5); r.end(x, bytes=12_000_000, done=ok, answer=a); wipe(); time.sleep(3)
                open_settings(d); must("scroll", 14, 12, 3); x = r.begin("scroll_while_sending", n); a = drive("drop", big); ok = until(size, str(300<<20), 200); r.end(x, bytes=300<<20, done=ok, answer=a); drive("stop"); time.sleep(3); wipe(); fresh(d); time.sleep(3)
                old = subprocess.run(["pbpaste"], capture_output=True).stdout
                x = r.begin("mac_copies_text", n)
                for i in range(10): subprocess.run(["pbcopy"], input=f"mirror-prof {n} {i}".encode()); time.sleep(1)
                r.end(x, events=10)
                x = r.begin("mac_copies_200KB", n)
                for i in range(5): subprocess.run(["pbcopy"], input=(f"{i} "+"mirror profile "*14000).encode()); time.sleep(2)
                r.end(x, events=5); subprocess.run(["pbcopy"], input=old)
                x = r.begin("phone_notifications", n)
                for i in range(10): adb(f"cmd notification post -t 'Mirror profile' mirrorprof{i} 'Test {n}.{i}'"); time.sleep(1)
                r.end(x, events=10)
                r.window("idle_after_all", n, 15, 5); r.footprint(m.pid, "end")
            except Exception as e: print("PROBLEM", n, repr(e), flush=True); r.meta.setdefault("problems", []).append(repr(e))
            finally: drive("stop"); wipe(); m.quit()

def grow():
    A = {"scroll": None, "switcher": [("menu","Phone","App Switcher"),("menu","Phone","Home")], "quick_settings": [("menu","Phone","Quick Settings")]*2, "search_list": [("menu","Phone","Search"),("menu","Phone","Home")],
         "recent_files": [("menu","Phone","Recent Files")]*2, "resize": [("size",600,800,"a"),("size",353,781,"a")], "full_screen": [("menu","View","Enter or Leave Full Screen")]*2, "open_home": "app"}
    for n in range(1, passes+1):
        with Run(f"grow-{way}-{n}", 1500) as r:
            for a, c in A.items():
                m, d = start(r); fresh(d); time.sleep(3); r.footprint(m.pid, f"{a}-{n}-before"); x = r.begin("grow_"+a, n)
                for i in range(12):
                    if c is None: open_settings(d) if i == 0 else None; drive("scroll", 14, 12, 3); time.sleep(2.5)
                    elif c == "app": open_settings(d); drive("menu","Phone","Home"); time.sleep(1.2)
                    else:
                        for k in c: drive(*k); time.sleep(2.3 if a == "full_screen" else 1.1)
                drive("stop"); fresh(d); time.sleep(4); r.footprint(m.pid, f"{a}-{n}-after"); r.end(x, cycles=12)
                if n == 1: (r.dir/f"{a}.heap").write_text(sh("heap", "-s", m.pid, t=60)); (r.dir/f"{a}.regions").write_text(sh("vmmap", m.pid, t=60))
                m.quit(); time.sleep(2)

def ab():
    """The same work with and without one part of the window, in the same process, one after the other."""
    for n in range(1, passes+1):
        with Run(f"ab-{way}-{n}", 700) as r:
            if way == "wifi": cable(False)
            m, d = start(r); open_media(d, "audio", "AudioPreviewActivity"); time.sleep(3)
            r.window("ab_sound_as_is", n, 12); r.meta["removed"] = must("remove", "QuickSettingsHostView"); r.window("ab_sound_no_quick_settings", n, 12, 2)
            adb("input keyevent 86"); m.quit(); time.sleep(2)
            m = Mirror(["-Continuity.nowPlaying", "NO"], r.dir/"mirror.log"); r.pid = m.pid; d = wait_display(); time.sleep(4); must("front"); open_media(d, "audio", "AudioPreviewActivity"); r.window("ab_sound_now_playing_off", n, 12, 3); adb("input keyevent 86"); m.quit(); time.sleep(2)
            m, d = start(r); big = OUT/"media/mirror-prof-big.bin"; wipe = lambda: adb("rm -f /sdcard/Download/mirror-prof-big*"); fresh(d)
            for name, prep in (("as_is", None), ("no_dock_tile", ("badge", "off")), ("no_dock_no_toolbar_ring", ("remove", "TransferButton"))):
                if prep: print(must(*prep))
                wipe(); time.sleep(2); drive("drop", big); r.window("ab_send_"+name, n, 7, .7); time.sleep(6)
            wipe(); m.quit(); time.sleep(2)
            m = Mirror(["-Clipboard.sync", "NO", "-Continuity.notifications", "NO", "-Continuity.liveUpdates", "NO", "-Continuity.nowPlaying", "NO", "-showsStatusItem", "NO"], r.dir/"mirror.log"); r.pid = m.pid; d = wait_display(); time.sleep(4); must("front"); open_settings(d)
            r.window("ab_idle_extras_off", n, 20, 3); must("close"); r.window("ab_closed_extras_off", n, 40, 6); r.footprint(m.pid, "extras-off-closed"); m.quit()

def soak():
    """Ten minutes of use again and again, for memory that grows."""
    minutes = int(sys.argv[3]); passes_ = 1
    with Run(f"soak{os.environ.get('RUN_TAG', '')}-{way}", minutes*60+200) as r:
        if way == "wifi": cable(False)
        m, d = start(r); i = 0; r.footprint(m.pid, "soak-000"); t = time.time(); rng = random.Random(7)
        try:
            while time.time()-t < minutes*60:
                i += 1; x = r.begin("soak_round", i)
                try:
                    d = virtual_display() or d; open_settings(d); must("scroll", 14, 12, 3); time.sleep(25); drive("stop")
                    for c in (("menu","Phone","App Switcher"),("menu","Phone","Home"),("menu","Phone","Quick Settings"),("menu","Phone","Quick Settings"),("menu","Phone","Search"),("menu","Phone","Home"),("menu","Phone","Recent Files"),("menu","Phone","Recent Files")): drive(*c); time.sleep(1.2)
                    if i % 3 == 0: must("size", 1100, 800); time.sleep(4); drive("menu","View","Phone's Shape"); time.sleep(2)
                    if i % 4 == 0 and "keep" not in sys.argv: must("close"); time.sleep(4); drive("menu","Window","Show Phone"); time.sleep(6)
                    fresh(d); time.sleep(8)
                except Exception as e: print("PROBLEM", i, repr(e), flush=True); time.sleep(4); drive("front")
                r.end(x); 
                if i % 5 == 0: r.footprint(m.pid, f"soak-{i:03}")
            (r.dir/"heap-end.txt").write_text(sh("heap", "-s", m.pid, t=120))
        finally: m.quit()

if __name__ == "__main__":
    vol = sh("osascript", "-e", "output muted of (get volume settings)").strip()
    sh("osascript", "-e", "set volume with output muted")
    try: {"steady": steady, "idle": idle, "ui": ui, "connect": connect, "data": data, "soak": soak, "ab": ab, "grow": grow}[block]()
    finally:
        cable(True); adb("input keyevent 86")
        # Android moved them to the phone's own screen when Mirror's display closed.
        end_my_tasks()
        if vol != "true": sh("osascript", "-e", "set volume without output muted")
    print("DONE", block, way, flush=True)
