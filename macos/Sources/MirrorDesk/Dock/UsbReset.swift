import Foundation
import IOKit
import IOKit.usb

/// Resets the USB port of a phone that adb lost, which has the effect of pulling the cable and plugging it in.
/// Android sees a new connection, and adb lists the phone again after about a second.
///
/// Only one phone, and only when no other program has the device open for itself.
public enum UsbReset {
    // C macros in IOUSBLib.h and IOCFPlugIn.h, which Swift does not import.
    private static let userClient = "9DC7B780-9EC0-11D4-A54F-000A27052861"
    private static let plugInInterface = "C244E858-109C-11D4-91D4-0050E4C6426F"
    private static let deviceInterface = "3C9EE1EB-2402-11B2-8E7E-000A27801E86"

    /// True when macOS accepted the reset.
    @concurrent public static func run() async -> Bool {
        let phones = UsbPhones.debuggingServices()
        defer { phones.forEach { IOObjectRelease($0) } }
        guard phones.count == 1, let phone = phones.first else { return false }

        var plugIn: UnsafeMutablePointer<UnsafeMutablePointer<IOCFPlugInInterface>?>?
        var score: Int32 = 0
        guard IOCreatePlugInInterfaceForService(phone, uuid(userClient), uuid(plugInInterface), &plugIn, &score) == KERN_SUCCESS,
              let plugIn, let calls = plugIn.pointee?.pointee else { return false }
        defer { IODestroyPlugInInterface(plugIn) }

        var found: UnsafeMutableRawPointer?
        guard calls.QueryInterface(plugIn, CFUUIDGetUUIDBytes(uuid(deviceInterface)), &found) == S_OK, let found else { return false }
        let device = found.assumingMemoryBound(to: UnsafeMutablePointer<IOUSBDeviceInterface187>?.self)
        guard let usb = device.pointee?.pointee else { return false }
        defer { _ = usb.Release(device) }
        guard usb.USBDeviceOpen(device) == kIOReturnSuccess else { return false }
        defer { _ = usb.USBDeviceClose(device) }
        return usb.USBDeviceReEnumerate(device, 0) == kIOReturnSuccess
    }

    private static func uuid(_ text: String) -> CFUUID { CFUUIDCreateFromString(nil, text as CFString) }
}
