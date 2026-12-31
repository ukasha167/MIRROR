#!/bin/zsh
# Build Mirror.app for one CPU and zip it.
#   scripts/package-macos.sh arm64 0.1      Apple Silicon
#   scripts/package-macos.sh x86_64 0.1     Intel
# Needs both phone programs in build/ (make scrcpy-server helper), Rust, and Xcode 26 for macos/AppIcon.icon.
# Mirror.app is the app in the Dock. The menu bar app for debugging is not in it: swift run MirrorApp.
# It needs macOS 26, whose Liquid Glass the window uses. The icon follows the system theme.
# The app is signed with this Mac's Apple Development certificate when there is one. The keychain then knows
# each new build as the same app and asks once, not after every build. Such a signature names its owner:
# SIGN=- signs ad hoc, for a build that goes to someone else. Neither is notarized: on another Mac the first
# launch needs right-click > Open.
set -e
ARCH=${1:?arch: arm64 or x86_64}
VERSION=${2:?version, e.g. 0.1}
ROOT=${0:A:h:h}
# The version in ScrcpyStreamClient.serverProtocolVersion. A test compares the two.
SCRCPY_VERSION=5.2
SERVER=$ROOT/build/scrcpy-server-v$SCRCPY_VERSION
HELPER=$ROOT/build/mirror-helper.jar
# Google's stable adb. ADB_DIR is a platform-tools folder of exactly this version.
ADB_VERSION=37.0.3
ADB_SHA256=a1c4253c2f7336dd3e600689aef1c451ca0c74a614ea8495a79058fcd7299de3
ADB_DIR=${ADB_DIR:-/opt/homebrew/Caskroom/android-platform-tools/$ADB_VERSION/platform-tools}
# OUT=folder packages beside a running Mirror, whose own bundle this would delete.
OUT=${OUT:-$ROOT/build/release/$ARCH}
APP=$OUT/Mirror.app
[[ -f $SERVER ]] || { echo "missing $SERVER: run make scrcpy-server"; exit 1; }
[[ -f $HELPER ]] || { echo "missing $HELPER: run make helper"; exit 1; }
[[ -f $ADB_DIR/adb && $(shasum -a 256 $ADB_DIR/adb | cut -d' ' -f1) == $ADB_SHA256 ]] || {
  echo "$ADB_DIR/adb is missing or is not adb $ADB_VERSION."
  echo "Unpack https://dl.google.com/android/repository/platform-tools_r$ADB_VERSION-darwin.zip and set ADB_DIR to its platform-tools folder."
  exit 1
}

$ROOT/scripts/build-tls.sh $ARCH
cd $ROOT/macos
# Shortcuts reads the app's actions from Metadata.appintents. Xcode makes it, SwiftPM does not.
export MIRROR_CONST_VALUES=$ROOT/build/swift-$ARCH/const-values
mkdir -p $MIRROR_CONST_VALUES
echo '["AppIntent","AppEntity","AppEnum","EntityQuery","EntityStringQuery","AppShortcutsProvider","AppIntentsPackage","DynamicOptionsProvider"]' \
  > $MIRROR_CONST_VALUES/protocols.json
swift build -c release --arch $ARCH --product MirrorDock \
  --scratch-path $ROOT/build/swift-$ARCH -Xswiftc -enforce-exclusivity=unchecked
swift build -c release --arch $ARCH --product MirrorWidget \
  --scratch-path $ROOT/build/swift-$ARCH -Xswiftc -enforce-exclusivity=unchecked
BIN=$(swift build -c release --arch $ARCH --product MirrorDock \
  --scratch-path $ROOT/build/swift-$ARCH --show-bin-path)

rm -rf $OUT && mkdir -p $APP/Contents/{MacOS,Resources,Helpers,PlugIns/MirrorWidget.appex/Contents/MacOS}
cp $BIN/MirrorDock $APP/Contents/MacOS/Mirror
strip -x $APP/Contents/MacOS/Mirror
cp $BIN/MirrorWidget $APP/Contents/PlugIns/MirrorWidget.appex/Contents/MacOS/MirrorWidget
strip -x $APP/Contents/PlugIns/MirrorWidget.appex/Contents/MacOS/MirrorWidget
cp $SERVER $HELPER $APP/Contents/Resources/
lipo $ADB_DIR/adb -thin $ARCH -output $APP/Contents/Helpers/adb
cp $ADB_DIR/NOTICE.txt $APP/Contents/Resources/adb-NOTICE.txt
cp $ROOT/build/tls/NOTICE.txt $APP/Contents/Resources/tls-NOTICE.txt
# Compile the Icon Composer file: Assets.car holds the light, dark and tinted icons.
xcrun actool $ROOT/macos/AppIcon.icon --compile $APP/Contents/Resources --platform macosx \
  --minimum-deployment-target 26.0 --app-icon AppIcon \
  --output-partial-info-plist $OUT/icon-partial.plist >/dev/null
for b in $BIN/*.bundle(N); do cp -R $b $APP/Contents/Resources/; done
print -l $ROOT/macos/Sources/MirrorDesk/**/*.swift > $MIRROR_CONST_VALUES/sources.txt
echo $MIRROR_CONST_VALUES/MirrorDesk.swiftconstvalues > $MIRROR_CONST_VALUES/values.txt
xcrun appintentsmetadataprocessor --output $APP/Contents/Resources --module-name MirrorDesk \
  --toolchain-dir "$(xcode-select -p)/Toolchains/XcodeDefault.xctoolchain" --sdk-root "$(xcrun --show-sdk-path)" \
  --xcode-version "$(xcodebuild -version | awk '/Build version/ { print $3 }')" --platform-family macOS \
  --deployment-target 26.0 --target-triple $ARCH-apple-macos26.0 --force --no-app-shortcuts-localization \
  --source-file-list $MIRROR_CONST_VALUES/sources.txt --swift-const-vals-list $MIRROR_CONST_VALUES/values.txt
grep -q ShowPhoneIntent $APP/Contents/Resources/Metadata.appintents/extract.actionsdata || {
  echo "Metadata.appintents has no ShowPhoneIntent: Shortcuts would show no actions."
  exit 1
}

cat > $APP/Contents/Info.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleLocalizations</key><array><string>en</string><string>ur</string></array>
    <key>CFBundleExecutable</key><string>Mirror</string>
    <key>CFBundleIdentifier</key><string>dev.mirror.mac</string>
    <key>CFBundleName</key><string>Mirror</string>
    <key>CFBundleDisplayName</key><string>Mirror</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleIconName</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$VERSION</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>LSMinimumSystemVersion</key><string>26.0</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSUserActivityTypes</key>
    <array><string>INSendMessageIntent</string></array>
    <key>NSMicrophoneUsageDescription</key>
    <string>Mirror sends your voice to the phone while you talk in a call that you answered on this Mac.</string>
    <key>NSLocalNetworkUsageDescription</key>
    <string>Mirror finds and shows your phone on the local network.</string>
    <key>NSBonjourServices</key>
    <array><string>_mirror-link._tcp</string><string>_mirror-scan._tcp</string></array>
</dict>
</plist>
PLIST

cat > $APP/Contents/PlugIns/MirrorWidget.appex/Contents/Info.plist <<WPLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleDisplayName</key><string>Mirror Battery</string>
    <key>CFBundleExecutable</key><string>MirrorWidget</string>
    <key>CFBundleIdentifier</key><string>dev.mirror.mac.widget</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>MirrorWidget</string>
    <key>CFBundlePackageType</key><string>XPC!</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$VERSION</string>
    <key>LSMinimumSystemVersion</key><string>26.0</string>
    <key>NSExtension</key>
    <dict>
        <key>NSExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string>
    </dict>
</dict>
</plist>
WPLIST

# Not --deep: adb keeps Google's own signature. Sign the widget extension first, then the app.
SIGN=${SIGN:-$(security find-identity -v -p codesigning | awk '/"Apple Development: / { print $2; exit }')}
# macOS loads a widget only from a sandbox. It may read the one file that Mirror writes for it.
cat > $OUT/widget.entitlements <<ENTITLEMENTS
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>com.apple.security.app-sandbox</key><true/>
    <key>com.apple.security.temporary-exception.files.home-relative-path.read-only</key>
    <array><string>/Library/Application Support/Mirror/Phone/widget-state.json</string></array>
</dict>
</plist>
ENTITLEMENTS
codesign --force --sign ${SIGN:--} --entitlements $OUT/widget.entitlements $APP/Contents/PlugIns/MirrorWidget.appex
codesign --force --sign ${SIGN:--} $APP
codesign --verify --deep --strict $APP
cd $OUT && ditto -c -k --keepParent Mirror.app $ROOT/build/release/Mirror-v$VERSION-macos-$ARCH.zip
echo "built $ROOT/build/release/Mirror-v$VERSION-macos-$ARCH.zip"
