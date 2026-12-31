import Foundation

/// Why pairing, or starting the helper over the cable, did not work.
public enum PairingFailure: Error, Equatable, Sendable {
    /// adb's own words.
    case adb(String)
    /// The helper answered with an error.
    case helper(String)
    /// The phone holds no pairing: its own copy was deleted, or another Mac's tool took it off.
    case unpaired
    /// The helper's answer is not what its README promises.
    case badAnswer(expected: String, actual: String)
    /// The phone made a new key after pairing.
    case otherCertificate(expected: String, actual: String)
    /// The number of the phone's Android as Android counts, 33 for Android 13.
    case oldAndroid(Int)
    /// Mirror's app read the QR code, but Android does not let this Mac in any more.
    case notTrusted
}

extension PairingFailure: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .adb(let reason): "adb failed: \(reason)"
        case .helper(let reason): "Mirror's helper did not start on the phone: \(reason)"
        case .unpaired: "The phone is not paired with any Mac any more. Expected the pairing with this one."
        case .badAnswer(let expected, let actual): "The helper on the phone answered \"\(actual)\". Expected \(expected)."
        case .otherCertificate(let expected, let actual):
            "The phone has a new certificate, \(actual). Expected \(expected), from pairing."
        case .oldAndroid(let version): "The phone has version \(version) of Android's interface. Expected 34, which is Android 14, or later."
        case .notTrusted: "The phone read the code and did not show up in adb's list. Expected a phone that trusts this Mac's adb key."
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case .adb: "Check the cable, unlock the phone and allow USB debugging."
        case .helper, .badAnswer: "Unplug the cable and connect it again. If this comes back, pair the phone again."
        case .otherCertificate, .unpaired: "Pair the phone again."
        case .oldAndroid: "Look for an update in the phone's Settings, under System."
        case .notTrusted: "Scan the code in Android's settings, or connect the cable."
        }
    }
}
