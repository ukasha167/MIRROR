#!/bin/zsh
# Measures the release build against the CPU and memory gates in AGENTS.md and exits with 1 when
# one is missed. Needs a phone with USB debugging. Takes about 2 minutes: the menu bar app does
# some work only once a minute, so a shorter idle run would miss it.
#   scripts/perf.sh                 everything
#   scripts/perf.sh idle            one part: idle, app (one phone app) or desk
#   scripts/perf.sh --link app desk the windows over the new link instead of adb. This replaces the
#                                   phone's pairing and deletes it at the end.
# Build first: scripts/package-macos.sh arm64 <version>
# CPU is in percent of one core, for the Mirror process alone. Leave the Mac idle meanwhile.
set -e
zmodload zsh/datetime
ROOT=${0:A:h:h}
MIRROR=$ROOT/build/release/arm64/Mirror.app/Contents/MacOS/Mirror
ADB=$ROOT/build/release/arm64/Mirror.app/Contents/Helpers/adb
LINK=()
[[ $1 == --link ]] && { LINK=(link); shift; }
PARTS=(${@:-idle app desk})
MISSED=0
PID=
SCROLL=
LOG=$(mktemp -t mirror-perf)

[[ -x $MIRROR && -x $ADB ]] || { echo "no release app: run scripts/package-macos.sh arm64 <version>"; exit 1; }
# Low Power Mode slows the cores down, so the same work takes a larger share of one.
[[ $(pmset -g | awk '/lowpowermode/ { print $2 }') != 1 ]] || { echo "turn Low Power Mode off first"; exit 1; }
SERIAL=$($ADB devices | awk '$2 == "device" && $1 !~ /[:.]/ { print $1; exit }')
[[ -n $SERIAL ]] || { echo "no phone on USB"; exit 1; }
if $ADB -s $SERIAL shell ps -A -o ARGS | grep '^app_process.*com.genymobile.scrcpy' | grep -qv video=false; then
  echo "note: another Mirror or scrcpy window is open. It takes part of the phone's encoder, so close it for figures you can compare."
fi

stop() {
  [[ -n $SCROLL ]] && kill $SCROLL 2>/dev/null
  [[ -n $PID ]] && kill $PID 2>/dev/null && { wait $PID 2>/dev/null || true; }
  PID= SCROLL=
  return 0
}
trap "stop; rm -f $LOG" EXIT
trap 'exit 130' INT TERM

seconds() { ps -o cputime= -p $PID | awk -F: '{ s = 0; for (i = 1; i <= NF; i++) s = s * 60 + $i; print s }' }

# report <what> <value> <gate> <unit>
report() {
  local verdict=ok
  (( $2 > $3 )) && { verdict=MISSED; MISSED=1; }
  printf '%-38s %7.2f %-3s gate %5.1f  %s\n' $1 $2 $4 $3 $verdict
}

# cpu <what> <seconds> <gate>
cpu() {
  local cpu0=$(seconds) t0=$EPOCHREALTIME
  sleep $2
  kill -0 $PID 2>/dev/null || { echo "$1: the program ended early"; exit 1; }
  report $1 $(( ($(seconds) - cpu0) * 100 / (EPOCHREALTIME - t0) )) $3 %
}

memory() {
  local mb=$(footprint -p $PID -f bytes | awk '/phys_footprint:/ { print $2 / 1048576; exit }')
  report $1 $mb $2 MB
}

displays() { $ADB -s $SERIAL shell dumpsys display | grep -oE 'displayId [0-9]+' | awk '{ print $2 }' | sort -u }

# window <name> <gate while scrolling> <mirror-window arguments>
window() {
  local before=$(displays) name=$1 gate=$2 id
  shift 2
  MIRROR_COUNT_FRAMES=1 $BIN/mirror-window $LINK $@ 2>$LOG &
  PID=$!
  # Over the link it pairs and installs the helper first.
  [[ -n $LINK ]] && sleep 6
  sleep 6
  id=$(comm -13 <(echo $before) <(displays) | tail -1)
  [[ -n $id ]] || { echo "$name: no display on the phone"; exit 1; }
  $ADB -s $SERIAL shell am start --display $id -a android.settings.SETTINGS >/dev/null 2>&1
  sleep 4
  cpu "$name, still picture" 12 0.5
  # The loop runs on the phone, so starting adb does not slow the scrolling down.
  # It stops when another app, such as a call, comes to the front (FrontApp.swift has the same loop).
  $ADB -s $SERIAL shell "front() { case \"\$(dumpsys activity activities | sed -n '/^Display #$id /,/^Display #/p' |
      grep topResumedActivity= | head -n 1)\" in *' com.android.settings/'*) return 0;; esac; return 1; }
    while front; do input -d $id swipe 500 900 500 300 180; input -d $id swipe 500 300 500 900 180; done" >/dev/null 2>&1 &
  SCROLL=$!
  sleep 2
  local lines=$(wc -l < $LOG)
  cpu "$name, scrolling" 12 $gate
  kill -0 $SCROLL 2>/dev/null || { echo "$name: another app came to the front, so the scrolling stopped. The figure above does not count."; exit 1; }
  # The gate is for 60 frames a second. Fewer frames cost less, so read the two together.
  tail -n +$((lines + 1)) $LOG | awk '$1 == "frames" { if (!t) { t = $2; n = $3 } u = $2; m = $3 }
    END { if (u > t) printf "%-38s %7.1f fps\n", "'$name', frames drawn", (m - n) / (u - t) }'
  memory "$name, memory" 50
  stop
}

for part in $PARTS; do
  case $part in
    idle)
      # The link is off here, so this never asks for the keychain.
      # No PATH to Homebrew: the app has to live on the adb it carries.
      env -i HOME=$HOME USER=$USER TMPDIR=$TMPDIR PATH=/usr/bin:/bin $MIRROR -MirrorLink.enabled NO >/dev/null 2>&1 &
      PID=$!
      sleep 8
      cpu "menu bar only" 60 0.1
      memory "menu bar only, memory" 25
      stop ;;
    app|desk)
      if [[ -z $BIN ]]; then
        build=(swift build -c release --arch arm64 --product mirror-window --package-path $ROOT/macos
               --scratch-path $ROOT/build/swift-arm64 -Xswiftc -enforce-exclusivity=unchecked)
        $build >/dev/null
        BIN=$($build --show-bin-path)
      fi
      [[ $part == app ]] && window "one app" 6 app com.android.settings || window "desk" 4 desk ;;
    *) echo "unknown part: $part"; exit 1 ;;
  esac
done
exit $MISSED
