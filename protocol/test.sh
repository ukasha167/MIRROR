#!/bin/sh
# Checks that the generated files are current, then builds and runs the Java tests.
# Needs python3 and a JDK, version 11 or newer. No phone.
set -eu
cd "$(dirname "$0")"

# macOS has a javac in PATH that only says that no JDK is installed, so run it to find out.
if ! javac -version >/dev/null 2>&1; then
    PATH="/opt/homebrew/opt/openjdk@25/bin:$PATH"
    javac -version >/dev/null 2>&1 || { echo "No JDK found. Install one: brew install openjdk@25" >&2; exit 1; }
fi

python3 generate.py --check

classes=$(mktemp -d)
trap 'rm -rf "$classes"' EXIT
javac --release 11 -Xlint:all -Werror -d "$classes" java/dev/mirror/link/*.java javatest/dev/mirror/link/*.java
java -ea -cp "$classes" dev.mirror.link.LinkTest golden.txt
