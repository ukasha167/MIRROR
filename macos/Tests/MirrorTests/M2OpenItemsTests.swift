import AppKit
import Foundation
import Testing
@testable import MirrorDesk
@testable import MirrorLink
@testable import MirrorRenderer

/// Tests for the M2 open items: Touch ID authentication, sleep and 10-minute idle end rules, and Quick Settings.
@MainActor
@Suite("M2 open items", .timeLimit(.minutes(1)))
struct M2OpenItemsTests {
    private typealias FakeSession = MirrorWindowStatusTests.FakeSession

    private func makeDock(
        clock: LinkTestClock = LinkTestClock(),
        policy: @escaping () -> SessionAuthPolicy = { .everyTime },
        authenticate: @escaping @Sendable (String) async -> AuthOutcome = { _ in .unlocked },
        idleTimeout: Duration = IdleWatch.timeout
    ) -> DockController {
        let looks = SavedLook(folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let desk = DeskController(adb: nil, server: nil, locator: { PhoneLocator(adb: $0) })
        let connector = PhoneConnector(looks: looks, clock: clock, authPolicy: policy)
        return DockController(desk: desk, connector: connector, authenticate: authenticate, idleTimeout: idleTimeout)
    }

    private func makeWindow(_ session: FakeSession = FakeSession(followsPhone: true, hasHome: true, hasTasks: true)) -> MirrorWindowController {
        let window = MirrorWindowController(
            phone: PhoneEndpoint(serial: "", transport: .wifi, model: "Pixel 7 Pro"), adbPath: "", serverPath: "", mode: .defaultDesk,
            phoneShape: true, phoneSize: CGSize(width: 411, height: 891), isMain: true, session: session)
        window.findScreen = { _ in CGRect(x: 0, y: 0, width: 1440, height: 860) }
        window.sizeDeskWindow()
        window.startSession()
        window.received(.live)
        return window
    }

    // MARK: - Touch ID & Privacy policy

    @Test("Every-time policy gates sessions behind Touch ID and handles cancel, failure and unlock")
    func touchIdPolicy() async throws {
        let outcome = LinkBox<AuthOutcome>(.cancelled)
        let prompts = LinkBox(0)
        let dock = makeDock(policy: { .everyTime }, authenticate: { _ in
            prompts.edit { $0 += 1 }
            return outcome.value
        })
        dock.connector.change { $0.phone = "Pixel 7 Pro"; $0.isReachable = true }
        dock.connector.prepareUnlock()

        #expect(dock.connector.facts.needsUnlock && !dock.connector.wantsSession)
        let screen = try #require(dock.connector.screen)
        #expect(screen.title == "Unlock Pixel 7 Pro" && screen.action == .unlock && screen.symbol == "touchid")

        // Cancelled leaves Unlock screen ready without an error message.
        dock.unlock()
        #expect(await linkEventually { prompts.value == 1 })
        #expect(await mainEventually { !dock.connector.facts.isUnlocking })
        #expect(dock.connector.facts.needsUnlock && dock.connector.facts.unlockError == nil && !dock.connector.wantsSession)

        // Failure surfaces message and keeps Unlock button.
        outcome.edit { $0 = .failed("Auth failed.") }
        dock.unlock()
        #expect(await linkEventually { prompts.value == 2 })
        #expect(await mainEventually { !dock.connector.facts.isUnlocking })
        #expect(dock.connector.facts.needsUnlock && dock.connector.screen?.text == "Auth failed." && dock.connector.screen?.action == .unlock)

        // Success authorizes the session.
        outcome.edit { $0 = .unlocked }
        dock.unlock()
        #expect(await linkEventually { prompts.value == 3 })
        #expect(await mainEventually { !dock.connector.facts.needsUnlock })
        #expect(dock.connector.wantsSession)

        // Closing the window clears authorization so the next open asks again.
        let window = dock.makeWindow()
        window.windowWillClose(Notification(name: NSWindow.willCloseNotification))
        dock.connector.prepareUnlock()
        #expect(dock.connector.facts.needsUnlock && !dock.connector.wantsSession)
    }

    @Test("While-unlocked policy skips Touch ID and Privacy setting loads and resets cleanly")
    func policyStorage() throws {
        let name = "mirror-auth-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        #expect(SessionAuthPolicy.load(from: defaults) == .everyTime)
        defaults.set(SessionAuthPolicy.whileUnlocked.rawValue, forKey: SessionAuthPolicy.key)
        #expect(SessionAuthPolicy.load(from: defaults) == .whileUnlocked)

        let dock = makeDock(policy: { SessionAuthPolicy.load(from: defaults) })
        dock.connector.change { $0.phone = "Pixel 7 Pro"; $0.isReachable = true }
        dock.connector.prepareUnlock()
        #expect(!dock.connector.facts.needsUnlock && dock.connector.wantsSession)

        dock.resetSettings(in: defaults)
        #expect(SessionAuthPolicy.load(from: defaults) == .everyTime)
    }

    // MARK: - Sleep, lock and 10-minute idle end rules

    @Test("Sleep and lock end the session with distinct messages, and waking while locked waits for unlock")
    func sleepAndLock() throws {
        let dock = makeDock(policy: { .whileUnlocked })
        dock.connector.change { $0.phone = "Pixel 7 Pro"; $0.isReachable = true }

        // Mac sleeps -> pauses with asleep reason.
        dock.sleepChanged(true)
        #expect(dock.connector.facts.pause == .asleep && !dock.connector.wantsSession)
        #expect(dock.connector.screen?.text == "Mirror stopped while this Mac slept." && dock.connector.screen?.action == .resume)

        // Screen locks while sleeping, then Mac wakes -> stays paused until screen unlocks.
        dock.screenLockChanged(true)
        #expect(dock.connector.facts.pause == .locked)
        dock.sleepChanged(false)
        #expect(dock.connector.facts.pause == .locked && !dock.connector.wantsSession)

        // Screen unlocks -> resumes cleanly.
        dock.screenLockChanged(false)
        #expect(dock.connector.facts.pause == nil && dock.connector.wantsSession)
    }

    @Test("Live session pauses after 10 minutes without input, and activity resets the timer")
    func idleTimeout() async throws {
        let clock = LinkTestClock()
        let dock = makeDock(clock: clock, policy: { .whileUnlocked }, idleTimeout: .seconds(600))
        dock.connector.change { $0.phone = "Pixel 7 Pro"; $0.isReachable = true }

        let window = dock.makeWindow()
        window.onSession(.live)

        // Advance 9 minutes, then note user activity -> must NOT pause.
        clock.advance(.seconds(540))
        await Task.yield()
        window.onUserActivity()
        clock.advance(.seconds(540))
        try await Task.sleep(for: .milliseconds(20))
        #expect(dock.connector.facts.pause == nil)

        // Advance 60 more seconds (10 full minutes since last activity) -> pauses for inactivity.
        clock.advance(.seconds(60))
        #expect(await mainEventually { dock.connector.facts.pause == .idle })
        #expect(!dock.connector.wantsSession)
        #expect(dock.connector.screen?.title == "Paused")
        #expect(dock.connector.screen?.text == "Mirror paused after 10 minutes without use.")
        #expect(dock.connector.screen?.action == .resume)

        // Clicking Resume clears the idle pause.
        dock.resumeFromPause()
        #expect(dock.connector.facts.pause == nil && dock.connector.wantsSession)
    }

    // MARK: - Quick Settings

    @Test("Quick Settings model applies states, toggles controls, clamps sliders and handles unavailable values")
    func quickSettingsModel() {
        let model = QuickSettingsModel()
        var refreshed = 0
        var sent: [(QuickControl, UInt8)] = []
        model.onRefresh = { refreshed += 1 }
        model.onSet = { sent.append(($0, $1)) }

        model.open()
        #expect(model.isOpen && model.isLoading && refreshed == 1)

        model.apply(QuickSettingsState(wifi: 1, bluetooth: 0, doNotDisturb: 0, flashlight: 255, brightness: 45, volume: 80))
        #expect(!model.isLoading && model.wifi == true && model.bluetooth == false && model.doNotDisturb == false)
        #expect(model.flashlight == nil && model.brightness == 45 && model.volume == 80)

        model.toggle(.wifi)
        model.toggle(.bluetooth)
        model.toggle(.flashlight) // unavailable -> ignored
        model.setSlider(.brightness, to: 140) // clamped to 100
        model.setSlider(.volume, to: -10) // clamped to 0

        #expect(model.wifi == false && model.bluetooth == true && model.brightness == 100 && model.volume == 0)
        #expect(sent.map(\.0) == [.wifi, .bluetooth, .brightness, .volume])
        #expect(sent.map(\.1) == [0, 1, 100, 0])

        model.markUnsupported()
        #expect(model.isUnsupported && !model.isLoading)
    }

    @Test("Quick Settings fits a phone's window and stays one size in a wide one", arguments: [
        CGSize(width: 353, height: 782), CGSize(width: 260, height: 563), CGSize(width: 1280, height: 800), CGSize(width: 782, height: 353), CGSize(width: 2000, height: 1250),
    ])
    func quickSettingsLayout(size: CGSize) {
        let layout = QuickSettingsLayout(size, topInset: 34)
        #expect(layout.side + layout.margin * 2 <= size.width && layout.top + layout.statusHeight + layout.side <= size.height)
        #expect(layout.isWide == (size.width > 600))
        if size.width >= 1280 { #expect(layout.cell == 70) }
        if size.width < 402 { #expect(abs(layout.side / size.width - 325.0 / 402) < 0.01) }
    }

    @Test("Quick Settings opens from Cmd-4, sends requests, updates from phone news, and handles older helpers")
    func quickSettingsWindow() throws {
        let session = FakeSession(followsPhone: true, hasHome: true, hasTasks: true)
        let window = makeWindow(session)
        let model = try #require(window.quickSettings)

        // Cmd-4 opens Quick Settings and asks the phone for its current state.
        window.perform(.button(.quickSettings))
        #expect(model.isOpen && session.askedScreen.last == .getQuickSettings)
        #expect(window.overlay?.quickSettings.isHidden == false)

        // Phone reports Quick Settings state.
        window.received(.screen(.quickSettings(QuickSettingsState(wifi: 1, bluetooth: 1, doNotDisturb: 0, flashlight: 0, brightness: 70, volume: 50))))
        #expect(model.wifi == true && model.brightness == 70 && model.volume == 50)

        // Toggling a control sends SetQuickSetting over the session.
        model.toggle(.doNotDisturb)
        #expect(session.askedScreen.last == .setQuickSetting(SetQuickSetting(control: .doNotDisturb, value: 1)))

        // Older helper reporting noQuickSettings marks unsupported without turning off the status bar.
        window.received(.screen(ScreenPartsTests.bars))
        window.received(.screen(.front(ScreenPartsTests.app())))
        #expect(window.screen.showsStatusBar)
        window.received(.noQuickSettings)
        #expect(model.isUnsupported && window.screen.showsStatusBar)

        // Back / Cmd-4 again closes Quick Settings.
        window.send(.back)
        #expect(!model.isOpen && window.overlay?.quickSettings.isHidden == true)
    }

    @Test("Cmd-4 maps to Quick Settings and Cmd-5 maps to Recent Files in WindowShortcut and MainMenu")
    func shortcuts() throws {
        let buttons: [NavigationButtons.Button] = [.home, .recents, .quickSettings, .shelf]
        func event(_ key: String, _ code: UInt16) throws -> NSEvent {
            try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil,
                characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code))
        }
        #expect(WindowShortcut(try event("4", 21), buttons: buttons) == .button(.quickSettings))
        #expect(WindowShortcut(try event("5", 23), buttons: buttons) == .button(.shelf))

        let menu = MainMenu.make(for: makeDock())
        let phone = try #require(menu.items.first { $0.title == "Phone" }?.submenu?.items)
        #expect(phone.first { $0.title == "Quick Settings" }?.keyEquivalent == "4")
        #expect(phone.first { $0.title == "Recent Files" }?.keyEquivalent == "5")
    }
}
