import Foundation
import MirrorDesk
import MirrorLink
import MirrorRenderer

/// Types in the search field of Settings through Mirror Keyboard, and compares what the app itself says is in the
/// field: Urdu, emoji, an accent that replaces its letter, Pinyin, and 100 words with typing errors that Backspace
/// takes back. The same field shows what the hardware keyboard does: a key, a held key and a shortcut. And what a
/// long press and a hard press do, see TypeCheck+Press.swift. Then the owner's keyboard has to be selected again. It
/// opens no window. It searches for nothing outside the phone's settings. Replaces the phone's pairing, which `KeptPairing` puts back.
struct TypeCheck {
    let adb: AdbClient
    let server: ScrcpyServer
    enum Route { case usb, wifi, moves }
    let route: Route

    static let search = "com.google.android.settings.intelligence"
    private static let mirror = "dev.mirror.companion/.keyboard.MirrorKeyboard"
    /// Faster than anybody types: 100 keys a second.
    static let keyPause = Duration.milliseconds(10)
    static let (backspace, letterA, control): (UInt16, UInt16, UInt32) = (67, 29, 0x1000)

    func callAsFunction() async throws {
        let temporary = try await TemporaryLink.open(adb: adb, server: server) {
            let tasks = await OwnTasks(adb: adb, serial: $0)
            try await tasks.requireClosed(Self.search)
            guard try await selected($0) != Self.mirror else {
                throw CheckFailure("Mirror Keyboard is selected already, so nobody knows the owner's. Choose yours on the phone first.")
            }
        }
        let serial = temporary.phone.serial
        let tasks = await OwnTasks(adb: adb, serial: serial)
        let own = try await selected(serial)
        var session: LinkSession?
        do {
            let player = LinkMediaPlayer(onPicture: { _, _ in }, onEvent: { _ in })
            defer { player.close() }
            let opened = try await temporary.link.openSession(OpenSession(
                session: UUID(), width: 1080, height: 2340, dpi: 420, maxFps: 60, systemBars: false, videoCodec: .h265,
                bitRate: 8_000_000, audioCodec: .none, startApp: ""), sink: player)
            session = opened
            if route == .wifi { try await temporary.link.moveSessions(to: .lastAddress) }
            try await type(in: opened, temporary.link, serial, tasks)
        } catch {
            await tasks.endAll()
            await session?.close()
            try? await temporary.remove()
            throw error
        }
        await tasks.endAll()
        await session?.close()
        try await returned(own, serial)
        try await temporary.remove()
        print("PASS: every text arrived whole \(route == .moves ? "during moves between USB and Wi-Fi" : route == .wifi ? "over Wi-Fi" : "over USB"), and the owner's keyboard is back")
    }

    private func type(in session: LinkSession, _ link: PhoneLink, _ serial: String, _ tasks: OwnTasks) async throws {
        let news = FieldNews()
        let events = Task { for await event in session.events { news.received(event) } }
        defer { events.cancel() }
        let display = try await news.wait("the display") { $0.display }
        _ = try await tasks.start("\(Self.search)/.modules.search.SearchActivity", on: display, action: "android.settings.APP_SEARCH_SETTINGS")
        let field = try await news.wait("a text field. Is the Mirror app on the phone current?") { $0.field.flatMap { $0.kind == .text ? $0 : nil } }
        guard try await selected(serial) == Self.mirror else { throw CheckFailure("Mirror Keyboard is not selected") }
        guard field.text.isEmpty else { throw CheckFailure("the search field is not empty, so it is not ours") }
        let front = FrontApp(adb: adb, serial: serial)
        var typist = Typist(session: session)
        if route == .moves { return try await moves(session, link, &typist, news, front, display) }

        func expect(_ wanted: String, _ name: String) async throws {
            let last = typist.sequence
            let start = ContinuousClock.now
            let got = try await news.wait("the answer to \(name)") { $0.field.flatMap { $0.sequence == last ? $0 : nil } }
            // Some apps change the text a moment later.
            guard got.text == wanted, got.selectionStart == UInt16(wanted.utf16.count) else {
                throw CheckFailure("\(name): expected \(wanted.count) characters and the caret at the end, got \(got.text.count): \(got.text.suffix(60))")
            }
            print("\(name): arrived whole, the last answer after \(ContinuousClock.now - start)")
            try await front.require(Self.search, on: display)
            try await typist.press(Self.letterA, Self.control)
            try await typist.press(Self.backspace)
            let empty = typist.sequence
            _ = try await news.wait("an empty field after \(name)") { $0.field.flatMap { $0.sequence == empty && $0.text.isEmpty ? $0 : nil } }
        }

        try await front.require(Self.search, on: display)
        try await typist.insert("سلام دنیا")
        try await expect("سلام دنیا", "Urdu")
        try await typist.insert("👨‍👩‍👧📱")
        try await expect("👨‍👩‍👧📱", "emoji")
        try await typist.insert("caf")
        try await typist.insert("e")
        try await typist.insert("é", replacing: 1)
        try await expect("café", "an accent")
        for part in ["n", "ni", "nihao"] { try await typist.mark(part) }
        try await typist.insert("你好")
        try await expect("你好", "Pinyin")
        let words = (1...100).map { "word\($0)" }.joined(separator: " ")
        for (index, letter) in words.enumerated() {
            if index % 25 == 24 {
                try await typist.insert("x")
                try await typist.press(Self.backspace)
            }
            try await typist.insert(String(letter))
            try await Task.sleep(for: Self.keyPause)
        }
        try await expect(words, "100 words")
        try await hardKeys(session, news, front, display)
        try await presses(session, &typist, news, front, display)
        guard news.hasCaret else { throw CheckFailure("the phone never told where the caret is") }
    }

    /// Android repeats a held key by itself, and has to stop when it goes up.
    private func hardKeys(_ session: LinkSession, _ news: FieldNews, _ front: FrontApp, _ display: Int) async throws {
        _ = try await news.wait("the hardware keyboard. Does this Android allow one?") { $0.hasHardKeyboard ? true : nil }
        func press(_ usages: UInt8..., modifiers: UInt8 = 0, for time: Duration = .milliseconds(30)) async throws {
            try await front.require(Self.search, on: display)
            try await session.type(.keys(HardKeys(modifiers: modifiers, capsLock: false, keys: Data(usages))))
            try await Task.sleep(for: time)
            try await session.type(.keys(HardKeys(modifiers: 0, capsLock: false, keys: Data())))
        }
        func text(_ name: String, _ isRight: @escaping (String) -> Bool) async throws -> String {
            try await news.wait(name) { $0.field.flatMap { isRight($0.text) ? $0.text : nil } }
        }
        try await press(0x1a)
        _ = try await text("a w from the hardware keyboard") { $0 == "w" }
        try await press(0x04, for: .milliseconds(1_500))
        try await Task.sleep(for: .milliseconds(300))
        let held = try await text("a held key that repeats") { $0.hasPrefix("waaaaa") }
        try await Task.sleep(for: .milliseconds(700))
        _ = try await text("the end of the held key") { $0 == held }
        try await press(0x04, modifiers: 1)
        try await press(0x2a)
        _ = try await text("Control-A and Backspace to empty the field") { $0.isEmpty }
        print("hardware keyboard: a key, a held key (\(held.count - 1) times) and Control-A arrived")
    }

    /// The helper gives the owner's keyboard back when the session closes.
    private func returned(_ own: String, _ serial: String) async throws {
        for _ in 0..<40 {
            if try await selected(serial) == own { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw CheckFailure("the owner's keyboard is not selected again. Choose it on the phone: Settings, Keyboard")
    }

    private func selected(_ serial: String) async throws -> String {
        try await ProcessCommandRunner().run(adb.adbPath, ["-s", serial, "shell", "settings", "get", "secure", "default_input_method"])
            .stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Sends what the Mac's text input would.
struct Typist {
    let session: LinkSession
    private(set) var sequence: UInt32 = 0

    init(session: LinkSession) { self.session = session }

    mutating func insert(_ text: String, replacing length: UInt16 = 0) async throws { try await edit(.insert, text, length) }
    mutating func mark(_ text: String) async throws { try await edit(.mark, text, 0) }

    private mutating func edit(_ action: TextAction, _ text: String, _ length: UInt16) async throws {
        sequence += 1
        try await session.type(.edit(EditText(sequence: sequence, action: action, before: length, length: length, text: text,
                                              caret: UInt16(text.utf16.count))))
    }

    mutating func press(_ key: UInt16, _ modifiers: UInt32 = 0) async throws {
        sequence += 1
        try await session.type(.press(PressKey(sequence: sequence, key: key, modifiers: modifiers)))
    }
}

/// The newest news about the display and its text field.
final class FieldNews: @unchecked Sendable {
    struct State {
        var display: Int?
        var field: TextField?
        var hasHardKeyboard = false
        var caret: TextCaret?
        var back: BackResult?
        var target: BackTarget?
        var depth: AppDepth?
    }

    private let lock = NSLock()
    private var state = State()

    var text: String { lock.withLock { state.field?.text ?? "" } }
    var hasCaret: Bool { lock.withLock { state.caret != nil } }

    func received(_ event: LinkSession.Event) {
        lock.withLock {
            switch event {
            case .opened(let opened): state.display = Int(opened.displayId)
            case .screen(.field(let field)): state.field = field
            case .screen(.back(let answer)): state.back = answer
            case .screen(.backTarget(let target)): state.target = target
            case .screen(.depth(let depth)): state.depth = depth
            case .screen(.caret(let caret)): state.caret = caret
            case .screen(.hardKeyboard(let keyboard)): state.hasHardKeyboard = keyboard.ready
            default: break
            }
        }
    }

    func wait<Value>(_ name: String, _ find: (State) -> Value?) async throws -> Value {
        for _ in 0..<500 {
            if let value = find(lock.withLock { state }) { return value }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw CheckFailure("waited 5 s for \(name)")
    }
}
