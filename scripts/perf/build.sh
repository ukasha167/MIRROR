#!/bin/zsh
# Builds the two samplers and the driver of the profiling build into build/perf/bin, and puts the phone's one in place.
set -e
HERE=${0:A:h}; OUT=${HERE:h:h}/build/perf/bin; mkdir -p $OUT
clang -O2 -fobjc-arc -framework Foundation -framework IOKit $HERE/src/macsample.m -o $OUT/macsample
clang -O2 -fobjc-arc -dynamiclib -framework AppKit -framework QuartzCore -framework IOSurface $HERE/src/drive.m -o $OUT/drive.dylib
NDK=${ANDROID_NDK_HOME:-$(ls -d ${ANDROID_HOME:-$HOME/Library/Android/sdk}/ndk/* | tail -1)}
$NDK/toolchains/llvm/prebuilt/darwin-x86_64/bin/aarch64-linux-android33-clang -O2 $HERE/src/phonesample.c -o $OUT/phonesample
SERIAL=$(cd $HERE && python3 -c 'from place import phone; print(phone())')
[[ -n $SERIAL ]] || { echo "built, but no phone on the cable, so its sampler is not in place"; exit 1; }
adb -s $SERIAL push $OUT/phonesample /data/local/tmp/mirror-prof-sampler >/dev/null
adb -s $SERIAL shell chmod 755 /data/local/tmp/mirror-prof-sampler
