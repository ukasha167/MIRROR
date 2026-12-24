#!/usr/bin/env bash
# Builds the Mirror helper, the Java program in helper/ that runs on the phone.
#
# Output: build/mirror-helper.jar (one classes.dex).
#
# The version inside is a hash of the sources, so a changed helper replaces a running one.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/build/mirror-helper.jar"
WORK="$ROOT/build/helper"

ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
ANDROID_PLATFORM="${ANDROID_PLATFORM:-37.0}"
ANDROID_BUILD_TOOLS="${ANDROID_BUILD_TOOLS:-37.0.0}"
for need in "platforms/android-$ANDROID_PLATFORM" "build-tools/$ANDROID_BUILD_TOOLS"; do
    if [[ ! -d "$ANDROID_HOME/$need" ]]; then
        echo "error: $ANDROID_HOME/$need is missing; install it with sdkmanager" >&2
        exit 1
    fi
done
ANDROID_JAR="$ANDROID_HOME/platforms/android-$ANDROID_PLATFORM/android.jar"

# macOS has a javac in PATH that only says that no JDK is installed, so run it to find out.
if ! javac -version >/dev/null 2>&1; then
    export JAVA_HOME=/opt/homebrew/opt/openjdk@25
    export PATH="$JAVA_HOME/bin:$PATH"
    javac -version >/dev/null 2>&1 || { echo "error: no JDK found; brew install openjdk@25" >&2; exit 1; }
fi

SOURCES=("$ROOT"/helper/src/dev/mirror/helper/*.java "$ROOT"/protocol/java/dev/mirror/link/*.java)
HASH="$(cat "${SOURCES[@]}" | shasum -a 256 | cut -c1-12)"

rm -rf "$WORK"
mkdir -p "$WORK/classes" "$WORK/generated"
cat >"$WORK/generated/BuildInfo.java" <<EOF
package dev.mirror.helper;

final class BuildInfo {
    static final String HASH = "$HASH";

    private BuildInfo() {}
}
EOF

# -options: javac would ask for --release 11, which hides the Android classes.
javac -encoding UTF-8 -source 11 -target 11 -Xlint:all,-options -Werror -cp "$ANDROID_JAR" \
    -d "$WORK/classes" "$WORK/generated/BuildInfo.java" "${SOURCES[@]}"

find "$WORK/classes" -name '*.class' -print0 |
    xargs -0 "$ANDROID_HOME/build-tools/$ANDROID_BUILD_TOOLS/d8" --release --min-api 34 --lib "$ANDROID_JAR" --output "$WORK/helper.zip"
mv "$WORK/helper.zip" "$OUT"
echo "built $OUT ($HASH)"
