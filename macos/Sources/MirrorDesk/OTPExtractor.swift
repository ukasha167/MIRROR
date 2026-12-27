import Foundation

#if canImport(AppKit)
import AppKit
#endif

/// Extracted 2FA One-Time Passcode event.
public struct OTPEvent: Sendable, Identifiable, Hashable {
    public let id: UUID
    public let code: String
    public let service: String?
    public let originalText: String
    public let receivedAt: Date
    public let expiresAt: Date

    public init(
        id: UUID = UUID(),
        code: String,
        service: String?,
        originalText: String,
        receivedAt: Date = Date(),
        expirationSeconds: TimeInterval = 60.0
    ) {
        self.id = id
        self.code = code
        self.service = service
        self.originalText = originalText
        self.receivedAt = receivedAt
        self.expiresAt = receivedAt.addingTimeInterval(expirationSeconds)
    }

    /// Checks if the OTP code has passed its 60-second validity window.
    public func isExpired(at date: Date = Date()) -> Bool {
        date >= expiresAt
    }

    /// Seconds remaining before expiry, clamped to 0.
    public func remainingSeconds(at date: Date = Date()) -> TimeInterval {
        max(0.0, expiresAt.timeIntervalSince(date))
    }
}

/// Heuristic parser for extracting 2FA verification codes from SMS and notifications.
public final class OTPExtractor: Sendable {
    public init() {}

    /// Whole words. "account" and "confirm" are not here: a bank's note of a payment has them too.
    private static let contextPattern =
        #"\b(?:code|otp|one[- ]time|passcode|verification|verify|2fa|two[- ]factor|pin|log[- ]?in|sign[- ]?in)\b|کوڈ"#

    /// "Use the promo code" is an advertisement, and mail is full of them.
    private static let otherCode = #"\b(?:promo|promotional|coupon|discount|voucher|gift|referral|offer|zip|postal|area|country|qr|source|dress)[- ]$"#
    /// Letters and digits right after the word: "code: 7F3K9Q". Capitals only.
    private static let mixedPattern = #"\b(?i:code|passcode|otp)(?i: is)?[:\s]{1,3}(?=[A-Z0-9-]*\d)(?=[A-Z0-9-]*[A-Z])([A-Z0-9]{5,8}|[A-Z0-9]{3,4}-[A-Z0-9]{3,4})(?![A-Za-z0-9-])"#
    /// A longer way than this is another part of the mail.
    private static let farthest = 120

    /// 4 to 8 digits, or 3 and 3 with a hyphen or a space. Not a part of a longer number, an amount with decimals or a masked card.
    private static let digitPattern =
        #"(?<![\d*•.,])(?<!\d-)(?<!\d{3} )(?<!\b[xX]{1,12})(?:(?<prefix>\d{3})-(?<suffix>\d{3})|(?<!\d )\d{3} \d{3}(?! \d)|(?<code>\d{4,8}))(?!\d|[.,-]\d)"#
    /// What stands before a number that is no code.
    private static let otherNumber = #"(?:\b(?:rs|pkr|inr|usd|eur|gbp|aed|sar|ending(?: (?:in|with))?|a/c|acct?)\b\.?|[$€£₨₹])[ :#]*$"#

    private static let knownServices = [
        "Google", "GitHub", "Apple", "Microsoft", "Amazon", "Twitter",
        "Facebook", "Instagram", "WhatsApp", "Telegram", "Slack", "Discord",
        "Uber", "Lyft", "Coinbase", "Binance", "PayPal", "Stripe", "Bank"
    ]

    /// Extracts an OTP code and optional service name from notification or SMS body.
    public func extractOTP(from text: String, receivedAt: Date = Date()) -> OTPEvent? {
        let lowerText = text.lowercased()
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let context = try? NSRegularExpression(pattern: Self.contextPattern, options: .caseInsensitive),
              let digits = try? NSRegularExpression(pattern: Self.digitPattern) else { return nil }
        let words = context.matches(in: text, range: range).map(\.range).filter { word in
            guard let place = Range(word, in: text) else { return false }
            return text[..<place.lowerBound].suffix(14).range(of: Self.otherCode, options: [.regularExpression, .caseInsensitive]) == nil
        }
        guard !words.isEmpty else { return nil }

        // The number nearest to a word about codes.
        var best: (code: String, distance: Int)?
        for match in digits.matches(in: text, range: range) {
            guard let place = Range(match.range, in: text) else { continue }
            let before = text[..<place.lowerBound].suffix(24)
            if before.range(of: Self.otherNumber, options: [.regularExpression, .caseInsensitive]) != nil { continue }
            let code = text[place].filter(\.isNumber)
            // A year, unless the text calls it the code.
            if code.count == 4, let year = Int(code), (1990...2030).contains(year),
               !lowerText.contains("code is \(code)"), !lowerText.contains("code: \(code)") { continue }
            let distance = words.map { word in
                max(match.range.location - NSMaxRange(word), word.location - NSMaxRange(match.range))
            }.min() ?? .max
            guard distance <= Self.farthest else { continue }
            if best.map({ distance < $0.distance }) ?? true { best = (code, distance) }
        }
        if best == nil, let mixed = try? NSRegularExpression(pattern: Self.mixedPattern) {
            let match = mixed.matches(in: text, range: range).first { match in words.contains { $0.location == match.range.location } }
            if let match, let place = Range(match.range(at: 1), in: text) { best = (String(text[place]), 0) }
        }
        return best.map { OTPEvent(code: $0.code, service: detectService(in: text), originalText: text, receivedAt: receivedAt) }
    }

    private func detectService(in text: String) -> String? {
        for service in Self.knownServices {
            if text.range(of: service, options: .caseInsensitive) != nil {
                return service
            }
        }
        return nil
    }

    /// Copies the extracted code directly to macOS NSPasteboard.
    #if canImport(AppKit)
    @MainActor
    public func copyToPasteboard(event: OTPEvent) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(event.code, forType: .string)
    }
    #endif
}
