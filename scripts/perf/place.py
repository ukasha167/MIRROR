"""Where the measuring tools find things. Results go to build/perf, which git ignores."""
import os, subprocess
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
OUT = REPO / "build/perf"
#: The profiling build: Mirror.app, and bin/mirror-desk beside it.
APP = Path(os.environ.get("MIRROR_PERF_APP", REPO / "build/profile"))


def phone():
    """The serial of the phone on the cable, or what MIRROR_SERIAL names. Empty without one."""
    if "MIRROR_SERIAL" in os.environ:
        return os.environ["MIRROR_SERIAL"]
    listed = subprocess.run(["adb", "devices"], capture_output=True, text=True).stdout
    for line in listed.splitlines()[1:]:
        name, _, state = line.partition("\t")
        # Wireless adb has an address or a service name there.
        if state in ("device", "detached") and not any(c in name for c in ":."):
            return name
    return ""
