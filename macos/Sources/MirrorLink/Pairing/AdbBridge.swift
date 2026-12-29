import Foundation

/// A phone in adb's list.
public struct AttachedPhone: Equatable, Sendable {
    public var serial: String
    /// `device` when it can be used. Else `offline`, `unauthorized` and others.
    public var state: String
    public var isOnCable: Bool
    public var model: String?

    public init(serial: String, state: String = "device", isOnCable: Bool = true, model: String?) {
        self.serial = serial
        self.state = state
        self.isOnCable = isOnCable
        self.model = model
    }

    /// After Wi-Fi returns, adb keeps the old address as `offline` beside the new one.
    var isUsable: Bool { state == "device" && isOnCable }

    /// Reads one answer of `track-devices-l`, for example:
    /// ```
    /// SER1                   device usb:17825792X product:cheetah model:Pixel_7_Pro device:cheetah transport_id:4
    /// 192.168.1.230:5555     offline product:cheetah model:Pixel_7_Pro device:cheetah transport_id:5
    /// ```
    static func list(_ text: String) -> [AttachedPhone] {
        text.split(whereSeparator: \.isNewline).compactMap { line in
            let fields = line.split(whereSeparator: \.isWhitespace)
            guard fields.count >= 2 else { return nil }
            func value(_ name: String) -> String? {
                fields.dropFirst(2).first { $0.hasPrefix(name) }.map { String($0.dropFirst(name.count)) }
            }
            return AttachedPhone(
                serial: String(fields[0]), state: String(fields[1]), isOnCable: value("usb:") != nil,
                model: value("model:")?.replacingOccurrences(of: "_", with: " ")
            )
        }
    }
}

/// The few things the link needs from adb. Tests use one in memory.
public protocol AdbBridge: Sendable {
    /// The whole list, now and after each change. Ends when the adb server does.
    func phones() -> AsyncThrowingStream<[AttachedPhone], any Error>
    /// Replaces the file, with mode 0600.
    func push(_ content: Data, to path: String, serial: String) async throws
    /// What `command` printed.
    func run(_ command: String, serial: String) async throws -> String
    /// A port on this Mac that leads to `port` on the phone. Gives the same one when it exists.
    func forward(to port: UInt16, serial: String) async throws -> UInt16
    func removeForward(_ localPort: UInt16, serial: String) async throws

    // Without a cable

    /// What adb finds in the network, now and after each change. Ends when the adb server does.
    func services() -> AsyncThrowingStream<[AdbService], any Error>
    /// Pairs adb with the phone that waits at `address`. Returns the name under which the phone announces itself.
    func pair(at address: String, password: String) async throws -> String
    func connect(to address: String) async throws
}
