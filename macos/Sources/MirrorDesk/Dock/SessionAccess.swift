import Foundation
import LocalAuthentication

/// When Mirror asks for Touch ID or the Mac password before showing the phone.
enum SessionAuthPolicy: String, CaseIterable, Sendable {
    case everyTime
    case whileUnlocked

    static let key = "Session.authPolicy"
    static let didChange = Notification.Name("MirrorSessionAuthPolicyDidChange")

    /// Defaults to asking every time, matching section 6.9 of the plan.
    static func load(from defaults: UserDefaults = .standard) -> SessionAuthPolicy {
        defaults.string(forKey: key).flatMap(SessionAuthPolicy.init(rawValue:)) ?? .everyTime
    }
}

/// Result of a Touch ID or Mac password check.
enum AuthOutcome: Equatable, Sendable {
    case unlocked
    case cancelled
    case failed(String)
}

/// Confirms the owner of this Mac with Touch ID, Apple Watch or the Mac login password.
enum LocalAuthenticator {
    static func unlock(reason: String) async -> AuthOutcome {
        let context = LAContext()
        var availabilityError: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &availabilityError) else {
            return .failed(words("Touch ID and password authentication are unavailable on this Mac."))
        }
        do {
            let ok = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
            return ok ? .unlocked : .cancelled
        } catch let error as LAError {
            switch error.code {
            case .userCancel, .systemCancel, .appCancel:
                return .cancelled
            default:
                return .failed(words("Authentication did not finish. Try again with Touch ID or your Mac password."))
            }
        } catch {
            return .failed(words("Authentication did not finish. Try again with Touch ID or your Mac password."))
        }
    }
}
