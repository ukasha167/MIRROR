#!/usr/bin/env bash
# Checks the helper on a real phone: pairing, sessions, resume, silence, stop, and that nothing
# is left. Takes about 2 minutes: 70 s of that is the time the helper keeps the display of a silent Mac. Opens virtual displays only and leaves the phone locked.
# Refuses while one of its apps, Calculator and Settings, is open on the phone: it would take it over.
#
# Usage:
#   helper/test/phone/check.sh          everything, over USB
#   helper/test/phone/check.sh media    only bit rate, key frames, pauses and CPU, in Settings (90 s)
#   helper/test/phone/check.sh time     only the start times: 10 runs over USB, 10 over Wi-Fi
#
# SERIAL picks the phone, otherwise the first one on USB. APP names another app than Calculator.
# Needs ffmpeg. Build first: scripts/build-scrcpy-server.sh and scripts/build-helper.sh.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
DIR=/data/local/tmp/mirror-helper
WHAT="${1:-check}"

if ! javac -version >/dev/null 2>&1; then
    export PATH="/opt/homebrew/opt/openjdk@25/bin:$PATH"
fi
# A serial with a dot, colon or underscore is a network address.
export SERIAL="${SERIAL:-$(adb devices | awk 'NR > 1 && $2 == "device" && $1 !~ /[.:_]/ { print $1; exit }')}"
[[ -n "$SERIAL" ]] || { echo "error: no phone on USB" >&2; exit 1; }

phone() { adb -s "$SERIAL" shell "$@"; }
helper() { phone "CLASSPATH=$DIR/helper.jar app_process / dev.mirror.helper.Main $1"; }
field() { sed -E "s/.*\"$1\":\"?([^\",}]*).*/\1/"; }
fail() { echo "FAILED: $1" >&2; exit 1; }
# The helper itself and the servers only it starts.
processes() { phone 'ps -A -o ARGS' | grep '^app_process' | grep -cE 'dev\.mirror\.helper|cleanup=false client_timeout=10( |$)' || true; }

if phone "[ -e $DIR ]"; then fail "$DIR exists: a helper is installed. Remove it first."; fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
# Where OwnApps.java writes down the apps that the checks open.
export TASKS="$WORK/tasks"
FORWARD=""
finish() {
    # First, while their display is there: Android moves the apps of a closing one to the phone's own.
    client end || true
    [[ -z "$FORWARD" ]] || adb -s "$SERIAL" forward --remove "tcp:$FORWARD" || true
    helper stop >/dev/null || true
    phone "rm -rf $DIR" || true
    rm -rf "$WORK"
}
# shellcheck disable=SC2046
javac --release 11 -d "$WORK/classes" $(grep -L 'import android\.' "$ROOT"/helper/src/dev/mirror/helper/*.java |
    grep -v -e /Commands.java -e /Main.java -e /ScrcpyStarter.java) "$ROOT"/protocol/java/dev/mirror/link/*.java \
    "$ROOT"/helper/test/dev/mirror/helper/*.java "$ROOT"/helper/test/phone/dev/mirror/helper/*.java
client() { java -cp "$WORK/classes" dev.mirror.helper.PhoneCheck "$@"; }

APPS=("${APP:-com.google.android.calculator}" com.android.settings)
[[ "$WHAT" != media ]] || APPS=(com.android.settings)
[[ "$WHAT" != time ]] || APPS=("${APPS[0]}")
client closed "${APPS[@]}"
# From here on something changes on the phone.
trap finish EXIT

client make-key "$WORK"
displays() { phone "dumpsys display | grep -oE 'mDisplayId=[0-9]+' | sort -u" | tr -d '\r'; }
BEFORE="$(displays)"
adb -s "$SERIAL" push "$ROOT/build/mirror-helper.jar" "$DIR/helper.jar" >/dev/null
adb -s "$SERIAL" push "$ROOT"/build/scrcpy-server-v5.2 "$DIR/scrcpy-server" >/dev/null
UNPAIRED="$(helper start || true)"
[[ "$UNPAIRED" == *"No Mac is paired"* ]] || fail "start without a paired Mac: $UNPAIRED"
adb -s "$SERIAL" push "$WORK/mac.crt" "$DIR/mac.crt" >/dev/null
STARTED="$(helper start)"
[[ "$(field running <<<"$STARTED")" == true ]] || fail "$STARTED"
echo "ok: refused to start without a paired Mac, started with one"
PORT="$(field port <<<"$STARTED")"
CERTIFICATE="$(field certificate <<<"$STARTED")"
FORWARD="$(adb -s "$SERIAL" forward tcp:0 "tcp:$PORT")"

if [[ "$WHAT" == time ]]; then
    echo "USB:"
    client time "$WORK" 127.0.0.1 "$FORWARD" "$CERTIFICATE"
    ADDRESS="$(phone "ip -4 -o addr show wlan0" | awk '{ sub("/.*", "", $4); print $4; exit }')"
    echo "Wi-Fi, without adb:"
    client time "$WORK" "$ADDRESS" "$PORT" "$CERTIFICATE"
    exit 0
fi

if [[ "$WHAT" == media ]]; then
    client media "$WORK" 127.0.0.1 "$FORWARD" "$CERTIFICATE"
    exit 0
fi

[[ "$(helper start | field started)" == false ]] || fail "a second start must find the first"
[[ "$(helper status | field pid)" == "$(field pid <<<"$STARTED")" ]] || fail "status names another process"
client check "$WORK" 127.0.0.1 "$FORWARD" "$CERTIFICATE"
[[ "$(helper stop | field stopped)" == true ]] || fail "stop"
[[ "$(processes)" == 0 ]] || fail "$(processes) processes left after stop"
echo "ok: stop ended the helper and its last session"
# The next session starts the app anew.
client end

# A helper that is killed: its servers end by themselves, and the next start cleans up.
PID="$(helper start | field pid)"
# exec, so that $! is java itself. Killing only a shell around it left java running, and with it any pipe
# that this script writes to.
(exec java -cp "$WORK/classes" dev.mirror.helper.PhoneCheck hold "$WORK" 127.0.0.1 "$FORWARD" "$CERTIFICATE" >/dev/null) &
HOLD=$!
for _ in $(seq 40); do [[ "$(processes)" == 2 ]] && break; sleep 0.25; done
[[ "$(processes)" == 2 ]] || fail "no session to kill"
# Android puts the apps of a killed session in front on the phone. So the app ends first.
for _ in $(seq 40); do [[ -s "$TASKS" ]] && break; sleep 0.25; done
client end
phone "touch $DIR/server-4d52ffff.jar; kill -9 $PID"
kill "$HOLD" 2>/dev/null || true
wait "$HOLD" 2>/dev/null || true
for _ in $(seq 24); do [[ "$(processes)" == 0 ]] && break; sleep 0.5; done
[[ "$(processes)" == 0 ]] || fail "$(processes) processes left 12 s after kill -9"
helper start >/dev/null
[[ -z "$(phone "ls $DIR | grep -e server- -e part" | grep -v scrcpy || true)" ]] || fail "the next start left old files"
echo "ok: after kill -9 the server ended by itself and the next start removed the old file"

[[ "$(helper forget | field stopped)" == true ]] || fail "forget"
LEFT="$(phone "ls $DIR" | sort | tr -d '\r' | tr '\n' ' ')"
[[ "$LEFT" == "helper.jar scrcpy-server " ]] || fail "forget left: $LEFT"
[[ "$(processes)" == 0 ]] || fail "processes left after forget"
echo "ok: forget removed the keys and the pairing"

AFTER="$(comm -13 <(echo "$BEFORE") <(displays))"
[[ -z "$AFTER" ]] || echo "note: new displays since the start, from another program or left by us: $AFTER"
