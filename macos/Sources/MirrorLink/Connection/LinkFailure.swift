import Foundation

/// Why the link to the phone does not work. `errorDescription` says what arrived and what was
/// expected, `recoverySuggestion` says what the user can do.
public enum LinkFailure: Error, Equatable, Sendable {
    /// The program that answered is not the paired phone. The values are short fingerprints.
    case wrongPhoneCertificate(expected: String, actual: String)
    /// The phone ended TLS after it saw the Mac's certificate. The alert is its number in RFC 8446.
    case macCertificateRefused(alert: Int32)
    case badMacIdentity(String)
    case tls(String)
    /// Nothing listens there.
    case refused(String)
    case unreachable(String)
    /// macOS keeps this app away from devices on the local network.
    case localNetworkDenied
    /// The phone was silent for this long.
    case silent(waitingFor: String, after: Duration)
    case versionMismatch(phone: String, mac: UInt8)
    /// The helper is older than this message. Nothing was sent, and the connection goes on.
    case notSupported(LinkMessageType, phone: String)
    /// The phone sent `Failure`.
    case phone(ErrorCode, String)
    /// A correct message at the wrong moment.
    case unexpected(LinkMessageType, expected: String)
    case malformed(LinkError)
    case closed(waitingFor: String)
    /// This many bytes wait to be sent, because the phone stopped reading.
    case sendQueueFull(Int)
    case notConnected
    case notPaired
    /// The phone is on the cable and its helper could not be started.
    case helper(PairingFailure)
    /// Someone closed the connection on purpose, or it lost the race against another one.
    case cancelled
}

extension LinkFailure: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .wrongPhoneCertificate(let expected, let actual):
            "Another device answered: its certificate is \(actual). Expected the paired phone's, \(expected)."
        case .macCertificateRefused(let alert):
            "The phone refused this Mac's certificate (TLS alert \(alert))."
        case .badMacIdentity(let reason):
            "This Mac's key could not be used: \(reason)"
        case .tls(let reason):
            "The encrypted connection failed: \(reason). Expected TLS 1.3 with the paired phone."
        case .refused(let address):
            "\(address) refused the connection. Expected Mirror's helper to listen there."
        case .unreachable(let reason):
            "The phone cannot be reached: \(reason)"
        case .localNetworkDenied:
            "macOS does not let Mirror reach devices on the local network."
        case .silent(let waitingFor, let time):
            "The phone was silent for \(time.formatted(.units(allowed: [.seconds, .milliseconds]))). Expected \(waitingFor)."
        case .versionMismatch(let phone, let mac):
            "The helper on the phone speaks another protocol version: \(phone). This Mac needs \(mac).x."
        case .notSupported(let type, let phone):
            "The helper on the phone speaks version \(phone). Expected \(LinkVersion.major).\(type.since) or newer for \(type)."
        case .phone(let code, let detail):
            "The phone reported \(code): \(detail)"
        case .unexpected(let type, let expected):
            "\(type) arrived. Expected \(expected)."
        case .malformed(let error):
            error.errorDescription
        case .closed(let waitingFor):
            "The phone closed the connection. Expected \(waitingFor)."
        case .sendQueueFull(let bytes):
            "\(bytes) bytes wait to be sent. The phone stopped reading."
        case .notConnected:
            "The phone is not connected."
        case .notPaired:
            "No phone is paired with this Mac."
        case .helper(let failure):
            failure.errorDescription
        case .cancelled:
            "The connection was closed on this Mac."
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case .wrongPhoneCertificate, .macCertificateRefused, .badMacIdentity, .notPaired:
            "Connect the phone with a cable and pair it again."
        case .versionMismatch, .notSupported, .refused:
            "Connect the phone with a cable once. Mirror then starts its helper."
        case .unreachable, .silent, .notConnected, .closed:
            "Put the phone on the same Wi-Fi as this Mac, join the phone's hotspot, or connect a cable."
        case .localNetworkDenied:
            "Turn Mirror on in System Settings, Privacy & Security, Local Network."
        case .phone(.tooManySessions, _):
            "Close a phone window and try again."
        case .phone, .unexpected, .malformed, .sendQueueFull, .tls:
            "Try again. If it happens again, connect the phone with a cable."
        case .helper(let failure):
            failure.recoverySuggestion
        case .cancelled:
            nil
        }
    }
}

extension LinkFailure {
    init(_ error: any Error) {
        switch error {
        case let failure as LinkFailure: self = failure
        case let error as LinkError: self = .malformed(error)
        case let failure as PairingFailure: self = .helper(failure)
        case is CancellationError: self = .cancelled
        default: self = .unreachable(error.localizedDescription)
        }
    }

    /// Which of several failed attempts tells the user most. Higher is better.
    var weight: Int {
        switch self {
        case .versionMismatch: 6
        case .macCertificateRefused, .badMacIdentity, .notPaired, .localNetworkDenied, .helper: 5
        case .phone, .unexpected, .malformed: 4
        case .wrongPhoneCertificate, .tls, .closed, .sendQueueFull: 3
        case .silent: 2
        case .refused, .unreachable: 1
        case .cancelled, .notConnected, .notSupported: 0
        }
    }
}
