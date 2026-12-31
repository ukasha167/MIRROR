#!/usr/bin/env bash
# The two tests that take an hour each, on a real phone. The Mac stays awake, and the log goes to build/hour-check.
#
#   scripts/hour-check.sh networks [minutes] [seed]   cable, Wi-Fi and window come and go
#   scripts/hour-check.sh apps [minutes]              20 apps, opened, scrolled and closed
#
# Before: quit Mirror on the Mac, put the phone on the cable and in the Mac's Wi-Fi, and lock it. Close Calculator on it.
# Nobody should use the phone meanwhile. For "apps", close the apps on the phone too: an open one is skipped.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
KIND="${1:-}"
[[ "$KIND" == networks || "$KIND" == apps ]] || { sed -n '2,8p' "$0"; exit 2; }
if pgrep -xq Mirror; then
    echo "Mirror is open. Quit it (Cmd-Q) and run this again."
    exit 1
fi

OUT="$ROOT/build/hour-check"
mkdir -p "$OUT"
LOG="$OUT/$KIND-$(date +%Y-%m-%d-%H%M).log"
cd "$ROOT/macos"
swift build --product mirror-desk
echo "Log: $LOG"
caffeinate -i .build/debug/mirror-desk hour-check "$@" 2>&1 | tee "$LOG"
