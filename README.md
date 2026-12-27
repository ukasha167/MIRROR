# MIRROR

Use an Android phone from a Mac. Each phone app opens in its own Mac window while the phone stays locked on the desk, and the clipboard, files and audio follow. It runs over adb, by USB or Wi-Fi, with no root and nothing to install on the phone apart from an optional companion app.

![Swift](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![VideoToolbox](https://img.shields.io/badge/VideoToolbox-H.265-A2AAAD?logo=apple&logoColor=white)
![Kotlin](https://img.shields.io/badge/Kotlin-companion_app-7F52FF?logo=kotlin&logoColor=white)
![scrcpy](https://img.shields.io/badge/scrcpy--server-5.2,_5_changes-2E7D32)
![adb](https://img.shields.io/badge/adb-USB_·_Wi--Fi_·_mDNS-3DDC84?logo=android&logoColor=white)
[![CI](https://github.com/ukasha167/MIRROR/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/ukasha167/MIRROR/actions/workflows/ci.yml)

Tested on a Pixel 7 Pro (Android 17, not rooted) and a MacBook Air on macOS 26.

![MIRROR on a Mac: Calculator in the desk window with the Android taskbar and the Mac dock below it, Clock's stopwatch in its own window, the Overview the Mac draws for the two open apps, and the app drawer searching for "google"](docs/collage.jpg)

## What works

- **Desk mode.** Phone apps run on a virtual display sized to a Mac window, while the phone itself stays locked with its screen off. Someone who picks up the phone sees the lock screen.
- **One window per app.** `mirror-window app <package>` opens a single phone app in its own Mac window.
- **Native mirror window.** H.265 at 16 Mbit/s, decoded by VideoToolbox and shown by Core Animation. It started as scrcpy's SDL window with H.264 at 8 Mbit/s, which stuttered.
- **Trackpad that feels like touch.** Two-finger scrolls become one-finger drags, so Android flings them like a real swipe. Pinch becomes two fingers.
- **Back, Home and an Overview the Mac draws.** Android hides its own navigation on a virtual display behind the lock screen, and has no Recents there, so the Mac reads `dumpsys activity activities` and draws them.
- **Clipboard both ways**, with server-side polling for the phone-to-Mac direction.
- **Drop a file to send it**, with a progress bar. A push stopped on Wi-Fi resumes over USB, or the other way round.
- **Quick Share from the phone**, built in from NearDrop's code.
- **Phone audio on the Mac** as raw PCM with a 60 ms start buffer.
- **No cable after a reboot.** The companion app turns Wireless debugging back on when the phone joins your Wi-Fi, and the Mac finds the phone again through adb mDNS.

Not possible without root: apps that set `FLAG_SECURE` (most banking apps, incognito tabs) show black in every mode.

## How the hard parts work

**Desk mode with the phone locked.** Upstream scrcpy's virtual display goes dark about 7 seconds after the phone locks. On Android 14 and later it adds `VIRTUAL_DISPLAY_FLAG_DEVICE_DISPLAY_GROUP`, which ties the virtual screen to the phone's sleep state. Our fork drops the flag, and a thread calls `IPowerManager.userActivity()` every 4 seconds so the display's own power group never sleeps. The adb shell user already holds `DEVICE_POWER` and `ADD_TRUSTED_DISPLAY`, so no root is needed.

**Resumable transfers.** `adb sync` cannot write at an offset. The Mac sends a file in 32 MiB segments to a hidden partial file, splices each one in place with `dd`, and renames the file when it is complete. Switching between USB and Wi-Fi repeats at most one segment. Measured: 25 MB/s resumable, against 33 MB/s for a plain `adb sync` push. A transfer stopped at 45% on Wi-Fi resumed over USB at 42%, and the md5 matched.

**Reconnecting after a reboot.** Plug the phone in once and choose "Use Wi-Fi on This Network" in the Phone menu. The Mac grants the companion app `WRITE_SECURE_SETTINGS`. After a reboot, the app flips `adb_wifi_enabled` when the phone joins an approved network. It has no service and holds no wakelock. The Mac reconnects with the key it already authorised over USB, so there is no pairing code.

The phone side is [our fork of scrcpy](https://github.com/ukasha167/scrcpy/tree/mirror), version 5.2 plus nine commits: desk-mode virtual display, clipboard polling, app icons, no lock-screen presentation on the virtual display, an exit when the Mac goes silent, a bit rate that changes while the video runs, a key frame without a new encoder, a pause while the display lives on, and an encoder that runs faster than the frames arrive.

## Build

Needs Xcode, [Rust](https://rustup.rs), a JDK and the Android SDK for the phone programs, and a phone with USB debugging on.

```bash
make scrcpy-server                          # build the phone server from our fork
make helper                                 # build the helper, needed for the release package
scripts/build-tls.sh                        # build the encryption of the link, needed by swift build
cd macos && swift build --product mirror-desk
swift test
make phone-check                            # locate, clipboard round trip, desk stream
make companion                              # the Android companion app
```

`scripts/package-macos.sh arm64 0.2` builds `Mirror.app`, which needs macOS 26. It sits in the Dock and shows one window in the phone's shape. Its icon in the menu bar opens a panel with the phone's battery, moving files and recent files. The first time, connect the cable and tap Allow on the phone: it pairs by itself. Desk mode and the mirror of the phone's own screen are under Help, Debug Windows. The menu bar app with the same windows is a debugging tool now: `cd macos && swift run MirrorApp`.

## History

The first plan, written on 11 Nov 2026, reimplemented everything in Rust: its own protocol, Noise encryption, file mounts and a webcam bridge. Testing on a real phone on 18 Nov showed that scrcpy and NearDrop already solved most of it, so the plan was dropped. That code left the tree on 24 Dec 2026. The git tag `archive/first-design` marks the last commit that has it. `docs/archive/roadmap-2026-11-19.md` has the test results that changed the plan. It also lists the work planned then: notifications, 2FA codes, and the phone camera as a Mac webcam.
