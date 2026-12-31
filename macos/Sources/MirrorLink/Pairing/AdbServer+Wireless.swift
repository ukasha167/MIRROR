import Foundation

/// adb's part in pairing without a cable.
extension AdbServer {
    /// `track-mdns-services` sends a binary list. Its layout is not documented, so it only tells that something changed.
    public func services() -> AsyncThrowingStream<[AdbService], any Error> {
        follow("host:track-mdns-services") { adb, _ in
            AdbService.list(try await adb.call { socket in
                try await socket.ask("host:mdns:services")
                return try await socket.readText()
            })
        }
    }

    /// The server answers `OKAY` to the request. When the phone accepted, a text follows without another `OKAY`:
    /// `Successfully paired to 192.0.2.44:41234 [guid=adb-SER1-AbCdEf]`. When it did not, `FAIL` and the reason.
    public func pair(at address: String, password: String) async throws -> String {
        let answer = try await call { socket in
            try await socket.ask("host:pair:\(password):\(address)")
            return try await socket.readTextOrFailure()
        }
        guard answer.hasPrefix("Successfully paired"), let name = answer.firstMatch(of: /\[guid=([^\]\s]+)\]/)?.1 else {
            throw PairingFailure.adb("it answered \"\(answer.prefix(100))\" in place of the paired phone's name")
        }
        return String(name)
    }

    /// The server answers `OKAY` also when it could not connect.
    public func connect(to address: String) async throws {
        let answer = try await call { socket in
            try await socket.ask("host:connect:\(address)")
            return try await socket.readText()
        }
        guard answer.contains("connected to"), !answer.contains("failed") else { throw PairingFailure.adb(String(answer.prefix(200))) }
    }
}
