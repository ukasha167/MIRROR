#!/bin/zsh
# The whole profile, in about six hours. Needs the profiling build, the phone on the cable and wireless adb.
# Afterwards: analyse.py, then tables.py. usage: campaign.sh
cd ${0:A:h}
OUT=${0:A:h:h:h}/build/perf; mkdir -p $OUT
./build.sh && ./media.sh || exit 1
run() { echo "=== $(date +%T) $@"; python3 "$@" 2>&1; }
{
  for way in usb wifi; do
    for block in steady ui data idle connect; do run suite.py $block $way 3; done
  done
  run suite.py ab usb 3
  run suite.py soak usb 30
  run deep.py cpu usb 3 scroll,scroll_big,covered_scrolling,sending,notices
  run deep.py cpu wifi 3 scroll,sending
  run deep.py memory usb 3
  run deep.py gpu usb 3 scroll,switcher,quick_settings,recent_files,resize,idle_app
  run deep.py counters usb 3 scroll,sound,sending
  run deep.py io usb 3 scroll,sending,idle_app
  # Lock the phone for these.
  run checks.py 3
  ./media.sh remove
  echo "DONE $(date +%T)"
} | tee $OUT/campaign.log
