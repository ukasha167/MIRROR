import Foundation
import IOKit
import IOKit.usb

/// What macOS sees on USB, whatever adb says: a phone without USB debugging, which adb cannot see, and one
/// with it, which adb can lose. IOKit tells each change, so nothing polls.
final class UsbPhones: @unchecked Sendable {
    struct Seen: Equatable, Sendable {
        /// A phone that draws power and offers no USB debugging.
        var charging = false
        /// A phone that offers USB debugging, so adb should list it.
        var debugging = false
    }

    /// One device on USB, as far as it matters here.
    struct Device: Equatable {
        var vendor: Int
        /// Class, subclass and protocol of each interface.
        var interfaces: [[Int]]

        private static let adb = [0xff, 0x42, 0x01]
        private static let keyboardsAndMice = 0x03
        private static let disks = 0x08
        /// USB vendor numbers of phone makers. Some also make disks and keyboards.
        private static let phoneMakers: Set<Int> = [
            0x18d1 /* Google */, 0x04e8 /* Samsung */, 0x2717 /* Xiaomi */, 0x22d9 /* Oppo, Realme */, 0x2a70 /* OnePlus */,
            0x2d95 /* Vivo */, 0x22b8 /* Motorola */, 0x0fce /* Sony */, 0x12d1 /* Huawei */, 0x339b /* Honor */,
            0x1004 /* LG */, 0x0bb4 /* HTC */, 0x0b05 /* Asus */, 0x2e04 /* Nokia */, 0x2ae5 /* Fairphone */,
        ]

        var isChargingPhone: Bool {
            Self.phoneMakers.contains(vendor) && !interfaces.contains(Self.adb)
                && !interfaces.contains { $0.first == Self.disks || $0.first == Self.keyboardsAndMice }
        }

        var offersDebugging: Bool { interfaces.contains(Self.adb) }
    }

    private let queue = DispatchQueue(label: "dev.mirror.usb")
    private let onChange: @Sendable (Seen) -> Void
    private var port: IONotificationPortRef?
    private var iterators: [io_iterator_t] = []
    private var check: DispatchWorkItem?
    private var last = Seen()

    /// A phone shows its interfaces one after the other, and adb needs a moment too.
    private static let settling = DispatchTimeInterval.seconds(2)

    /// `onChange` runs on a queue of its own, only when the answer changes.
    init(onChange: @escaping @Sendable (Seen) -> Void) { self.onChange = onChange }

    func start() {
        queue.async { [self] in
            guard port == nil, let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
            self.port = port
            IONotificationPortSetDispatchQueue(port, queue)
            for kind in [kIOFirstMatchNotification, kIOTerminatedNotification] {
                var iterator: io_iterator_t = 0
                let me = Unmanaged.passUnretained(self).toOpaque()
                let result = IOServiceAddMatchingNotification(port, kind, IOServiceMatching("IOUSBHostDevice"), { me, iterator in
                    guard let me else { return }
                    Unmanaged<UsbPhones>.fromOpaque(me).takeUnretainedValue().changed(iterator)
                }, me, &iterator)
                guard result == KERN_SUCCESS else { continue }
                iterators.append(iterator)
                // Reading the iterator to its end arms the notification.
                changed(iterator)
            }
        }
    }

    /// Call it before the last reference goes: IOKit holds none.
    func stop() {
        queue.sync {
            check?.cancel()
            iterators.forEach { IOObjectRelease($0) }
            iterators = []
            if let port { IONotificationPortDestroy(port) }
            port = nil
        }
    }

    private func changed(_ iterator: io_iterator_t) {
        while case let device = IOIteratorNext(iterator), device != 0 { IOObjectRelease(device) }
        check?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let devices = Self.devices()
            let now = Seen(charging: devices.contains(where: \.isChargingPhone), debugging: devices.contains(where: \.offersDebugging))
            guard now != last else { return }
            last = now
            onChange(now)
        }
        check = work
        queue.asyncAfter(deadline: .now() + Self.settling, execute: work)
    }

    private static func devices() -> [Device] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var devices: [Device] = []
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            guard let vendor = number("idVendor", service) else { continue }
            devices.append(Device(vendor: vendor, interfaces: interfaces(of: service)))
        }
        return devices
    }

    /// The devices that offer USB debugging. The caller releases them.
    static func debuggingServices() -> [io_service_t] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var found: [io_service_t] = []
        while case let service = IOIteratorNext(iterator), service != 0 {
            if Device(vendor: 0, interfaces: interfaces(of: service)).offersDebugging { found.append(service) } else { IOObjectRelease(service) }
        }
        return found
    }

    private static func interfaces(of device: io_service_t) -> [[Int]] {
        var children: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(device, kIOServicePlane, &children) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(children) }
        var found: [[Int]] = []
        while case let child = IOIteratorNext(children), child != 0 {
            defer { IOObjectRelease(child) }
            let triple = ["bInterfaceClass", "bInterfaceSubClass", "bInterfaceProtocol"].compactMap { number($0, child) }
            if triple.count == 3 { found.append(triple) }
        }
        return found
    }

    private static func number(_ key: String, _ entry: io_registry_entry_t) -> Int? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int
    }
}
