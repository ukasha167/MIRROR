#!/bin/zsh
# CPU of Mirror's window while the stand-in phone plays, without a phone: fake-phone.sh <seconds> [sound]
# Build first: cd macos && swift build -c release --product mirror-window. Needs python3 with Pillow, ffmpeg and openssl.
set -e
HERE=${0:A:h}; REPO=${HERE:h:h}; OUT=$REPO/build/perf; SECONDS_=${1:-20}; PORT=47999
WINDOW=$REPO/macos/.build/release/mirror-window
mkdir -p $OUT/keys; cd $OUT
[[ -f phone.stream ]] || python3 -I $HERE/make_stream.py $OUT/phone.stream
if [[ ! -f keys/phone.crt ]]; then
  # Keys for this test alone.
  for name in mac phone; do
    openssl ecparam -name prime256v1 -genkey -noout -out keys/$name.pem
    openssl req -new -x509 -key keys/$name.pem -subj /CN=$name -days 3650 -out keys/$name.crt 2>/dev/null
    openssl x509 -in keys/$name.crt -outform der -out keys/$name.der
  done
  openssl ec -in keys/mac.pem -outform der -out keys/mac.key.der 2>/dev/null
fi
python3 $HERE/fake_phone.py $PORT ${2:-quiet} & PHONE=$!
trap 'kill $APP $PHONE 2>/dev/null' EXIT
sleep 1
$WINDOW fake $PORT $OUT/keys 2> fake.log & APP=$!
sleep 10
cpu() { ps -o time= -p $APP | awk -F: '{ print $1 * 60 + $2 }'; }
pictures() { awk '$1 == "frames" { n = $3; t = $2 } END { print n, t }' fake.log; }
a=$(cpu); p=($(pictures)); sleep $SECONDS_; b=$(cpu); q=($(pictures))
printf "Mirror: %.1f%% of a core, %.1f pictures a second\n" $(( (b - a) * 100 / SECONDS_ )) $(( (q[1] - p[1]) / (q[2] - p[2]) ))
