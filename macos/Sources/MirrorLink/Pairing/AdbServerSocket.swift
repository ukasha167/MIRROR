import Foundation
import Network

/// One connection to the adb server.
///
/// Requests and texts from the server:
///
/// | Bytes  | Field  | Meaning                               |
/// | ------ | ------ | ------------------------------------- |
/// | 0 to 3 | length | 4 hexadecimal digits in ASCII         |
/// | 4 on   | text   | That many bytes                       |
///
/// After a request the server sends `OKAY`, or `FAIL` and a text. Packets of the `sync:` service:
///
/// | Bytes  | Field  | Meaning                                              |
/// | ------ | ------ | ---------------------------------------------------- |
/// | 0 to 3 | id     | `SEND`, `DATA`, `DONE`, `OKAY` or `FAIL`             |
/// | 4 to 7 | length | u32, little-endian. For `DONE` the time of the file. |
/// | 8 on   | data   | That many bytes. None after `DONE`.                  |
actor AdbServerSocket {
    static let largestSyncChunk = 64 * 1024
    private static let longestOutput = 1024 * 1024

    private nonisolated let socket: PlainSocket
    private var buffer = Data()

    init(_ endpoint: NWEndpoint) async throws {
        let socket = PlainSocket(endpoint)
        self.socket = socket
        try await socket.connect()
    }

    func ask(_ request: String) async throws {
        let bytes = Data(request.utf8)
        try socket.send(Data(String(format: "%04x", bytes.count).utf8) + bytes)
        try await readStatus()
    }

    func readStatus() async throws {
        let status = String(decoding: try await read(4), as: UTF8.self)
        switch status {
        case "OKAY": return
        case "FAIL": throw PairingFailure.adb(try await readText())
        default: throw PairingFailure.adb("the server sent \"\(status)\" in place of OKAY or FAIL")
        }
    }

    /// The answer of a service that ends with a text alone when it worked, and with `FAIL` and a text when it did not.
    func readTextOrFailure() async throws -> String {
        let start = String(decoding: try await read(4), as: UTF8.self)
        if start == "FAIL" { throw PairingFailure.adb(try await readText()) }
        return try await readText(length: start)
    }

    func readText() async throws -> String { try await readText(length: String(decoding: try await read(4), as: UTF8.self)) }

    private func readText(length digits: String) async throws -> String {
        guard digits.allSatisfy(\.isHexDigit), let length = Int(digits, radix: 16) else {
            throw PairingFailure.adb("the server sent \"\(digits)\" in place of a length")
        }
        return String(decoding: try await read(length), as: UTF8.self)
    }

    /// Everything until the server closes.
    func readToEnd() async throws -> String {
        while let more = try await socket.receive(atMost: 65536, waitingFor: "adb's output") {
            buffer.append(more)
            guard buffer.count <= Self.longestOutput else { throw PairingFailure.adb("the output is longer than 1 MiB") }
        }
        return String(decoding: buffer, as: UTF8.self)
    }

    nonisolated func writeSync(_ id: String, _ data: Data) throws {
        try socket.send(Data(id.utf8) + Self.littleEndian(UInt32(data.count)) + data)
    }

    nonisolated func writeSyncDone(modified: UInt32) throws {
        try socket.send(Data("DONE".utf8) + Self.littleEndian(modified))
    }

    func readSyncResult() async throws {
        let header = try await read(8)
        let id = String(decoding: header.prefix(4), as: UTF8.self)
        let length = header.suffix(4).reversed().reduce(0) { $0 << 8 | Int($1) }
        if id == "OKAY" { return }
        guard id == "FAIL", length <= Self.largestSyncChunk else {
            throw PairingFailure.adb("the phone sent \"\(id)\" with \(length) bytes in place of OKAY or FAIL")
        }
        throw PairingFailure.adb(String(decoding: try await read(length), as: UTF8.self))
    }

    private func read(_ count: Int) async throws -> Data {
        while buffer.count < count {
            guard let more = try await socket.receive(atMost: 65536, waitingFor: "adb's answer") else {
                throw LinkFailure.closed(waitingFor: "\(count) bytes from adb, \(buffer.count) arrived")
            }
            buffer.append(more)
        }
        defer { buffer = Data(buffer.dropFirst(count)) }
        return buffer.prefix(count)
    }

    private static func littleEndian(_ value: UInt32) -> Data {
        withUnsafeBytes(of: value.littleEndian) { Data($0) }
    }
}
