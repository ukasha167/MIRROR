# Mirror link protocol, version 1.22

The Mac and the helper on the phone talk over this protocol. `link.json` is the source: `generate.py` writes the Swift and Java types from it. Nobody edits the generated files.

| Path | What it holds |
| --- | --- |
| `generate.py`, `generator/` | Checks `link.json` and writes the files below. `--check` exits 1 when one is out of date. |
| `../macos/Sources/MirrorLink` | Swift codec, with the generated types in `Generated/` |
| `java/dev/mirror/link` | Java 11 codec for the helper and the Android app. `LinkMessages.java` is generated. |
| `golden.txt` | One generated sample frame per message. The Swift and Java tests both read it. |
| `test.sh` | Runs `generate.py --check` and the Java tests. The Swift tests run with `swift test`. |

Status: draft. Nothing in the released app uses it yet.

## Connections

- TLS 1.3 over TCP. Each side presents a certificate and accepts exactly one from the other: the one saved at pairing. A wrong certificate ends the TLS handshake, before any message is read.
- The helper listens. The Mac connects.
- The helper refuses connections over mobile data, over a VPN and at a public address. The Mac uses the phone's private or link-local address.
- One TCP connection per channel: `control`, then `video` and `audio` for an open session. A full video queue cannot delay a touch. `files` stands alone and belongs to no session.
- The first message on each connection is `Hello`. It names the channel. On `control` and `files` its `session` is all zeros. On `video` and `audio` it is the id of an open session.
- The helper answers with `Welcome`, or with `Failure` and a close.
- `Hello`, `Welcome` and `Failure` travel on every connection, so their channel in `link.json` is `any`. Before `Welcome` no other known message is accepted.
- The codec does not remember the order of messages. The code that owns a connection refuses a second `Hello` or `Welcome`.
- A connection that has not sent a complete `Hello` within 5 s is closed.

## Frame

Every number is big-endian.

| Bytes | Field | Meaning |
| --- | --- | --- |
| 0 to 1 | type | `u16`, from `link.json` |
| 2 to 3 | flags | `u16`. Bit 0: a reader that does not know this type may skip it. Other bits are 0 and are ignored. |
| 4 to 7 | length | `u32`, bytes of payload that follow |
| 8 on | payload | The fields in the order of `link.json`, with no padding |

| Field type | Layout |
| --- | --- |
| `u8`, `u16`, `u32`, `u64` | 1, 2, 4 or 8 bytes |
| `bool` | 1 byte, 0 or 1. Any other value is an error. |
| an enum | 1 byte. A value that is not in the list is an error. |
| `id` | 16 bytes, a random UUID. A reader accepts any 16 bytes. |
| `string` | `u16` length, then that many bytes of UTF-8 |
| `bytes` | `u32` length, then that many bytes |

## Limits

The reader checks the header before it reserves memory for the payload: first `length`, then type, side and channel. The limit also holds for a message that is skipped.

| When | Largest payload |
| --- | --- |
| Before `Welcome`, and any `Hello`, `Welcome` or `Failure` that is written | 4 KiB |
| `control` | 1 MiB |
| `video` | 8 MiB |
| `audio` | 64 KiB |
| `files` | 4 MiB and 4 KiB: one block and its fields |

A payload may be longer than its known fields: a newer minor version added fields at the end, and the reader ignores them. A payload that is too short, a type from the wrong channel, and a type from the wrong side are errors. The reader closes the connection after an error. The helper sends `Failure` first.

## Versions

- Same `major`: both sides work together. The lower `minor` decides which messages are used.
- Different `major`: the helper sends `Failure` with `unsupportedVersion`. The Mac installs the helper it carries and starts it.
- A new optional message sets flag bit 0. Its `since` in `link.json` is the minor version that added it, and the generated code sets the flag from that. The flag does not excuse a known type from the wrong side or channel. No message of 1.0 sets it. A change that old readers cannot skip raises `major`.

## Session

A session is a virtual display with its apps, an encoder and the sound capture. It has a random id made by the Mac and does not belong to a connection.

1. The Mac sends `OpenSession`. The helper makes the display and answers `SessionOpened`.
2. The Mac opens `video`, and `audio` if it asked for sound. The helper sends `VideoConfig` and a key frame first.
3. While a session is open the Mac sends `Ping` every 500 ms and the helper answers each with `Pong`. With no session open there are no pings, so an idle phone can sleep.
4. `CloseSession` ends the session at once.

| Silence | What happens |
| --- | --- |
| Mac hears nothing for 700 ms after a due `Pong` | The Mac shows a weak signal |
| Mac hears nothing for 2 s | The Mac shows "Reconnecting" and tries every known path |
| Helper hears nothing for 10 s | The helper stops the encoder and the sound, and closes the session's connections |
| Helper hears nothing for 70 s | The helper releases the display and ends the session |

**Resume and switching networks.** The Mac opens a new `control` connection on any path and sends `OpenSession` with the same id. The helper answers `SessionOpened` with `resumed` set. New `video` and `audio` connections replace the old ones: the helper starts the new one with `VideoConfig` and a key frame, then closes the old one. The old `control` connection closes as soon as the new one resumes the session, before that key frame. The Mac shows the old picture until that key frame is decoded.

If the helper no longer holds the id, it opens a new display, and `resumed` is false.

One helper holds at most 8 sessions.

A control connection drives one session: the one of its last `OpenSession`. `Ping`, `SetBitRate`, `RequestKeyFrame`, `SetVideoPaused`, `OpenHome`, `ScrcpyControl` and the messages about tasks and the screen count for that session. The Mac opens one control connection for each window.

## Mirror Home

New in 1.1. `OpenHome` brings Mirror Home, the launcher in Mirror's Android app, to the front of the session's display. The helper answers each one with `HomeResult`, or several with one when they arrive while Home still opens.

| `outcome` | Meaning | What the Mac does |
| --- | --- | --- |
| `opened` | Android started it | Nothing |
| `notInstalled` | The phone has no Mirror app, or one without Mirror Home | Shows its own launcher |
| `failed` | Android refused. `detail` says why. | Shows its own launcher |

The Mac sends `OpenHome` when the display is new and no app was asked for, and when the user presses Home. A resumed session keeps what is on its display. A helper of version 1.0 would skip the message without an answer, so the Mac reads `Welcome.minor` first and does not send it.

## Size of the display

New in 1.3. Sizes are in pixels. `dpi` is Android's density: 160 means one pixel for each dp.

- `PhoneScreen` is the phone's own screen, upright. The helper sends it on the control channel right after `Welcome`, to a Mac of version 1.3 or later. It is missing when the helper cannot read the size. The Mac makes a display of the same shape from it.
- `ResizeDisplay` gives the session's display another size and density. The limits are those of `OpenSession`. The apps stay open and Android gives them the layout for the new width. A `VideoConfig` with the new size and a key frame follow, except when only the density changed: then the picture goes on.
- The Mac sends it once the user stops dragging. Each new size starts the encoder again.
- A helper of version 1.2 would skip `ResizeDisplay`, so the Mac sends it scrcpy's own resize message, which keeps the density.

## App Switcher

New in 1.2. A task is an app that is open on the session's display, or one that was used on the phone's own screen. Mirror Home is not in the list. `bringToFront` moves an app from the phone's screen to this display, and `end` ends it wherever it is. The Mac chooses each `request` number and the answer repeats it, so an answer that comes late is known as such.

| The Mac sends | The phone answers |
| --- | --- |
| `ListTasks` | One `TaskInfo` for each app, the one in front and then the one used last first, then `TaskList` with their `count` |
| `GetTaskPicture` | `TaskPicture`, or `TaskResult` when it cannot |
| `TaskCommand` | `TaskResult` |

| `outcome` | Meaning | What the Mac does |
| --- | --- | --- |
| `done` | Android did it | Nothing |
| `notOnDisplay` | The task is gone, or it belongs to another program's display. The Mac may not reach those. | Takes the card away |
| `notSupported` | This Android version lacks the calls | Shows its own list of apps over adb |
| `failed` | Android refused. `detail` says why. | Asks for the list again |

- `TaskPicture` holds a JPEG of at most 48 KiB and an icon as PNG of at most 20 KiB. The Mac asks for the next one when the last one is here, so a ping waits behind one picture at most.
- `jpeg` is empty, with `width` and `height` 0, for an app that blocks screenshots and for one that Android has no picture of. `hasPicture` in `TaskInfo` says so before. `icon` may be empty too.
- There is no message for the background. `OpenHome` covers an app and it keeps running. When a session ends, the helper sends its apps to the background of the phone.
- A helper of version 1.1 would skip these messages without an answer, so the Mac reads `Welcome.minor` first and does not send them.

## Screen

New in 1.4. These messages are about the session's display. A helper of version 1.3 would skip those from the Mac, so the Mac reads `Welcome.minor` first and does not send them.

- **`FrontApp`** names the app that the display shows. The helper sends it when the session opens or resumes, and after each change. Between two apps nothing may be visible for a moment, and that is not sent. On Mirror Home `task` is 0 and `app` and `label` are empty. `hidesTopBar` and `hidesBottomBar` are set while the app asks Android to hide the status bar or the navigation bar, as games and films do.
- **`ReserveBars`** keeps space free for the bars that the Mac draws, in pixels of the display. Every app there gets it, also one that starts later, and Android tells the app about it as it does with its own bars. The Mac sends it again after each `ResizeDisplay`, because the density may differ. 0 and 0 gives the space back. A bar has at most 1000 pixels.
- **`BarsReserved`** answers each `ReserveBars`. With an `outcome` other than `done` the apps use the whole display. An app that leaves the display loses the space at once.
- **`CheckHidden`** asks whether the app in front blocks screenshots. Android draws such a screen black on this display. The Mac asks when the picture turns black, because Android reports no change. The answer is `HiddenResult`, with `task` 0 and `hidden` false on Mirror Home.
- **`GoBack`** goes back without a key press. Android drops keys and touches on a hidden screen, and this works there too. On other screens the Mac sends the Back key. The answer is `BackResult`.
- **`OpenOnPhone`** moves an app from this display to the front of the phone's own screen, with its state. The answer is `OpenedOnPhone`. A locked phone shows it after the unlock.
- **`AppOnPhone`** says that the app in front of this display was opened on the phone's own screen. An app has one task, so Android takes it away from here. `icon` is a PNG of at most 20 KiB and may be empty. `task` 0 with empty texts says that the phone does not show it any more. It is not sent for an app that the Mac itself sent there with `OpenOnPhone`.
- **`PhoneStyle`** is how the phone's own bars and its back arrow look. The helper sends it when the session opens or resumes, and after a change, at most a minute late.
- **`PhoneStatus`** is for the status bar. The helper sends it when the session opens or resumes, and after a change. It looks for one when Android reports the battery, and once a minute.

| Field of `PhoneStatus` | Meaning |
| --- | --- |
| `battery` | 0 to 100, or 255 when it is not known |
| `wifi`, `mobile` | 0 to 4, or 255 without a connection of this kind |
| `clock24` | True for 16:42, false for 4:42 |
| `timeZone` | The phone's time zone, such as `Europe/Berlin`. Empty when it is not known. |

| Field of `PhoneStyle` | Meaning |
| --- | --- |
| `textScale` | The size of text that the user chose, in per cent. 100 is Android's own, and 0 means not known. |
| `batteryPercent` | The battery has its number in it |
| `backArrow`, `backDisc` | The colours of the back arrow and of the disc under it, from the phone's theme, as ARGB. 0 means not known. |

## Apps and Mac Home

New in 1.5. Gives the Mac the phone's launchable apps, their icons, and a way to launch a specific component and profile onto the session's display. Private Space profiles are excluded. A helper of version 1.4 would skip these messages without an answer, so the Mac reads `Welcome.minor` first and falls back to Mirror Home on the phone.

| The Mac sends | The phone answers |
| --- | --- |
| `ListApps` | One `AppEntry` per launchable app, then `AppList` with their `count` and the shape of the phone's icons |
| `GetAppIcon` | `AppIcon` with a square PNG up to 64 KiB and the ARGB `startColor` of the app's start screen (0 when unknown) |
| `LaunchApp` | `LaunchResult` after asking Android to start `(component, profile)` on the display |

- `component` is `"package/class"`. `profile` is Android's user id (0 for the owner, higher for a work or clone profile, marked with `work = true`).
- `iconCorner` is the radius of an icon's corners in thousandths of its side: 500 is a circle. An icon comes as a full square, and the Mac cuts it to this shape.
- `iconHash` changes when the app updates and when the phone turns dark or light, so the Mac downloads only icons it does not already have cached.
- `AppsChanged` tells the Mac that apps were installed, removed, updated, or suspended so it can send `ListApps` again.

### Uninstalling

New in 1.7. A helper of version 1.6 would skip these messages, so the Mac does not send them there.

| The Mac sends | The phone answers |
| --- | --- |
| `CheckUninstall` | `UninstallResult`: `done` when the user may uninstall the app, `failed` for an app that is part of the phone's system. Nothing changes. |
| `UninstallApp` | `UninstallResult` after Android uninstalled the app for `profile`, with its data. `detail` holds Android's words when it refused. |

The Mac sends `UninstallApp` only after the user has confirmed it for this app. `AppsChanged` follows by itself.

### Back while the user swipes

New in 1.13. With an older helper the Mac sends the Back key when the user lets go.

- **`BackGesture`** is one step of a swipe back from an edge. An app that animates its own way back follows it and shows its previous screen. For other apps nothing moves until the end.
- `begin` asks Android what Back would do in the app in front, and `move` says how far the swipe is. `end` goes back, and `stop` takes it all back.
- `x` and `y` are the place of the fingers in pixels of the display. `progress` goes from 0 to 65535, the whole way across. `goesBack` says whether letting go now goes back.
- The answer to `end` is `BackResult`. When it is not `done`, nothing went back, and the Mac sends the Back key. `begin` brings `BackTarget`, and `move` and `stop` get no answer.
- **`BackTarget`** says whether Back leads to the screen before this one in the same app, and Android would show it. The Mac then draws it from a picture that it kept. False for an app that handles Back itself, for the last screen of an app, and when nothing can go back.
- **`AppDepth`** says how many screens (activities) the app in front has open, after each change. When the number grows, the Mac keeps its last picture of the screen that is covered now.
- The helper cancels a swipe when the connection is lost or changes. An `end` that comes after that still goes back.

## Fingerprints

New in 1.8. An older Mac skips it.

- **`ConfirmOnPhone`** says that the app in front asks for a fingerprint or a face, and with `asks` false that this is over. Android shows the question on the phone's own screen, which may be off. A question for the PIN alone brings no message.

## Touchpad

New in 1.9. An older helper gets the scroll as a finger that drags, in `ScrcpyControl`.

- **`TouchpadScroll`** is one step of a scroll with two fingers. The helper gives it to scrcpy-server, which drags one finger over the display. The finger may leave the display. It does not use Android's own events for touchpads, because Google Maps and Photos zoom with those.
- `x` and `y` say where the pointer is, in a picture of `width` by `height`. They count for `begin` and `stop`.
- `dx` and `dy` say how far the content moves with this step, right and down, in 1/256 of a pixel. They are signed: two's complement in the `u32`.
- With `begin`, `dx` is the distance that apps ignore before they scroll (Android's touch slop), so that the content follows from the first step. The server adds it in the direction of that step, before the time that counts for a fling.
- `timeMs` is when the Mac saw the fingers move, on the Mac's own clock since its start. The server keeps the distances between the times, so the network does not change the speed of a fling.
- `stop` ends a scroll without a fling. With no scroll open, it stops a list that still flings, because the fingers rest on the touchpad.
- **`TouchPair`**, new in 1.10, puts two fingers on the display for a pinch or a rotation. Both move in one event, so the middle between them does not shake. `stop` cancels them. An older helper gets two fingers in `ScrcpyControl`.

## Typing

New in 1.11. While a text field on the session's display is in use, the Mac's own text input works on it, and Mirror Keyboard on the phone does the changes. An older helper never sends `TextField`, so the Mac sends none of this and types with `ScrcpyControl`.

- **`TextField`** says which text field is in use, after each change. `kind` is `none` when there is none, or when the app wants keys only. `field` is another number for each field.
- `text` holds up to 1000 UTF-16 units before the selection, the first 2000 of the selection and up to 200 after it. `selectionStart` and `selectionEnd` count in it. All positions count UTF-16 units. For a `password` the text is empty.
- `sequence` is the number of the last `EditText` or `PressKey` that the phone has done. The Mac ignores an answer from before its last change, for 1.5 s at most.
- `marked` is false once the text that an input method still works on is over, also when the app ended it.
- **`TextCaret`** is where the caret stands, in pixels of the display. Candidate windows open there. Some apps never tell it.
- **`EditText`** changes the text. `length` units, from `before` units left of the caret, go away first. Then `insert` puts `text` in place of the marked or selected text, and `mark` does the same with text that stays marked, with the caret `caret` units into it. `unmark` keeps the marked text as it is.
- **`PressKey`** presses and releases a key by Android's number, with Android's modifiers. It goes the same way as the text, so the two cannot overtake each other.
- Between two fields there is none for a moment. The phone holds what arrives then for a second, and drops it when no field opens.

## Hardware keyboard

New in 1.12, for shortcuts, games and apps that want keys only. The helper gives the session's display a keyboard that Android takes for a real one (UHID), so an app sees when a key goes down and when it goes up.

- **`HardKeyboard`** says that it is there. The helper sends it when the session opens or resumes. An older helper never does, nor does one on Android 14 or on a phone that refuses such a keyboard. Then the Mac sends keys with `ScrcpyControl`.
- **`HardKeys`** names all keys that are down now, 6 at most, as usages of HID page 7 from 4 to 101. In `modifiers`, 1 is Control, 2 is Shift and 4 is Alt. The Mac sends it after each change, and again with each repeat of a held key.
- `capsLock` is the state on the Mac. The helper presses Caps Lock on the phone before the next key when the two differ.
- Android repeats a held key by itself. So the helper lets go of all keys after 1 s without a message from the Mac, when the control connection closes and when another one takes over.

## Wallpaper

New in 1.6. The Mac draws Home on the phone's wallpaper. `GetWallpaper` asks for it, with the `known` number of the one that the Mac has, or 0. The answer is `PhoneWallpaper`:

| `changed` | `jpeg` | Meaning |
| --- | --- | --- |
| false | empty | The Mac has the current one, or the phone could not read it. The Mac keeps what it has. |
| true | a JPEG of at most 512 KiB, cut to the screen's shape | A new one |
| true | empty | A live wallpaper, which has no picture |

`number` is Android's own and changes with each new wallpaper. 0 means that Android did not tell it, and then the picture comes each time. The Mac asks when a session opens or comes back, and after each `PhoneStyle`, because Android makes its colours from the wallpaper. A helper of version 1.5 would skip the message, so the Mac does not send it there and reads the wallpaper over the cable only.

## Rate control

The helper sends `LinkReport` once a second while video runs. The Mac decides and sends `SetBitRate`, between 2 and 24 Mbit/s. When the oldest queued frame is over 250 ms old, the helper drops the queue and sends a key frame.

## Input

`ScrcpyControl` carries one scrcpy control message unchanged, and `ScrcpyDevice` one device message. M3 replaces them with Mirror's own input messages.

## Drags, copies and recent files

New in 1.15. These messages belong to no session, so they work without a window. The helper answers the `control` connection that sent one of them last. Files are named first and move later, when somebody asks for them.

**From the Mac to an app.** `ShareFile` names one file: a random id, a name without a path, its MIME type, and its size, or all ones when nobody knows it. The message that uses the files follows and tells how many of them it takes, 100 at most.

| Message | What it does |
| --- | --- |
| `PrepareDrag` | The next touch in the corner of the display, at 1, 1, starts a drag of Android's with these files |
| `SetClipboard` | Text, HTML or files for the phone's clipboard. Text may have 400,000 bytes. |

When an app opens a file, the helper sends `WantFile` and the app waits, 10 minutes at most. The Mac sends the file on the `files` channel after `OpenShared`, or answers `FileUnavailable`.

`DragState` tells how a drag goes: `ready` for the touch, `started`, and then `accepted` or `refused` after the finger went up. `failed` ends it at any time. The Mac sends the touches as `ScrcpyControl`: down at 1, 1, moves over the app, up. To take a drag back it goes up at 1, 1.

**From an app to the Mac.** `PhoneItem` names one file, as `ShareFile` does. The Mac gets it with `FetchFile`.

| Message | When |
| --- | --- |
| `PhoneDrag` | An app on the display starts a drag, or it ends |
| `PhoneDragTaken` | The finger went up at 1, 1, so the drag is the Mac's. It holds the text and the number of files. |
| `PhoneClipboard` | Somebody copied something on the phone, after `WatchClipboard`. Never what the Mac sent, and never what an app marked as sensitive. |

**Recent files.** `ListRecents` gives one `RecentFile` for each of the newest photos, videos and downloads, then `RecentList`. `GetThumbnail` gives a `Thumbnail`, a JPEG or nothing. A file keeps its id until it changes.

**After a transfer.** `ShowSaved` opens a file of the Download folder on a display, or offers it to other apps. `ShowProgress` is what the phone's notice says. A `total` of 0 takes the notice away.

`ShowDownloads`, new in 1.16, opens the Download folder on a display. A helper of version 1.15 would skip it without an answer, so the Mac reads `Welcome.minor` first and tells the user to connect the cable once.

## The app on the phone

New in 1.22. An older side skips all three.

- **`AboutMac`** goes from the Mac once on each connection without a session. It holds the Mac's name from System Settings, which the phone's app and its share sheet show.
- **`PhoneGives`** says that the user sent something from the phone's app or share sheet. `files` counts the `PhoneItem` messages right before it, as in `PhoneDragTaken`. The Mac fetches them into Downloads. `text` is UTF-8 and goes to the Mac's clipboard. Both may come together.
- **`PhoneForgets`** says that the user ended the pairing on the phone. The helper deletes its keys and stops right after it. The Mac forgets the phone too.
- "Disconnect" on the phone needs no message of its own: each session ends with `stoppedOnPhone`. The Mac opens no new one until its user asks.

## Quick Settings

New in 1.17. Lets the Mac read and toggle the phone's quick settings while the phone stays locked. A helper of version 1.16 would skip these messages without an answer, so the Mac reads `Welcome.minor` first.

| The Mac sends | The phone answers |
| --- | --- |
| `GetQuickSettings` | `QuickSettingsState` with the current state of Wi-Fi, Bluetooth, Do Not Disturb, flashlight, brightness and media volume |
| `SetQuickSetting` | `QuickSettingsState` after applying the change |

- For toggles (`wifi`, `bluetooth`, `doNotDisturb`, `flashlight`): `0` is off, `1` is on, and `255` means unknown or unavailable.
- For sliders (`brightness`, `volume`): `0` to `100` in per cent, and `255` means unknown or unavailable.
- `SetQuickSetting` with a value outside those ranges (`> 1` for a toggle, `> 100` for a slider) is a protocol error (`malformedMessage`).

## Notifications, media, calls and Live Updates

New in 1.18. These messages belong to no session, so they work without an open phone window. A helper of version 1.17 skips `WatchContinuity` and the command messages, so the Mac checks `Welcome.minor` first.

- **`WatchContinuity`** turns streaming on or off. When `on` is true, the helper binds Mirror's Android app and sends current notifications, active Live Updates, incoming calls and, last, media playback. That `NowPlaying` ends the list, also when nothing plays: a key that did not come before it is gone from the phone.
- **`PhoneNotification`** describes an alert, incoming call (`kind = call`) or Live Update (`kind = liveUpdate`). `actions` lists up to 3 non-reply button labels separated by `\n`. `progress` is 0 to 100 or 255 when absent. `icon` is a PNG of at most 32 KiB. `redacted` is true when Android hid sensitive content (such as an unapproved OTP notification). `quiet` is true when the phone itself made no sound for it.
- **`NotificationRemoved`** removes a previously posted notification, call banner or Live Update by `key`.
- **`NotificationReply`** sends inline RemoteInput text for `key`.
- **`NotificationAction`** invokes non-reply action `index` (0 to 2) for `key`.
- **`DismissNotification`** dismisses `key` on the phone (two-way dismiss).
- **`OpenNotification`** opens `key`'s intent on `display` (or on the phone when `display` is 0).
- **`NowPlaying`** reports the active media session (`active = false` clears it). `artwork` is JPEG or PNG of at most 64 KiB.
- **`MediaCommand`** sends `play`, `pause`, `toggle`, `next` or `previous` to the phone's active media controller.
- **`SeekMedia`**, new in 1.21, moves the song to `positionMs`. A player that cannot do that stays where it is, and the phone sends `NowPlaying` again with the true place. An older helper skips the message.
- **`CallCommand`** sends `decline` or `silence` for an incoming call `key`. The helper stops the ringer itself, as the volume key does, and leaves the ringer volume alone. An app that rings by itself, such as WhatsApp, has its own player muted.

### A call on the Mac

New in 1.19. An older helper cannot do it, and the Mac app brings its own helper to the phone.

- **`AnswerCall`** answers the ringing call `key` and brings its sound to the Mac. In a call that is answered already it brings only the sound, so the Mac sends it again after a new connection.
- **`HangUpCall`** ends the call.
- **`CallState`** follows: `connecting`, then `talking` when both voices flow, then `ended`. `failed` means that the phone did not answer or gives nobody the sound. The call itself may go on, on the phone.
- **`CallerVoice`** and **`MacVoice`** carry sound, 16-bit little-endian PCM, one channel, 16 kHz, 20 ms in each message, at most 4,096 bytes. The helper drops what comes too late instead of queueing it.
- When the connection breaks, the helper lets go of the sound after 5 s, and the call goes on at the phone's own microphone and earpiece.

## Files

New in 1.14, on the `files` channel. A helper of version 1.13 refuses the channel, so the Mac reads `Welcome.minor` on `control` first.

A transfer is one dropped file or folder with everything in it. The Mac makes its id from the item's path, so a transfer goes on after Mirror was closed too. The phone collects the files in a hidden folder, and the whole item appears in Download at the end, under a free name.

| The Mac sends | The phone answers |
| --- | --- |
| `OpenTransfer`, first and once on each connection | `TransferOpened`. `resumed` is true when the phone holds something of it. `savedName` is not empty when the item is in place already. |
| `OfferFile` | `FileHeld`: `complete`, or the SHA-256 of each block it holds, 32 bytes each. `FileResult` when it refuses. |
| `FileBlock` | `BlockSaved`, or `FileResult` |
| `FinishFile` | `FileResult` |
| `MakeFolder`, for a folder without files | `FileResult` |
| `FinishTransfer` with the number of files | `TransferFinished` with the name the item got |
| `DropTransfer` | Nothing. The phone deletes what it keeps of the transfer and closes. The finished item stays. |

- `path` starts with the item's own name and has `/` between names: `Trip/day 1/a.jpg`. The Mac cleans the names: at most 240 bytes each, none of `"*/:<>?\|`, no control characters. Two names in one folder must differ in more than upper and lower case.
- A block has 4 MiB (4,194,304 bytes), and the last one of a file has the rest. Block `index` starts at `index` x 4 MiB. `hash` is the SHA-256 of `data`.
- The Mac compares the hashes in `FileHeld` with its own file and goes on at the first block that differs. A block cuts off everything behind it. So blocks go in order, without a hole.
- The Mac may send ahead without waiting, for example many small files. It has to read the answers meanwhile. At most 1024 files may be open.
- `FileResult` other than `done` ends that file only. The phone ignores what still arrives for it.
- **After a lost connection** the Mac opens the same transfer on any path and offers every file again that the phone has not confirmed. A new connection ends the old one of the same transfer.
- After `TransferFinished` the Mac sends `DropTransfer`. If the answer got lost, `savedName` tells the Mac on the next connection. A `savedName` for a transfer that this run never finished is an older copy: the Mac drops it and starts again.
- The phone closes a connection that is silent for 60 s, and deletes a transfer that nobody opened for 7 days.

Since 1.15 the channel also carries files for apps, and files to the Mac:

- `OpenShared` takes the place of `OpenTransfer` for a file that an app wants. Its id is the one of `ShareFile`. The phone keeps the file out of the user's sight and deletes it after a day.
- `FetchFile` asks for a file of the phone from `offset` on. The answers are `FetchStarted` with the same offset, `FetchData` in parts of 1 MiB at most, and `FetchEnded` with the SHA-256 of the whole file, or why it failed. After a lost connection the Mac asks again from where it is.

| `outcome` | Meaning |
| --- | --- |
| `done` | It worked |
| `badName` | Android does not take the name |
| `noSpace` | The phone has too little room. It keeps 64 MiB free. |
| `badBlock` | Wrong length, wrong place or wrong hash. The Mac offers the file again. |
| `failed` | `detail` says why |
