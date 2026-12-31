#!/usr/bin/env bash
# Draws every screen of the Android app in light, dark, large text, Urdu, on a foldable and on a tablet, with
# invented content, and saves the pictures in build/app-gallery. The phone's own screen shows nothing of it.
#
# Needs a phone with Mirror's app set up. Installs the debug build for a minute, and the release build after it.
#   scripts/app-gallery.sh [light|dark|large|urdu|foldable|tablet]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/build/app-gallery"
APK="$ROOT/android/companion/build/outputs/apk"
FROM=/sdcard/Android/data/dev.mirror.companion/files/gallery

(cd "$ROOT/android" && ./gradlew -q --offline :companion:assembleDebug :companion:assembleRelease)
trap 'adb install -r "$APK/release/companion-release.apk"' EXIT
adb install -r "$APK/debug/companion-debug.apk"
# A stopped app gets no calls before it was started once. MY_PACKAGE_REPLACED does that here.
adb shell content call --uri content://dev.mirror.companion.gallery --method draw ${1:+--arg "$1"}
mkdir -p "$OUT"
adb pull "$FROM/." "$OUT" >/dev/null
adb shell rm -r "$FROM"
echo "$OUT"
