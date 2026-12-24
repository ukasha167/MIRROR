# Mirror helper

A Java program that runs on the phone as the adb shell user. It listens with TLS 1.3 and speaks the protocol in `protocol/README.md`. For each session it starts one scrcpy-server from our fork, which makes the virtual display, the video and the sound.

Status: draft. Nothing in the released app uses it yet.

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
| `server-*.jar` | Helper | One session's copy of `scrcpy-server`, deleted when the session is up |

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

| Field | Type | In | Meaning |
| --- | --- | --- | --- |
| `running` | bool | every answer without `error` | A helper runs now |
| `version` | string | `running` is true | Protocol version and build, such as `1.0-3f9a0c1b2d4e` |
| `port` | number | `running` is true | TCP port. 47113 unless another program holds it. |
| `pid` | number | `running` is true | Process id |
| `certificate` | string | `running` is true | The phone's certificate, DER in base64 |
| `sessions` | number | `running` is true | Sessions it holds |
| `started` | bool | `start` | False when the helper ran already |
| `stopped` | bool | `stop`, `forget` | False when none ran |
| `error` | string | a command that failed | What happened |

```json
{"running":true,"version":"1.0-3f9a0c1b2d4e","port":47113,"pid":4242,"certificate":"MIIB...","sessions":0,"started":true}
```

Pairing: push the three files, run `start`, and save `certificate`. After a new `mac.crt`, run `start` again.
