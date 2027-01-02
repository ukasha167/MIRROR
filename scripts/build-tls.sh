#!/bin/zsh
# Build the link's TLS (macos/MirrorTLS, Rust) into build/tls/libmirror_tls.a. Swift links it.
#   scripts/build-tls.sh                 this Mac's CPU
#   scripts/build-tls.sh x86_64          another CPU: arm64 or x86_64
#   scripts/build-tls.sh test            runs its tests and builds nothing for Swift
# Needs Rust 1.85 or newer. A second run with no change takes under a second.
set -e
ROOT=${0:A:h:h}
ARCH=${1:-$(uname -m)}
TESTS=
[[ $ARCH == test ]] && { TESTS=yes; ARCH=$(uname -m); }
OUT=$ROOT/build/tls
LIB=$OUT/libmirror_tls.a
case $ARCH in
  arm64) TARGET=aarch64-apple-darwin ;;
  x86_64) TARGET=x86_64-apple-darwin ;;
  *) echo "arch $ARCH, expected arm64 or x86_64"; exit 1 ;;
esac
# Homebrew's rustup and the one of rustup.rs put it in different places, and an app has a short PATH.
path+=(~/.cargo/bin /opt/homebrew/bin)
command -v cargo >/dev/null || { echo "Rust is missing. Install it from https://rustup.rs, then run this again."; exit 1; }
if command -v rustup >/dev/null; then (cd $ROOT/macos/MirrorTLS && rustup target add $TARGET >/dev/null 2>&1) || true; fi

if [[ -n $TESTS ]]; then
  cargo test --quiet --locked --target $TARGET --manifest-path $ROOT/macos/MirrorTLS/Cargo.toml --target-dir $OUT
  exit
fi
# Panic messages hold the paths of the sources, and with them the name of whoever builds this.
export RUSTFLAGS="--remap-path-prefix=${CARGO_HOME:-$HOME/.cargo}=cargo --remap-path-prefix=$ROOT=mirror ${RUSTFLAGS:-}"
MACOSX_DEPLOYMENT_TARGET=15.0 cargo build --quiet --release --locked --target $TARGET \
  --manifest-path $ROOT/macos/MirrorTLS/Cargo.toml --target-dir $OUT
# One file for every CPU built so far, because Swift looks in one place only.
NEW=$OUT/new.a
lipo -create $OUT/*-apple-darwin/release/libmirror_tls.a -output $NEW
if ! cmp -s $NEW $LIB || [[ ! -s $OUT/NOTICE.txt ]]; then
  # The licences of everything inside, for the app. The library moves last: until then the next run starts over.
  CRATES=$(cd $ROOT/macos/MirrorTLS && cargo tree --locked --target $TARGET --edges normal --prefix none --format '{p}')
  : > $OUT/NOTICE.new
  for crate in ${(fu)"$(awk '$1 != "mirror-tls" { sub("v", "", $2); print $1 "-" $2 }' <<< $CRATES)"}; do
    files=(${CARGO_HOME:-~/.cargo}/registry/src/*/$crate/LICENSE*(N))
    [[ -n $files ]] || { echo "$crate has no licence file"; exit 1; }
    for file in $files; do { echo "=== $crate, ${file:t}\n"; cat $file; echo; } >> $OUT/NOTICE.new; done
  done
  [[ -s $OUT/NOTICE.new ]] || { echo "found no licences"; exit 1; }
  mv $OUT/NOTICE.new $OUT/NOTICE.txt
  mv $NEW $LIB
  touch $ROOT/macos/Sources/CMirrorTLS/link.c
fi
echo "$LIB ($ARCH)"
