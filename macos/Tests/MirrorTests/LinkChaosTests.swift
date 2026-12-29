import Foundation
import Testing
@testable import MirrorLink

/// Time that runs faster than on the wall, so that two seconds of silence do not take two.
private struct FastClock: LinkClock {
    static let factor = 10
    private let real = SystemLinkClock()
    var now: Duration { real.now * Self.factor }
    func sleep(until time: Duration) async throws { try await real.sleep(until: time / Self.factor) }
}

/// The same numbers each time, so that a run that failed can be repeated.
private struct Dice: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9e37_79b9_7f4a_7c15
        var z = state
        z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
        z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
        return z ^ (z >> 31)
    }
}

/// The chaos run of PLAN.md section 10 against the fake phone: cable, Wi-Fi and hotspot come and go, windows open and
/// close, the Mac sleeps. At the end every window has a live picture, and the phone holds nothing else.
///
/// An hour of it: `MIRROR_CHAOS_MINUTES=60 swift test --filter LinkChaosTests` takes 6 minutes.
@Suite("Link in chaos", .timeLimit(.minutes(20)))
struct LinkChaosTests {
    private static let minutes = Double(ProcessInfo.processInfo.environment["MIRROR_CHAOS_MINUTES"] ?? "") ?? 1.5

    private final class Window {
        let sink = LinkTestSink()
        let session: LinkSession
        let ended = LinkBox<LinkSession.End?>(nil)

        init(_ link: PhoneLink) async throws {
            session = try await link.openSession(.test(), sink: sink)
            Task { [session, ended] in
                for await event in session.events { if case .ended(let end) = event { ended.value = end } }
            }
        }
    }

    private final class World {
        let clock = FastClock()
        let phone: LinkFakePhone
        let link: PhoneLink
        let mac = LinkTestSleep()
        let trigger = LinkTestTrigger()
        let usb = LinkTestFinder(.usb), wifi = LinkTestFinder(.lastAddress), hotspot = LinkTestFinder(.gateway)
        var windows: [Window] = []
        var log: [String] = []
        var mostConnections = 0

        init() async throws {
            let identity = try MacIdentity()
            phone = try LinkFakePhone(mac: identity)
            let store = MemoryPairingStore(identity: identity, phone: PairedPhone(
                serial: "SER1", model: "", certificate: phone.identity.certificate, port: 1))
            link = PhoneLink(store: store, finders: [usb, wifi, hotspot], triggers: [trigger], sleep: mac, build: "test", clock: clock)
        }

        func toggle(_ finder: LinkTestFinder) async throws {
            if let path = finder.paths.value.first {
                finder.paths.value = []
                // A cable ends its connections. Wi-Fi only goes silent.
                if finder.kind == .usb { await phone.cut(path) } else { await phone.silence(path) }
            } else {
                // Each time another address, as on a hotspot.
                finder.paths.value = [try await phone.addPath(finder.kind)]
                trigger.fire()
            }
        }

        var isReachable: Bool { [usb, wifi, hotspot].contains { !$0.paths.value.isEmpty } }

        func step(_ dice: inout Dice) async throws {
            switch Int.random(in: 0..<12, using: &dice) {
            case 0...2: log.append("cable"); try await toggle(usb)
            case 3...5: log.append("wifi"); try await toggle(wifi)
            case 6, 7: log.append("hotspot"); try await toggle(hotspot)
            case 8 where windows.count < 3 && isReachable:
                log.append("open")
                // It may fail: the way to the phone can go at any moment.
                if let window = try? await Window(link) { windows.append(window) }
            case 9 where windows.count > 1:
                log.append("close")
                await windows.removeFirst().session.close()
            case 10:
                log.append("sleep")
                await mac.send(.willSleep)
                try await clock.sleep(for: .seconds(Int.random(in: 1...20, using: &dice)))
                await mac.send(.didWake)
            default:
                log.append("cut")
                await phone.cut()
            }
            mostConnections = max(mostConnections, await phone.openConnections)
        }
    }

    @Test("Windows survive it, and nothing is left behind", arguments: [UInt64(1), 2, 3])
    func chaos(seed: UInt64) async throws {
        var dice = Dice(state: seed)
        let world = try await World()
        let (phone, link, clock) = (world.phone, world.link, world.clock)
        try await world.toggle(world.usb)
        try await link.start()
        world.windows.append(try await Window(link))
        let frames = Task { while !Task.isCancelled { await phone.sendFrame(); try? await Task.sleep(for: .milliseconds(16)) } }
        defer { frames.cancel() }

        let end = clock.now + .seconds(Self.minutes * 60 / 3)
        var lonelySince: Duration?
        while clock.now < end {
            try await world.step(&dice)
            // The phone keeps a display for 70 s without the Mac. This run stays below that.
            if world.isReachable { lonelySince = nil } else { lonelySince = lonelySince ?? clock.now }
            if let since = lonelySince, clock.now - since > .seconds(20) {
                try await world.toggle(world.wifi)
                lonelySince = nil
            }
            try await clock.sleep(for: .milliseconds(Int.random(in: 100...6000, using: &dice)))
        }
        if !world.isReachable { try await world.toggle(world.wifi) }
        world.trigger.fire()

        let story: Comment = "seed \(seed): \(world.log.joined(separator: " "))"
        #expect(await linkEventually { await link.state == .live }, story)
        for window in world.windows {
            #expect(window.ended.value == nil, story)
            let sink = window.sink, before = sink.pictures.count
            #expect(await linkEventually { sink.pictures.count > before + 5 }, story)
        }
        let open = Set(world.windows.map(\.session.id))
        // A window that closed without a way to the phone could not say so. The phone ends those itself, if nothing of
        // the Mac still talks to them.
        #expect(await linkEventually {
            await phone.releaseLostSessions()
            return await phone.held == open
        }, story)
        // One for the link itself, and control and video for each window.
        let expected = 1 + 2 * open.count
        #expect(await linkEventually { await phone.openConnections == expected }, story)
        // While windows move, each has an old and a new pair, and a search asks three paths.
        #expect(world.mostConnections <= 1 + 3 * 4 + 3 * 2, story)
        await link.stop()
        #expect(await linkEventually { await phone.openConnections == 0 }, story)
    }
}
