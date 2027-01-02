# Working on Mirror

Mirror shows and controls an Android phone from a Mac. This guide holds the rules for anyone who changes the code, person or agent. `PLAN.md` holds the design, the milestones and the reasons. If the two disagree, `PLAN.md` wins: correct this guide in the same change.

## Start and end of a session

`PLAN.md`, `HANDOFF.md` and `.handoffs/` are local files that git ignores. Never commit them. If they are missing, ask the owner.

1. Read `HANDOFF.md`, then the milestone it names in `PLAN.md`.
2. Follow the rule at the top of `HANDOFF.md`: claim it, re-check each State line, and update it after each finished task, commit or spike answer.
3. Finish with one next step.

Ask the owner before you push, change trust or security settings on the phone, uninstall an app from it, or decide anything in `PLAN.md` section 11.

This repository is public. Keep serial numbers, Wi-Fi names, IP addresses and unfixed security problems out of tracked files and commit messages. In examples, write `SER1` for a serial.

## Folders

One worker at a time per row. A brief for a worker lists the paths it may write and the paths it must not touch.

| Path | What it holds | What happens to it |
| --- | --- | --- |
| `macos/Sources/MirrorDesk` | Phone finder, windows, clipboard, file push, Quick Share glue | Rewritten in pieces from M1. Keep the wire formats, the resumable push and the tests. |
| `macos/Sources/MirrorRenderer` | Stream reader, decoder, picture layer, audio, input encoding | Reading, decoding and drawing are the M1 design. M3 replaces input. |
| `macos/Sources/MirrorLink` | The link protocol on the Mac: codec, pairing, connections, states, sending files | New in M1. On by default since MD. |
| `macos/Sources/MirrorWords` | Every text that the user reads, in English and Urdu, in one string catalog | Write `words("...")` in the code and add the key with its Urdu text to `Localizable.xcstrings`. `WordsTests` fails when one is missing. An error reaches the user through `Advice` in `MirrorDesk/Errors`. |
| `macos/MirrorTLS`, `macos/Sources/CMirrorTLS` | The link's TLS in Rust (`rustls`), and its C header for Swift | `scripts/build-tls.sh` builds it into `build/tls`. Only encryption goes here: sockets, messages and video stay in Swift. |
| `protocol` | The link protocol: schema, generator, Java codec, golden frames | Change `link.json`, then run `generate.py` and `test.sh`. Never edit generated files. |
| `helper` | The program on the phone that serves the link, as the adb shell user | New in M1. The Dock app installs it when it pairs. |
| `macos/Sources/MirrorDock` | The app in the Dock, product `MirrorDock`. Only its start: the rest is in `macos/Sources/MirrorDesk/Dock`. | New in MD. `scripts/package-macos.sh` packages this one. |
| `macos/Sources/MirrorWidget` | The battery widget, product `MirrorWidget`. It runs in a sandbox and reads one file that the app writes. | New in M7. `scripts/package-macos.sh` puts it into the app, and makes the list of Shortcuts actions. |
| `macos/Sources/MirrorAppLauncher` | Menu bar app, product `MirrorApp` | The debug menu |
| `macos/Sources/MirrorDeskCLI`, `MirrorWindowCLI` | `mirror-desk` (phone checks) and `mirror-window` (one window) | Keep. `mirror-window screens <folder>` saves a picture of each state of the Dock app's window, without a phone. `mirror-window home <folder> [wallpaper.jpg]` does the same for Home with invented apps. Add `-AppleLanguages "(ur)" -AppleTextDirection YES -NSForceRightToLeftWritingDirection YES` for Urdu. |
| `macos/Tests/MirrorTests` | All Mac tests. `FakePhone.swift` stands in for adb. | Same owner as the code under test |
| `macos/Vendor/NearbyShare` | NearDrop's Quick Share receiver with our fixes | Read its `README.md` before you update it |
| `android/companion` | The Android app since M6: Home, Files, Notifications and Security (`app`), the Mac's state from the helper (`mac`), notifications for the Mac (`continuity`). Also Mirror Home, the corner for drags (`share`), the Bonjour announcement of the helper (`announce`), the scanner for the Mac's QR code (`scan`), Mirror Keyboard, which shares the codec in `protocol/java`, and Wireless debugging after a restart. | Every text in `values` and `values-ur`, without the words "adb", "Wireless debugging" or "shell": `TextsTest` fails otherwise. |
| `scripts/build-scrcpy-server.sh` | Builds the phone server from our scrcpy fork, `github.com/ukasha167/scrcpy`, branch `mirror`, at one pinned commit | Server changes go to the fork, one commit each. The script's header says how to move to a new version. |
| `third_party` | Checkouts for reading, listed in `MANIFEST.md` | Never edit |

After M2, milestones M3 to M6 touch separate folders and can run at the same time.

## Checks

| Command | What it proves | Phone |
| --- | --- | --- |
| `scripts/build-tls.sh`, then `cd macos && swift test` | Mac code. The first command is needed once, and after each change in `macos/MirrorTLS`. | No |
| `cd android && ./gradlew --offline :companion:assembleRelease :companion:testDebugUnitTest` | Android app | No |
| `scripts/app-gallery.sh [look]` | Pictures of each screen of the Android app in light, dark, large text, Urdu, foldable and tablet, in `build/app-gallery`. It installs a debug build for that and then the release build. | Yes |
| `make check` | Scripts parse, the Mac package builds | No |
| `scripts/perf.sh` | CPU and memory of the release app, for information. It still fails at limits that no longer decide. Build it first with `scripts/package-macos.sh`. | Yes, on USB, with no other Mirror window open |
| `mirror-desk scroll-check [wifi\|mac] [lumped] [rate] [file]` | How evenly a list moves under the trackpad, in pixels per refresh, and at which stage it gets uneven. `frames-check` cannot see that. `lumped` has a fault that it must find. `mac` uses a list of its own. `mirror-desk scroll-record <file>` notes a hand's scrolling for it. | Yes, on USB and locked, but not for `mac`. Its window must stay in front. |
| `SIGN=- scripts/package-macos.sh arm64\|x86_64 <version>` and `scripts/release-android.sh` | Nothing by themselves: they build what a GitHub release holds. The Android key is not in the repository. `make companion` signs with the public debug key, for the developer's own phone only. | No |
| `scripts/perf/campaign.sh` | CPU, memory, GPU and power of each scenario, in about six hours, in `build/perf`. One part: `scripts/perf/build.sh`, then `suite.py`, then `analyse.py`. | Yes, on USB and Wi-Fi |
| `scripts/perf/fake-phone.sh [seconds]` | CPU of the window on a stand-in phone that always plays the same pictures, to compare two builds of the Mac app. | No |
| `scripts/hour-check.sh networks` or `apps` | An hour of network changes, or of 20 apps on the locked phone. Log in `build/hour-check`. | Yes, on USB and in the Mac's Wi-Fi. It turns the phone's Wi-Fi off for 8 s at times. |
| `make phone-check` | Clipboard, video and parallel sessions on a real phone | Yes. It replaces the phone's clipboard. |

- GitHub Actions runs everything that needs no phone on each push to `main` and each pull request (`.github/workflows/ci.yml`). It also builds scrcpy-server and keeps the file as an artifact.
- Use `./gradlew`, never a system `gradle`.
- A bug fix comes with an automated test that failed before the fix. If only a phone can show the bug, add the check to `mirror-desk`.
- Every unit test runs without a phone. Put adb, sockets and USB behind a protocol or interface with an in-memory fake.
- A phone check looks which app is in front before every touch or key, and stops when it is not its own (`FrontApp.swift`). Android opens an incoming call on the display that was used last.
- Say what you ran and what you did not. "Builds" is not "works on the phone".

## Rules for the product

**Connection**

- Never run `adb tcpip`. It restarts adb on the phone and cuts every other connection.
- Remove only what Mirror made. Its session ids start with `4d52`, so another program's forwards and scrcpy windows stay.
- Approve a Wi-Fi network only when the user asks for it, on the Mac or on the phone.
- A session on the phone ends by itself when the Mac goes silent. Leave no forward, server file or display behind.

**Data from outside**

- Treat every byte from the network, USB or a socket as hostile. Check lengths before reading. Never force-unwrap it (`!`, `try!`, `!!`).
- Clean each received file name and use only its last part. Never overwrite a file: add " (1)".
- Open only `http` and `https` links, after the user has seen the address.
- No accounts, no server, no analytics.

**Performance**

- Publish state only when it changes. Do not add a polling loop.
- Decode video in hardware, H.265 by default. M1 and M2 cannot decode AV1 in hardware.
- On the phone, hold no wakelock and no open connection while the Mac is away.

Smoothness decides, not CPU or memory. The full table is in `PLAN.md` section 10.

| Measure | Gate |
| --- | --- |
| Animations that the Mac draws | No missed frame in 20 runs |
| Scrolling an app for 60 s on the cable | Under 0.5% of frames missed or shown twice |
| The same on 5 GHz Wi-Fi | Under 2% |
| Window open to first live frame | 700 ms on USB, 1 s on Wi-Fi |
| File speed against plain `adb push` | 95% |

## Rules for the code

- Swift 6 on the Mac: AppKit for the phone window, drag and drop and input, SwiftUI for the rest. Rust only for the link's TLS. Kotlin and Compose on Android. Java in scrcpy-server.
- Files stay under 350 lines. Generated and vendored files are exempt.
- Wire formats, state machines, transports and errors live in separate files.
- Above each binary parser, write the layout: byte offsets, sizes and byte order.
- An error says what arrived and what was expected: packet type, expected length, actual length.
- An error the user sees says what happened and what to do.

**Licences.** Mirror is MIT. Code may come from MIT, Apache-2.0 or Unlicense projects, with the notice kept: scrcpy (Apache-2.0), NearDrop (Unlicense). The app also carries Google's adb (Apache-2.0) with its notice, the Android app carries ZXing (Apache-2.0) with its licence, and the Mac app links `rustls` and AWS-LC, parts of which are ISC and BSD-3-Clause. `scripts/build-tls.sh` collects their notices. Never copy from GPL or AGPL projects, such as KDE Connect, rquickshare, BlackHole, DisableFlagSecure or SwiftMTP.

## Working with several agents

- Give each task the cheapest model that can do it well.
- The agent that checks a change is not the one that wrote it. It reports defects and does not edit the author's files.
- On a shared board, point to earlier posts by number (`#4`) instead of copying them.
- If a model runs out of quota, switch the waiting worker to another model instead of starting it again.
