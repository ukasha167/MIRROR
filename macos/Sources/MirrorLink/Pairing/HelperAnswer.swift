import Foundation
import Security

/// The helper's answer to `start`, checked. helper/README.md describes the JSON.
struct HelperAnswer: Equatable, Sendable {
    let version: String
    let port: UInt16
    /// DER.
    let certificate: Data

    private static let longestOutput = 64 * 1024
    private static let largestCertificate = 8 * 1024

    private struct Fields: Decodable {
        var running: Bool?
        var version: String?
        var port: Int?
        var certificate: String?
        var error: String?
    }

    init(output: String) throws(PairingFailure) {
        // The shell can print warnings before the helper's line.
        let line = output.utf8.count > Self.longestOutput ? nil
            : output.split(whereSeparator: \.isNewline).last { $0.hasPrefix("{") }
        guard let line, let fields = try? JSONDecoder().decode(Fields.self, from: Data(line.utf8)) else {
            throw .badAnswer(expected: "one line of JSON", actual: Self.quote(output))
        }
        // The words of `Identity.readMac` in the helper.
        if fields.error?.hasPrefix("No Mac is paired.") == true { throw .unpaired }
        if let error = fields.error { throw .helper(Self.quote(error)) }
        guard fields.running == true else { throw .badAnswer(expected: "running: true", actual: Self.quote(String(line))) }
        guard let port = fields.port.flatMap(UInt16.init(exactly:)), port != 0 else {
            throw .badAnswer(expected: "a port from 1 to 65535", actual: fields.port.map(String.init) ?? "no port")
        }
        guard let version = fields.version, !version.isEmpty, version.utf8.count <= 200 else {
            throw .badAnswer(expected: "a version", actual: Self.quote(fields.version ?? "no version"))
        }
        guard let certificate = fields.certificate.flatMap({ Data(base64Encoded: $0) }),
              certificate.count <= Self.largestCertificate,
              SecCertificateCreateWithData(nil, certificate as CFData) != nil else {
            throw .badAnswer(expected: "a certificate, DER in base64", actual: Self.quote(fields.certificate ?? "no certificate"))
        }
        self.version = version
        self.port = port
        self.certificate = certificate
    }

    /// Short and printable, because the text comes from outside and ends up on the screen.
    private static func quote(_ text: String) -> String {
        let clean = String(text.unicodeScalars.prefix(300).map {
            CharacterSet.controlCharacters.contains($0) ? " " : Character($0)
        })
        return clean.trimmingCharacters(in: .whitespaces)
    }
}
