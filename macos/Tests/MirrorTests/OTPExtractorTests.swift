import Testing
import Foundation
@testable import MirrorDesk

@Suite("2FA OTP Extractor Tests")
struct OTPExtractorTests {
    let extractor = OTPExtractor()

    @Test("Extracts standard 6-digit codes with service context")
    func testExtractStandardCodes() {
        let text1 = "Your Google verification code is 849201. Never share this code."
        let otp1 = extractor.extractOTP(from: text1)
        #expect(otp1 != nil)
        #expect(otp1?.code == "849201")
        #expect(otp1?.service == "Google")

        let text2 = "Use 391820 to log in to your GitHub account."
        let otp2 = extractor.extractOTP(from: text2)
        #expect(otp2 != nil)
        #expect(otp2?.code == "391820")
        #expect(otp2?.service == "GitHub")

        let text3 = "Your Bank security passcode is 502914"
        let otp3 = extractor.extractOTP(from: text3)
        #expect(otp3 != nil)
        #expect(otp3?.code == "502914")
        #expect(otp3?.service == "Bank")
    }

    @Test("Extracts hyphenated 6-digit codes")
    func testExtractHyphenatedCodes() {
        let text = "Your Microsoft one-time passcode is 492-108"
        let otp = extractor.extractOTP(from: text)
        #expect(otp != nil)
        #expect(otp?.code == "492108")
        #expect(otp?.service == "Microsoft")
    }

    @Test("A bank's note of a payment has no code", arguments: [
        "Your account 1234 was debited by Rs 5000 at 14:20.",
        "PKR 25,000.00 sent. Verify at your branch. Card ending 4321.",
        "Rs. 5000 paid with your PIN, card xxxx4321",
        "Shopping list: 2000 grams of rice",
        "Your login helpline: 0300-1234567",
        "Use promo code SAVE20 today, or coupon code 445566",
        "Sign in to see your order. Call 555 123 4567.",
        "Your sign-in was seen. \(String(repeating: "We send this mail to all our users. ", count: 6))1600 Amphitheatre Parkway",
    ])
    func paymentsAreNoCodes(text: String) { #expect(extractor.extractOTP(from: text)?.code == nil) }

    @Test("Takes the number that belongs to the word", arguments: [
        ("Your OTP is 739104 for Rs 5000 with card ending 4321", "739104"),
        ("Order 88123: use the code 5512", "5512"),
        ("G-482913 is your Google verification code.", "482913"),
        ("Verify your email\nEnter this code to continue: 482 913. It is valid for 10 minutes. © 2026 Example", "482913"),
        ("Example\nYour confirmation code is\n7F3K9Q\nThanks", "7F3K9Q"),
        ("Security code: AB12-CD34", "AB12-CD34"),
        ("آپ کا کوڈ 482913 ہے", "482913"),
    ])
    func nearestNumber(text: String, code: String) { #expect(extractor.extractOTP(from: text)?.code == code) }

    @Test("Rejects text without verification context")
    func testRejectsNonOTPText() {
        let text = "Meeting at 1400 on 5th Avenue with John."
        let otp = extractor.extractOTP(from: text)
        #expect(otp == nil)
    }

    @Test("Enforces 60-second expiration window")
    func testOTPExpiration() {
        let now = Date()
        let event = OTPEvent(code: "123456", service: "Test", originalText: "Code 123456", receivedAt: now)

        // At 30 seconds: still valid
        let after30s = now.addingTimeInterval(30)
        #expect(!event.isExpired(at: after30s))
        #expect(event.remainingSeconds(at: after30s) > 25.0)

        // At 61 seconds: expired
        let after61s = now.addingTimeInterval(61)
        #expect(event.isExpired(at: after61s))
        #expect(event.remainingSeconds(at: after61s) == 0.0)
    }
}
