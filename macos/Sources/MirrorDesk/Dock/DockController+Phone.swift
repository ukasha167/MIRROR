import Foundation

/// What the user does in Mirror's app on the phone.
extension DockController {
    func followPhoneApp() {
        desk.share.phoneName = { [weak connector] in connector?.facts.phone }
        desk.share.onForgotten = { [weak self] in self?.forget() }
    }
}
