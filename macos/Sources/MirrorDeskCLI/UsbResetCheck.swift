import Foundation
import MirrorDesk
import MirrorLink

/// Resets the USB port and waits until adb lost the phone and listed it again.
func usbResetCheck(_ adb: AdbServer) async {
    let limit = Duration.seconds(10)
    let start = ContinuousClock.now
    let timeout = Task {
        try await Task.sleep(for: limit)
        fail("adb did not list the phone again within \(limit)")
    }
    var isReset = false, isGone = false
    do {
        for try await list in adb.phones() {
            let isThere = list.contains { $0.isOnCable && $0.state == "device" }
            if !isReset {
                guard isThere else { fail("no phone on the cable") }
                isReset = true
                guard await UsbReset.run() else { fail("macOS refused the reset, or more than one phone is on USB") }
            } else if !isThere {
                isGone = true
            } else if isGone {
                timeout.cancel()
                return print("PASS: adb lists the phone again after \(Int((ContinuousClock.now - start) / .milliseconds(1))) ms")
            }
        }
        fail("the adb server ended")
    } catch { fail(describe(error)) }
}
