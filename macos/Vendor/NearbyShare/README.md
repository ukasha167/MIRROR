# NearbyShare (vendored)

Quick Share receiver code from [NearDrop](https://github.com/grishka/NearDrop), `NearbyShare/` folder, copied from `third_party/NearDrop`. License: Unlicense (see `UNLICENSE`).

Mirror's changes: `ReceivedItem.swift` cleans received file names and accepts only `http` and `https` links. `InboundNearbyConnection` calls it, ignores links that arrive before the user accepts, and hands accepted links to `MainAppDelegate.received(link:from:)` instead of opening them.

Mirror builds it as the `NearbyShare` Swift package target and supplies its own `MainAppDelegate` (`Sources/MirrorDesk/QuickShareReceiver.swift`), so there is no second menu bar icon. To update, copy the folder again from a newer NearDrop checkout, put these changes back, and rerun `swift test`.

`Protobuf/*.pb.swift` are generated, so do not copy NearDrop's: they are for an older SwiftProtobuf. Generate them again when `Package.swift` moves to a new version, with `protoc` and the `protoc-gen-swift` of that version on `PATH`:

```bash
protoc --swift_out=macos/Vendor/NearbyShare/Protobuf --proto_path=third_party/NearDrop/NearbyShare/ProtobufSource third_party/NearDrop/NearbyShare/ProtobufSource/*.proto
```
