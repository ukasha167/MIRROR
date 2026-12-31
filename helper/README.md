# Mirror helper

A Java program that runs on the phone as the adb shell user. It listens with TLS 1.3 and speaks the protocol in `protocol/README.md`. For each session it starts one scrcpy-server from our fork, which makes the virtual display, the video and the sound.

The Dock app installs it when it pairs a phone.

| Path | What it holds |
| --- | --- |
| `src` | The helper |
| `test.sh`, `test` | Tests that need no phone |
| `test/phone` | A test client for a real phone |
| `../scripts/build-helper.sh` | Builds `build/mirror-helper.jar` |

## Files on the phone

All in `/data/local/tmp/mirror-helper/`. The helper sets the directory to mode 0700 and the files to 0600.

| File | Who writes it | What it holds |
| --- | --- | --- |
| `helper.jar` | Mac | `build/mirror-helper.jar` |
| `scrcpy-server` | Mac | `build/scrcpy-server-v5.2` |
| `mac.crt` | Mac, at pairing | The Mac's certificate, DER or PEM. This file is the pairing. |
| `phone.key`, `phone.crt` | Helper, at the first start | The phone's key (PKCS #8) and certificate (DER) |
| `shared/` | Mac, through the helper | Files that an app on the phone asked for, deleted after a day |
| `server-*.jar` | Helper | One session's copy of `scrcpy-server`, deleted when the session is up |

`scrcpy-server` has to come from our fork at commit `c893800c` or later: a stock or older one ends the session at the first message it does not know.

`adb push` replaces a file by a new one, so the Mac may push `helper.jar` and `scrcpy-server` while a helper runs.

## Commands

```
CLASSPATH=/data/local/tmp/mirror-helper/helper.jar app_process / dev.mirror.helper.Main <command>
```

Each command prints one line of JSON on standard output. It exits with 0, or with 1 and an `error`.

| Command | What it does |
| --- | --- |
| `start` | Starts the helper if none runs. It outlives the adb connection. A helper from another build, or paired with another certificate, is stopped first. Needs `mac.crt`. |
| `status` | Tells whether a helper runs |
| `stop` | Ends every session and the helper |
| `forget` | `stop`, then deletes `phone.key`, `phone.crt` and `mac.crt` |
| `look` | Tells what the phone looks like. Needs no pairing, and starts nothing. |

| Field | Type | In | Meaning |
| --- | --- | --- | --- |
| `running` | bool | every answer without `error` | A helper runs now |
| `version` | string | `running` is true | Protocol version and build, such as `1.2-3f9a0c1b2d4e` |
| `port` | number | `running` is true | TCP port. 47113 unless another program holds it. |
| `pid` | number | `running` is true | Process id |
| `certificate` | string | `running` is true | The phone's certificate, DER in base64 |
| `sessions` | number | `running` is true | Sessions it holds |
| `started` | bool | `start` | False when the helper ran already |
| `stopped` | bool | `stop`, `forget` | False when none ran |
| `error` | string | a command that failed | What happened |

```json
{"running":true,"version":"1.2-3f9a0c1b2d4e","port":47113,"pid":4242,"certificate":"MIIB...","sessions":0,"started":true}
```

`look` answers with `dpi`, and with these when Android tells them: `corner` (radius of the screen's corners), `hole` (left, top, right and bottom of the camera hole), both in pixels, and `wallpaper` (the home screen's, a JPEG in base64, at most 1080 pixels wide and 512 KiB, cut to the screen's shape). A live wallpaper has no file, so the field is missing.

An answer that is not JSON means that `helper.jar` is not on the phone.

Pairing: push the three files, run `start`, and save `certificate`. After a new `mac.crt`, run `start` again.

## What the protocol leaves open

- A control connection drives one session: the one of its last `OpenSession`. A second session needs a second control connection. After `SessionEnded` the connection may open another.
- When an `OpenSession` resumes a session, only its id counts. The size, codec, bit rate and app stay as they were.
- `OpenHome` runs `cmd activity start-activity` for `dev.mirror.companion/.home.HomeActivity` on the session's display. The name is fixed in `HomeLauncher.java`. The address `mirror-home:<display id>` gives each display its own Mirror Home. An `OpenHome` that comes before the display exists waits for it. One start runs at a time for each session, and one that takes over 5 s is ended and answered with `failed`.
- Task messages use calls that Android's SDK does not show (`Hidden.java`, `AndroidTasks.java`), tried on Android 17 only. When one is missing, the answer is `notSupported`.
- Each task request reads the list of the session's display again. A task that is not on it at that moment is refused.
- Android keeps a picture of a hidden app only if someone took it before. So the helper takes one of each visible app before Home, before an app starts from the Mac, before a switch and for each list. Home and the app wait for it 250 ms at most. The helper itself keeps no picture and writes none to a file.
- When a session ends, its apps move to the phone's own display, behind everything there, and keep running. Then the display closes. Without this, Android would put them in front. The display waits for it 1 s at most. A session whose scrcpy-server died has no display left, and Android puts its apps in front.
- The screen messages use hidden calls too (`AndroidScreen.java`, `AndroidBack.java`, `AndroidData.java`), tried on Android 17 only. The space for bars belongs to each app's task, and Android takes it back when the helper ends. The helper listens to Android's news about tasks only while a session is open.
- The page of the Android app (`MacPage.java`, `AndroidPage.java`) gets the Mac's name and state over a binder that the app passes to the helper, and its buttons come back the same way. When the app asks and no Mac is connected, the helper looks once whether the Mac's last address still answers with the same hardware address: that is "Nearby".
- The status costs two short processes a minute while a session is open, and none without one.
- The sound follows the device in use (`SessionSound.java`): the Mac from the start and after a click, a key or a scroll, the phone after a touch on its own unlocked screen. The helper waits for that touch at the touch screen's device file, where it learns that a finger is there and not where. Alarms, ringtones and calls never leave the phone. Before Android 15 the sound stays on the Mac.
- When a session ends or its Mac is silent for 10 s, the helper pauses what the Mac played. A sound without a media session cannot be paused and goes on, on the phone.
- Mirror Keyboard (`SharedKeyboard.java`) is selected from the start of a session and after a click, a key or a scroll. The user's own keyboard comes back after a touch on the phone's own screen, locked or not, when a text field opens on another display, and when the last session ends. The helper enables Mirror Keyboard only for that time. If the helper is killed, the keyboard sees it and selects the one before it. Before Android 15, or in a session without sound, nobody waits for the touch: then the text field brings the user's keyboard back.
- `CloseSession` for an id the helper does not hold is answered with `SessionEnded`.
- `parameterSets` and `data` are H.264 or H.265 in Annex B format. PCM is 48 kHz stereo, signed 16-bit, little-endian. `setup` for Opus is its `OpusHead`.
- `VideoFrame.timeUs`, `AudioPacket.timeUs` and `Pong.phoneTimeUs` are the same clock.
- When the phone cannot capture sound, `AudioConfig` arrives with codec `none`.
- PCM that has been silent for 1 s (every sample within -1 to 1) is not sent. The next packet with sound arrives whole, and the time stamps show the gap.
- `SetBitRate` changes the running encoder, within 2 to 24 Mbit/s. `LinkReport.bitRate` is the rate the encoder has now. It obeys a lower rate at once and needs a few seconds to fill a much higher one.
- `RequestKeyFrame` takes about 40 ms while the picture moves. A still picture gives the encoder nothing to encode, so it starts again, which takes about 270 ms.
- `SetVideoPaused` stops the encoder. The display, its apps and the sound go on. The first messages after a pause are `VideoConfig` and a key frame. A new video connection starts unpaused.
- After 10 s of silence picture and sound stop, until a video or sound connection is back.
- While a session with sound is open, the phone's speaker plays nothing, also during a pause.
- The helper closes TCP without a TLS `close_notify`.
- At most 8 connections may be in their handshake, 6 from one address. All addresses of the phone itself, USB included, count as one. A new connection ends the oldest unfinished one. When the phone's own places are full, one more from an app is closed.
- Connections over mobile data, over a VPN or at a public address, IPv6 included, are closed before TLS. The Mac has to use the phone's private or link-local address.
- The helper asks the Android app to announce it with Bonjour as `_mirror-link._tcp`, with its port (`Announcer.java`, `AnnounceChannel.java`). The name is always "Mirror", because everybody in the network can read it. When Android ends the app, the helper asks again after 2 s, and after a longer pause each time that follows. Without the app nothing is announced, and the Mac finds the phone at its last addresses. Not tried on a phone yet.
- Drags start and end at an activity of the Android app with 2 x 2 pixels, in a task of its own in the corner of each display (`AndroidCorner.java`). Android 17 lets the first app that starts after it cover it, so the helper raises it once. The task lists leave it out.
- The helper reads and writes the phone's clipboard as the shell user, which Android allows in the background. It listens only while a Mac asks for it. A copy with files goes through the Android app, because only an app can let others read its files.
