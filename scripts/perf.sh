#!/bin/zsh
# Measures the release build against the CPU and memory gates in AGENTS.md and exits with 1 when
# one is missed. Needs a phone with USB debugging. Takes about 2 minutes: the menu bar app does
# some work only once a minute, so a shorter idle run would miss it.
#   scripts/perf.sh                 everything
#   scripts/perf.sh idle            one part: idle, app (one phone app) or desk
#   scripts/perf.sh --link app desk the windows over the new link instead of adb. This replaces the
#                                   phone's pairing and deletes it at the end.
# It refuses while Settings is open on the phone, because it would scroll in what is open there. It ends
# the Settings it started itself.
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
APP=com.android.settings
# The display that Settings runs on, and the number of its task.
SHOWN=
TASK=
LOG=$(mktemp -t mirror-perf)

[[ -x $MIRROR && -x $ADB ]] || { echo "no release app: run scripts/package-macos.sh arm64 <version>"; exit 1; }
# Low Power Mode slows the cores down, so the same work takes a larger share of one.
[[ $(pmset -g | awk '/lowpowermode/ { print $2 }') != 1 ]] || { echo "turn Low Power Mode off first"; exit 1; }
SERIAL=$($ADB devices | awk '$2 == "device" && $1 !~ /[:.]/ { print $1; exit }')
[[ -n $SERIAL ]] || { echo "no phone on USB"; exit 1; }
if $ADB -s $SERIAL shell ps -A -o ARGS | grep '^app_process.*com.genymobile.scrcpy' | grep -qv video=false; then
  echo "note: another Mirror or scrcpy window is open. It takes part of the phone's encoder, so close it for figures you can compare."
fi

activities() { $ADB -s $SERIAL shell dumpsys activity activities }

# front <display>, with the activities as input: succeeds when $APP is in front there. Mirror's own
# corner for drags lies above every app and does not count.
front() {
  sed -n "/^Display #$1 /,/^Display #/p" | grep topResumedActivity= | grep -v ' dev.mirror.companion/.share.CornerActivity ' | head -n 1 | grep -q " $APP/"
}

# tasks <display>, with the activities as input: the numbers of $APP's tasks there, front first.
tasks() {
  awk -v display="Display #$1 " -v app=" $APP/" '
    /^Display #/ { on = index($0, display) == 1; task = "" }
    on && /^  \* Task\{/ { task = substr($3, 2) }
    on && task != "" && /ActivityRecord\{/ && index($0, app) { print task; task = "" }'
}

# Android would bring a Settings that is open to the new display. DeskTasks.holds has the same rules.
refuse_open_app() {
  local list=$(activities)
  print -r -- $list | grep -q '^Display #0 ' || { echo "cannot read which apps are open on the phone"; exit 1; }
  if print -r -- $list | awk -v affinity=":$APP " -v app=" $APP/" '
      /^ *\* Task\{/ { inside = 1; if (match($0, / A=[0-9]+:/) && index(substr($0, RSTART + RLENGTH - 1), affinity) == 1) found = 1; next }
      /^ ? ?[^ ]/ { inside = 0 }
      inside && /ActivityRecord\{/ && index($0, app) { found = 1 }
      END { exit !found }'; then
    echo "$APP is open on the phone, and this script would take it over. Close that app on the phone (swipe it away in Recents), then run this again."
    exit 1
  fi
}

# Ends the Settings of this script, by its number. When its display closed already, Android moved it to the
# phone's own one, and it stays only if the phone shows it now: someone may use it.
end_app() {
  [[ -n $SHOWN ]] || return 0
  local list=$(activities) task
  if print -r -- $list | grep -q "^Display #$SHOWN "; then
    TASK=$(print -r -- $list | tasks $SHOWN)
  elif print -r -- $list | front 0 || ! print -r -- $list | tasks 0 | grep -qx "$TASK"; then
    TASK=
  fi
  for task in ${=TASK}; do $ADB -s $SERIAL shell am stack remove $task >/dev/null 2>&1 || true; done
  SHOWN= TASK=
}

stop() {
  # The scrolling may have ended by itself. Under set -e a failed kill would leave out the rest.
  [[ -n $SCROLL ]] && { kill $SCROLL 2>/dev/null || true; }
  end_app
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

# Waits until the window has loaded its icons and lists: two seconds in a row under 1.5%, or 15 s.
settle() {
  local quiet=0 before now
  before=$(seconds)
  for _ in {1..15}; do
    sleep 1
    now=$(seconds)
    if (( now - before < 0.015 )); then (( quiet += 1 )); else quiet=0; fi
    before=$now
    (( quiet >= 2 )) && break
  done
  return 0
}

memory() {
  local mb=$(footprint -p $PID -f bytes | awk '/phys_footprint:/ { print $2 / 1048576; exit }')
  report $1 $mb $2 MB
}

displays() { $ADB -s $SERIAL shell dumpsys display | grep -oE 'displayId [0-9]+' | awk '{ print $2 }' | sort -u }

# window <name> <gate while scrolling> <mirror-window arguments>
window() {
  local before name=$1 gate=$2 id
  shift 2
  refuse_open_app
  before=$(displays)
  MIRROR_COUNT_FRAMES=1 $BIN/mirror-window $LINK $@ 2>$LOG &
  PID=$!
  # Over the link it pairs and installs the helper first. Up to about 20 s.
  for _ in {1..60}; do
    id=$(comm -13 <(echo $before) <(displays) | tail -1)
    [[ -n $id ]] && break
    kill -0 $PID 2>/dev/null || break
    sleep 0.25
  done
  [[ -n $id ]] || { echo "$name: no display on the phone"; exit 1; }
  SHOWN=$id
  # A window of Settings has it there already. In the desk window, someone may have opened it meanwhile.
  [[ -n $(activities | tasks $id) ]] || refuse_open_app
  $ADB -s $SERIAL shell am start --display $id -a android.settings.SETTINGS >/dev/null 2>&1
  sleep 4
  TASK=$(activities | tasks $id | head -n 1)
  settle
  cpu "$name, still picture" 12 0.5
  # The loop runs on the phone, so starting adb does not slow the scrolling down.
  # It looks before each swipe and stops when another app, such as a call, comes to the front
  # (FrontApp.swift has the same look). The first swipe goes down: up answers a call on many phones.
  $ADB -s $SERIAL shell "front() { case \"\$(dumpsys activity activities | sed -n '/^Display #$id /,/^Display #/p' |
      grep topResumedActivity= | grep -v ' dev.mirror.companion/.share.CornerActivity ' | head -n 1)\" in *' $APP/'*) return 0;; esac; return 1; }
    while front; do input -d $id swipe 500 300 500 900 180; front || break; input -d $id swipe 500 900 500 300 180; done" >/dev/null 2>&1 &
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

# Before anything starts, on the Mac or on the phone.
if (( ${PARTS[(I)app|desk]} )); then refuse_open_app; fi

for part in $PARTS; do
  case $part in
    idle)
      # The link is off here, so this never asks for the keychain.
      # No PATH to Homebrew: the app has to live on the adb it carries.
      env -i HOME=$HOME USER=$USER TMPDIR=$TMPDIR PATH=/usr/bin:/bin $MIRROR -MirrorLink.enabled NO >/dev/null 2>&1 &
      PID=$!
      sleep 8
      cpu "window without a phone" 60 0.1
      memory "window without a phone, memory" 25
      stop ;;
    app|desk)
      if [[ -z $BIN ]]; then
        build=(swift build -c release --arch arm64 --product mirror-window --package-path $ROOT/macos
               --scratch-path $ROOT/build/swift-arm64 -Xswiftc -enforce-exclusivity=unchecked)
        $build >/dev/null
        BIN=$($build --show-bin-path)
      fi
      [[ $part == app ]] && window "one app" 6 app $APP || window "desk" 4 desk ;;
    *) echo "unknown part: $part"; exit 1 ;;
  esac
done
exit $MISSED
