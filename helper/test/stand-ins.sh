#!/bin/sh
# Runs parts of the checks for a real phone with a script in place of adb. test.sh calls it with the
# folder of the compiled classes.
set -eu
classes=$1
root="$(cd "$(dirname "$0")/.." && pwd)"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
fail() { echo "FAILED stand-ins.sh: $1"; cat "$work/out" "$work/log"; exit 1; }

cat >"$work/adb" <<'SCRIPT'
#!/bin/sh
echo "$*" >>"$FAKE/log"
case "$*" in
  *"[ -e /data/local/tmp/mirror-helper ]") exit 1 ;;
  *"dumpsys activity activities") cat "$FAKE/dump" ;;
esac
SCRIPT
chmod +x "$work/adb"
export FAKE="$work" PATH="$work:$PATH" SERIAL=SER1
task() { printf '  * Task{a%s #%s type=standard A=10001:%s U=0}\n    * Hist  #0: ActivityRecord{b%s u0 %s/.Main t%s}\n' "$1" "$1" "$2" "$1" "$2" "$1"; }

# Settings is open on the phone: check.sh stops, and has only looked by then.
{ echo "Display #0 (activities from top to bottom):"; task 3 com.android.settings; } >"$work/dump"
for part in check media; do
    : >"$work/log"
    if "$root/test/phone/check.sh" "$part" >"$work/out" 2>&1; then fail "$part ran"; fi
    grep -q "FAILED: com.android.settings is open on the phone" "$work/out" || fail "$part: no clear message"
    if grep -vE -e "-s SER1 shell (\[ -e /data/local/tmp/mirror-helper \]|dumpsys activity activities)$" "$work/log" >/dev/null; then
        fail "$part changed something on the phone"
    fi
done

# Task 7 was on display 57, then on 58, and runs there. The owner took task 8 to the phone's own display.
{ echo "Display #58 (activities from top to bottom):"; task 7 com.example.calculator
  echo "Display #0 (activities from top to bottom):"; task 8 com.example.clock; task 9 com.example.calculator; } >"$work/dump"
: >"$work/log"
printf '%s\n' "7 57 com.example.calculator" "8 58 com.example.clock" "7 58 com.example.calculator" >"$work/tasks"
TASKS="$work/tasks" java -cp "$classes" dev.mirror.helper.PhoneCheck end >"$work/out" 2>&1 || fail "end"
[ "$(grep -v dumpsys "$work/log")" = "-s SER1 shell am stack remove 7" ] || fail "ended other tasks"
[ ! -e "$work/tasks" ] || fail "the list of tasks is still there"
echo "the phone checks refuse and end their own app, with a stand-in for adb"
