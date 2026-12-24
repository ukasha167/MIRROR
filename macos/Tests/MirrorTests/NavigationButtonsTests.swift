import Testing
@testable import MirrorDesk

struct NavigationButtonsTests {
    @Test("Desk window: Home goes home, Apps opens the launcher, Recents opens the Overview")
    func deskWindow() {
        #expect(NavigationButtons.deskAction(.home, soloApp: false) == .home)
        #expect(NavigationButtons.deskAction(.apps, soloApp: false) == .launcher)
        #expect(NavigationButtons.deskAction(.recents, soloApp: false) == .overview)
        #expect(NavigationButtons.deskAction(.back, soloApp: false) == .sendKey)
    }

    @Test("Window of one app: Home and Apps do nothing, because the display has no home screen")
    func soloWindow() {
        #expect(NavigationButtons.deskAction(.home, soloApp: true) == .ignore)
        #expect(NavigationButtons.deskAction(.apps, soloApp: true) == .ignore)
        #expect(NavigationButtons.deskAction(.back, soloApp: true) == .sendKey)
    }
}
