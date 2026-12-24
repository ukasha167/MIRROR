#!/usr/bin/env bash
# Builds scrcpy-server from our fork, https://github.com/ukasha167/scrcpy, branch `mirror`:
# an upstream release plus our changes, one commit each.
#
# Output: build/scrcpy-server-v<version> (a jar without the .jar suffix).
#
# Usage:
#   scripts/build-scrcpy-server.sh                         the commit below
#   SCRCPY_DIR=<checkout> scripts/build-scrcpy-server.sh   your own checkout, as it is
#
# To move to a new version: rebase `mirror` onto the upstream tag, tag the result, and change the
# two values below, SCRCPY_VERSION in package-macos.sh and serverProtocolVersion in
# ScrcpyStreamClient.swift.
set -euo pipefail

SCRCPY_VERSION=5.2
# Tag v5.2-mirror1. The tag keeps the commit when the branch is rebased.
COMMIT=907f5eba64a4e454e1306a97c1de684108592d2f

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/build/scrcpy-server-v$SCRCPY_VERSION"

export ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
# Upstream asks for platform 37.2. The server also compiles with 37.0, which the companion app needs.
export ANDROID_PLATFORM="${ANDROID_PLATFORM:-37.0}"
export ANDROID_BUILD_TOOLS="${ANDROID_BUILD_TOOLS:-37.0.0}"
for need in "platforms/android-$ANDROID_PLATFORM" "build-tools/$ANDROID_BUILD_TOOLS"; do
    if [[ ! -d "$ANDROID_HOME/$need" ]]; then
        echo "error: $ANDROID_HOME/$need is missing; install it with sdkmanager" >&2
        exit 1
    fi
done

if [[ -n "${SCRCPY_DIR:-}" ]]; then
    SRC_DIR="$(cd "$SCRCPY_DIR" && pwd)"
else
    SRC_DIR="$ROOT/build/scrcpy-v$SCRCPY_VERSION"
    rm -rf "$SRC_DIR"
    git init --quiet "$SRC_DIR"
    git -C "$SRC_DIR" fetch --quiet --depth 1 https://github.com/ukasha167/scrcpy.git "$COMMIT"
    git -C "$SRC_DIR" checkout --quiet FETCH_HEAD
fi

export BUILD_DIR="$ROOT/build/scrcpy-build"
rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"
(cd "$SRC_DIR" && ./server/build_without_gradle.sh >/dev/null)

cp "$BUILD_DIR/scrcpy-server" "$OUT"
echo "built $OUT"
