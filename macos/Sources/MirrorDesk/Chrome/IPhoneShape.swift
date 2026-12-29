import CoreGraphics

/// The proportions of an iPhone, in dp of a phone that is 411 dp wide. Corners and status bar follow Apple's sizes for a
/// 430 pt wide iPhone, the rest is measured in a recording of iPhone Mirroring (`PLAN.md` 7.4). The shape of the
/// user's own phone does not count.
enum IPhoneShape {
    static let corner: CGFloat = 57
    static let statusBar: CGFloat = 54
    /// The middle of the clock from the left edge, and the end of the battery from the right one.
    static let clock: CGFloat = 67, battery: CGFloat = 38
    /// The strip at the bottom that is the bar's on Home, the bar, and how high the hand finds it over an app.
    static let homeBar: CGFloat = 32, barGrip: CGFloat = 22
    /// What an app keeps free below for the bar, which ends at 13. Less than Android's own 24: the letters under an app's
    /// buttons have some room of their own.
    static let appSpace: CGFloat = 16
    static let bar = CGSize(width: 134, height: 5), barBottom: CGFloat = 8

    static let icon: CGFloat = 61
    /// The dock is as far from the bottom as from the sides, so its corners run along with those of the phone.
    static let dockInset: CGFloat = 14, dockHeight: CGFloat = 100
    /// From the dock to Search.
    static let searchGap: CGFloat = 25
    /// The pages, from the sides and from the top, and the most that a row takes.
    static let gridEdge: CGFloat = 17, gridTop: CGFloat = 70, row: CGFloat = 104
}
