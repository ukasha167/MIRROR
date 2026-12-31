import MirrorLink

/// Pairing without a cable: the window shows a QR code, and the phone scans it in Wireless debugging.
extension PhoneConnector {
    func showCode() {
        guard let link, facts.phone == nil, facts.setUp == nil else { return }
        endCode()
        let code = PairingCode()
        change { $0.code = code.text }
        codeTask = setUp(byCode: true) { onStep in try await link.pair(code, onStep: onStep) }
    }

    /// The secret is of no use after this. A set-up that runs already goes on.
    func endCode() {
        guard facts.code != nil else { return }
        codeTask?.cancel()
        codeTask = nil
        change { $0.code = nil }
    }

    /// Why pairing with the code ended. Advice about the cable would not help here.
    func codeAdvice(_ error: any Error) -> String {
        // Also notes the error for a bug report.
        let advice = Advice(error)
        if facts.code != nil { return words("No phone scanned the code. The phone and this Mac have to be in the same Wi-Fi.") }
        if case .adb? = error as? PairingFailure { return words("The phone did not accept this Mac. Try again with a new code.") }
        return advice.text
    }
}
