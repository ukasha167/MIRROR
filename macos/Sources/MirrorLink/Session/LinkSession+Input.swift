import Foundation

/// One step of a gesture on the Mac's trackpad.
public enum TrackpadStep: Equatable, Sendable {
    case scroll(TouchpadScroll)
    /// A pinch or a rotation.
    case pair(TouchPair)
    /// A swipe back from an edge. The answer to its end comes as `ScreenNews.back`.
    case back(BackGesture)
}

/// What the keyboard does: in the phone's text field, or as a hardware keyboard on the phone.
public enum TextInput: Equatable, Sendable {
    case edit(EditText)
    case press(PressKey)
    /// All keys that are down now. Only after `ScreenNews.hardKeyboard`.
    case keys(HardKeys)
}

/// Input while the session changes its path.
///
/// The phone ignores the old control connection from the moment it reads `OpenSession` on the new
/// one, and the new one is in use only when its picture and sound are open too. Input waits in
/// between.
extension LinkSession {
    /// How long the old path may take to confirm the input it carried.
    static let confirmLimit = Duration.milliseconds(250)

    /// Sends one scrcpy control message. Throws while no connection is up. During a move the
    /// message may wait a moment, see `HeldInput`.
    public func sendControl(_ message: Data) throws(LinkFailure) {
        try sendInput(.control(message))
    }

    /// Brings Mirror Home to the front of the display. The event `home` tells how it went. Waits
    /// during a move, like other input. Throws `notSupported` when the helper is too old.
    public func openHome() throws(LinkFailure) {
        try sendInput(.openHome)
    }

    /// Asks about the apps on the display, in order with the other input. The answers come as `task`
    /// events. Throws `notSupported` when the helper is too old.
    public func ask(_ request: TaskRequest) throws(LinkFailure) {
        try sendInput(.tasks(request))
    }

    /// Asks for something about what the display shows, in order with the other input. The answers come as
    /// `screen` events. Throws `notSupported` when the helper is too old.
    public func ask(_ request: ScreenRequest) throws(LinkFailure) {
        try sendInput(.screen(request))
    }

    /// Asks about installed apps, icons, or launching one for Mac Home. Throws `notSupported` on helpers before 1.5.
    public func ask(_ request: AppRequest) throws(LinkFailure) {
        try sendInput(.apps(request))
    }

    /// Gives the display another size and density, in order with the other input. A helper that is too
    /// old gets the scrcpy control message `old` instead.
    public func resize(_ size: ResizeDisplay, old: Data) throws(LinkFailure) {
        try sendInput(.resize(size, old: old))
    }

    /// One step of a gesture on the trackpad, in order with the other input. A helper that is too old gets
    /// the scrcpy control messages `old` instead.
    public func trackpad(_ step: TrackpadStep, old: [Data]) throws(LinkFailure) {
        try sendInput(.trackpad(step, old: old))
    }

    /// Typing in the text field that `ScreenNews.field` told about, or on the hardware keyboard, in order with the other input.
    public func type(_ input: TextInput) throws(LinkFailure) {
        try sendInput(.text(input))
    }

    private func sendInput(_ input: HeldInput.Input) throws(LinkFailure) {
        if held != nil {
            held?.add(input, now: clock.now)
        } else if let control {
            try Self.send(input, on: control)
        } else {
            throw .notConnected
        }
    }

    private static func send(_ input: HeldInput.Input, on control: LinkConnection) throws(LinkFailure) {
        switch input {
        case .control(let message): try control.send(ScrcpyControl(message: message))
        case .openHome: try control.send(OpenHome())
        case .tasks(.list(let message)): try control.send(message)
        case .tasks(.picture(let message)): try control.send(message)
        case .tasks(.command(let message)): try control.send(message)
        case .screen(.reserveBars(let message)): try control.send(message)
        case .screen(.checkHidden): try control.send(CheckHidden())
        case .screen(.goBack): try control.send(GoBack())
        case .screen(.openOnPhone(let message)): try control.send(message)
        case .screen(.wallpaper(let message)): try control.send(message)
        case .screen(.getQuickSettings): try control.send(GetQuickSettings())
        case .screen(.setQuickSetting(let message)): try control.send(message)
        case .apps(.list(let message)): try control.send(message)
        case .apps(.icon(let message)): try control.send(message)
        case .apps(.launch(let message)): try control.send(message)
        case .apps(.checkUninstall(let message)): try control.send(message)
        case .apps(.uninstall(let message)): try control.send(message)
        case .text(.edit(let message)): try control.send(message)
        case .text(.press(let message)): try control.send(message)
        case .text(.keys(let message)): try control.send(message)
        case .resize(let size, let old):
            do throws(LinkFailure) {
                try control.send(size)
            } catch .notSupported {
                try control.send(ScrcpyControl(message: old))
            }
        case .trackpad(let step, let old):
            do throws(LinkFailure) {
                switch step {
                case .scroll(let message): try control.send(message)
                case .pair(let message): try control.send(message)
                case .back(let message): try control.send(message)
                }
            } catch .notSupported {
                for message in old { try control.send(ScrcpyControl(message: message)) }
            }
        }
    }

    func send(_ message: some LinkPayload) throws(LinkFailure) {
        guard let control else { throw .notConnected }
        try control.send(message)
    }

    public func requestKeyFrame() throws(LinkFailure) {
        try send(RequestKeyFrame())
    }

    /// Call this right before `OpenSession` leaves on route `number`. Input waits from now on. This
    /// returns when the phone has read what the old path carried, because the new path may be faster.
    func holdInput(for number: Int) async {
        guard !hasEnded, moving == number, let old = current else { return }
        if held == nil { held = HeldInput() }
        guard !currentIsBroken, beat.health != .lost else { return }
        // The phone reads a connection in order, so this answer comes after all earlier input.
        let ping = beat.extraPing(now: clock.now)
        guard (try? old.control.send(ping)) != nil else { return }
        let (answers, feed) = AsyncStream<Void>.makeStream()
        confirming = (ping.sequence, feed)
        try? await withDeadline(Self.confirmLimit, clock, else: .notConnected) { for await _ in answers {} }
        if confirming?.sequence == ping.sequence { confirming = nil }
    }

    /// Sends what waited. Without a connection it is dropped, like all input at that time.
    func releaseInput(to control: LinkConnection?) {
        let waiting = held?.take(now: clock.now) ?? []
        held = nil
        guard let control else { return }
        for input in waiting { try? Self.send(input, on: control) }
    }
}
