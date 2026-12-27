import Foundation

/// The words in the menu.
extension DeskController {
    /// One line for the menu, such as "Receiving photo.jpg from Pixel 7 Pro".
    public var quickShareLabel: String {
        if case .failed(let device, let message) = quickShare { return words("Quick Share from \(device) stopped. \(message)") }
        return "Quick Share: " + quickShareState
    }

    /// The same without its name in front.
    var quickShareState: String {
        switch quickShare {
        case .off: words("Off")
        case .visible: words("Visible as \(Host.current().localizedName ?? words("this Mac"))")
        case .waiting(let device, let summary): words("\(device) wants to send \(summary)")
        case .receiving(let device, let summary): words("Receiving \(summary) from \(device)")
        case .received(let summary): words("Received \(summary)")
        case .failed(let device, let message): words("Quick Share from \(device) stopped. \(message)")
        }
    }

    public var phoneLabel: String {
        guard let phone else { return status }
        return "\(phone.model) (\(phone.transport == .usb ? "USB" : "Wi-Fi"))"
    }

    /// Short menu bar title while sending, such as "42%". The menu bar item draws it at a
    /// fixed width, so the icons beside it stay put while the number changes.
    public var transferBadge: String? {
        transfers.whole.map { Self.percent($0.fraction) }
    }

    /// "  4%", " 42%", "100%": padded with figure spaces (U+2007, as wide as a digit) so the
    /// title keeps one width from 0 to 100.
    static func percent(_ fraction: Double) -> String {
        let digits = String(Int((fraction * 100).rounded(.down)).clamped(to: 0...100))
        return String(repeating: "\u{2007}", count: 3 - digits.count) + digits + "%"
    }

    /// File name cut in the middle to 32 characters, keeping the extension. A long name made
    /// the whole menu as wide as the screen (hand test).
    static func short(_ name: String, limit: Int = 32) -> String {
        guard name.count > limit else { return name }
        let tail = 12
        return "\(name.prefix(limit - tail - 1))…\(name.suffix(tail))"
    }

    /// Menu line for the transfer, or nil when there is nothing to show.
    public var transferLabel: String? {
        switch transfer {
        case .idle: return movingLabel
        case .progress(let s):
            // Several files take turns in telling their numbers.
            if let whole = transfers.whole, whole.files > 1 { return movingLabel }
            if transferWaits { return words("Waiting for the phone to send the rest of \(Self.short(s.fileName))") }
            let more = s.queued > 0 ? words(" (+\(s.queued) more)") : ""
            let via = phone?.transport == .usb ? "USB" : words("Wi-Fi")
            return words("Sending \(Self.short(s.fileName))\(more): \(Self.bytes(s.sent)) of \(Self.bytes(s.total)) over \(via)")
        case .finished(let name, let remotePath):
            let saved = (remotePath as NSString).lastPathComponent
            let renamed = saved == name ? "" : Self.short(saved)
            return renamed.isEmpty ? words("\(Self.short(name)) is in Download on the phone")
                : words("\(Self.short(name)) is in Download on the phone as \(renamed)")
        case .failed(let name, let message): return words("\(Self.short(name)) was not sent. \(message)")
        case .stopped(let name): return words("Stopped sending \(Self.short(name))")
        }
    }

    /// What moves outside the queue of dropped files.
    private var movingLabel: String? {
        guard let whole = transfers.whole else { return nil }
        let name = whole.files == 1 ? Self.short(whole.name) : whole.name
        if whole.waits { return words("Waiting for the phone to go on with \(name)") }
        let (done, total) = (Self.bytes(whole.done), Self.bytes(whole.total))
        return whole.toPhone ? words("\(name) to the phone: \(done) of \(total)") : words("\(name) from the phone: \(done) of \(total)")
    }

    public var isSending: Bool { if case .progress = transfer { true } else { false } }

    static func bytes(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }
}
