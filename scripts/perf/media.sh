#!/bin/zsh
# Puts the film and the tone that suite.py plays on the phone, in Download/mirror-prof. "media.sh remove" takes them away.
set -e
HERE=${0:A:h}; OUT=${HERE:h:h}/build/perf/media; DIR=/sdcard/Download/mirror-prof
SERIAL=$(cd $HERE && python3 -c 'from place import phone; print(phone())')
[[ -n $SERIAL ]] || { echo "no phone on the cable"; exit 1; }
if [[ $1 == remove ]]; then
  adb -s $SERIAL shell "rm -rf $DIR /data/local/tmp/mirror-prof-sampler; content delete --uri content://media/external/file --where \"_data LIKE '$DIR/%'\""
  exit
fi
mkdir -p $OUT
[[ -f $OUT/prof-video.mp4 ]] || ffmpeg -loglevel error -f lavfi -i testsrc2=s=1080x1920:r=30 -f lavfi -i sine=440 -t 120 -c:v h264_videotoolbox -b:v 8M -pix_fmt yuv420p -c:a aac $OUT/prof-video.mp4
[[ -f $OUT/prof-tone.m4a ]] || ffmpeg -loglevel error -f lavfi -i sine=440 -t 120 -c:a aac $OUT/prof-tone.m4a
adb -s $SERIAL shell mkdir -p $DIR
adb -s $SERIAL push $OUT/prof-video.mp4 $OUT/prof-tone.m4a $DIR/ >/dev/null
for f in prof-video.mp4 prof-tone.m4a; do adb -s $SERIAL shell "content call --uri content://media --method scan_file --arg $DIR/$f" >/dev/null; done
