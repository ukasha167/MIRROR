#!/bin/sh
# Builds and runs the helper's tests on this computer. No phone, no Android SDK.
# Files that import android.* are left out: helper/test/phone checks those on a real phone.
set -eu
cd "$(dirname "$0")"

# macOS has a javac in PATH that only says that no JDK is installed, so run it to find out.
if ! javac -version >/dev/null 2>&1; then
    PATH="/opt/homebrew/opt/openjdk@25/bin:$PATH"
    javac -version >/dev/null 2>&1 || { echo "No JDK found. Install one: brew install openjdk@25" >&2; exit 1; }
fi

classes=$(mktemp -d)
trap 'rm -rf "$classes"' EXIT
# Daemon, ManagementClient, ScrcpyChild and ScrcpyStarter need Android, and Commands and Main need those.
sources=$(grep -L 'import android\.' src/dev/mirror/helper/*.java | grep -v -e /Commands.java -e /Main.java -e /ScrcpyStarter.java)
# The checks on a real phone only have to compile here.
# shellcheck disable=SC2086
javac --release 11 -Xlint:all -Werror -d "$classes" $sources ../protocol/java/dev/mirror/link/*.java test/dev/mirror/helper/*.java \
    test/phone/dev/mirror/helper/*.java
java -ea -cp "$classes" dev.mirror.helper.AllTests
test/stand-ins.sh "$classes"
