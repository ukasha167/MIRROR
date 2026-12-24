import Foundation

/// The names one server session uses on the phone and in adb.
///
/// The session id (`scid`) starts with a fixed mark, so Mirror can tell its own leftovers from
/// those of a scrcpy window the user started, which uses random ids.
public struct ServerSession: Equatable, Sendable {
    /// "MR" in the upper 16 bits. The server wants a 31-bit id, and this is below that limit.
    static let mark: UInt32 = 0x4D52_0000

    public let scid: UInt32

    public init(random: UInt16 = .random(in: .min ... .max)) { scid = Self.mark | UInt32(random) }

    /// `scid` as the server prints it: 8 hex digits.
    public var id: String { String(format: "%08x", scid) }

    public var socketName: String { "localabstract:scrcpy_\(id)" }

    /// This session's own copy of the server. A server deletes its file when it starts, so two
    /// sessions that shared one file could delete it under each other.
    public var remoteFile: String { "/data/local/tmp/mirror-server-\(id).jar" }

    /// Every file `remoteFile` can name, and the shared file that older versions left behind.
    public static let remoteFilePatterns = ["/data/local/tmp/mirror-server-*.jar", "/data/local/tmp/mirror-scrcpy-server.jar"]

    /// The serial and local port when a line of `adb forward --list` is one of ours:
    /// ```
    /// SER1 tcp:51234 localabstract:scrcpy_4d52a01f
    /// ```
    public static func ownForward(_ line: some StringProtocol) -> (serial: String, port: UInt16)? {
        let fields = line.split(whereSeparator: \.isWhitespace)
        guard fields.count == 3, fields[1].hasPrefix("tcp:"), let port = UInt16(fields[1].dropFirst(4)),
              fields[2].hasPrefix("localabstract:scrcpy_"), fields[2].count == "localabstract:scrcpy_".count + 8,
              let scid = UInt32(fields[2].suffix(8), radix: 16), scid & 0xFFFF_0000 == mark else { return nil }
        return (String(fields[0]), port)
    }
}

/// Tells the phone that the Mac is still there. A server started with `client_timeout=<s>`
/// exits when it hears nothing for that long, so a dropped Wi-Fi connection cannot leave a
/// display and an encoder running on the phone.
public final class Heartbeat: @unchecked Sendable {
    /// Seconds between beats, and how long the phone waits for one.
    public struct Pace: Equatable, Sendable {
        public var interval: Int
        public var timeout: Int

        public init(interval: Int, timeout: Int) {
            self.interval = interval
            self.timeout = timeout
        }

        /// Mirror windows: the phone is awake and encoding anyway.
        public static let mirror = Pace(interval: 1, timeout: 10)
        /// Clipboard only. Each packet can wake a sleeping phone, and an orphan here costs
        /// little, so it beats less often.
        public static let clipboard = Pace(interval: 30, timeout: 90)

        public var serverArgument: String { "client_timeout=\(timeout)" }
    }

    /// One byte, message type 127. Upstream scrcpy has no such message: only our fork reads it
    /// (commit "Exit when the client goes silent").
    public static let message = Data([127])

    private let timer: any DispatchSourceTimer

    /// Beats at once, then every `pace.interval` seconds until `stop` or deinit.
    public init(_ pace: Pace, queue: DispatchQueue, send: @escaping @Sendable (Data) -> Void) {
        // Strict: App Nap delays ordinary timers of an app with no visible window.
        timer = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        timer.schedule(deadline: .now(), repeating: .seconds(pace.interval), leeway: .milliseconds(100))
        timer.setEventHandler { send(Self.message) }
        timer.resume()
    }

    public func stop() { timer.cancel() }

    deinit { timer.cancel() }
}
