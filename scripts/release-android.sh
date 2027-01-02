#!/bin/zsh
# Builds the Android app for other people, signed with the private key: scripts/release-android.sh
# The key is ~/.mirror-signing/mirror-release.p12, its password in the login keychain under dev.mirror.signing. Without a copy of both,
# nobody can publish an update. A phone with a build of another key must uninstall that one first.
set -e
ROOT=${0:A:h:h}
export MIRROR_KEYSTORE=${MIRROR_KEYSTORE:-$HOME/.mirror-signing/mirror-release.p12}
[[ -f $MIRROR_KEYSTORE ]] || { echo "missing $MIRROR_KEYSTORE"; exit 1; }
export MIRROR_KEYSTORE_PASSWORD=${MIRROR_KEYSTORE_PASSWORD:-$(security find-generic-password -s dev.mirror.signing -w)}
cd $ROOT/android
# No daemon: one that runs already has an older environment, and a new one would keep the password.
./gradlew --offline --no-daemon -q :companion:assembleRelease
APK=companion/build/outputs/apk/release/companion-release.apk
VERSION=$(sed -n 's/.*versionName = "\(.*\)"/\1/p' companion/build.gradle.kts)
TOOLS=$(ls -d ${ANDROID_HOME:-$HOME/Library/Android/sdk}/build-tools/* | tail -1)
# The public key of the repository must not be on it.
$TOOLS/apksigner verify --print-certs $APK | grep -q "DN: CN=Mirror$" || { echo "the APK has another signature"; exit 1; }
mkdir -p $ROOT/build/release
cp $APK $ROOT/build/release/Mirror-v$VERSION-android-arm64.apk
echo "built $ROOT/build/release/Mirror-v$VERSION-android-arm64.apk"
