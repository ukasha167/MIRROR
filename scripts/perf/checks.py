"""The project's own checks on the locked phone, with the counters running beside them. usage: checks.py [passes]"""
import sys, mir
from mir import *
from pathlib import Path
from place import REPO
DESK = APP/"bin/mirror-desk"
passes = int(sys.argv[1]) if len(sys.argv) > 1 else 3
CHECKS = [("frames_usb", ["frames-check", "60", "60"]), ("frames_wifi", ["frames-check", "wifi", "60", "60"]), ("latency_usb", ["latency-check", "link"]), ("latency_wifi", ["latency-check", "link", "wifi"]),
          ("files_usb", ["files-check"]), ("files_wifi", ["files-check", "wifi"]), ("share", ["share-check"]), ("notices", ["notice-check"]), ("launch", ["launch-check"]), ("switcher", ["switcher-check"]),
          ("fling_usb", ["fling-check"]), ("turn", ["turn-check"]), ("resize", ["resize-check"]), ("back", ["back-check"]), ("link", ["link-check"])]
only = sys.argv[2].split(",") if len(sys.argv) > 2 else None
for n in range(1, passes+1):
    with Run(f"checks{os.environ.get('RUN_TAG', '')}-{n}", 2400) as r:
        for name, args in CHECKS:
            if only and name not in only: continue
            env = dict(os.environ, MIRROR_HELPER=str(APP/"Mirror.app/Contents/Resources/mirror-helper.jar"), MIRROR_SCRCPY_SERVER=str(APP/"Mirror.app/Contents/Resources/scrcpy-server-v5.2"), MIRROR_FRAMES_FILE=str(r.dir/f"{name}.times"))
            end_my_tasks(); time.sleep(1); x = r.begin("check_"+name, n)
            try: p = subprocess.run([DESK, *args], env=env, cwd=REPO, capture_output=True, text=True, timeout=420); out = (p.stdout+p.stderr).strip(); code = p.returncode
            except subprocess.TimeoutExpired as e: out, code = "TIMEOUT "+str(e.stdout)[-300:], -1
            (r.dir/f"{name}.log").write_text(out); r.end(x, code=code, last=out.splitlines()[-1][:260] if out else "")
            time.sleep(3)
print("DONE checks", flush=True)
