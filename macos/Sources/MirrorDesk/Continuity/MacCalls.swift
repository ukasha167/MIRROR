import Foundation
import MirrorLink

/// A call that the user took on the Mac.
struct ActiveCall: Equatable, Sendable {
    enum Phase: Equatable, Sendable { case connecting, talking(since: Date), ending, failed, noMicrophone }

    let call: IncomingCallItem
    var phase = Phase.connecting
    var isMuted = false
}

/// Answers the phone's calls on the Mac and carries both voices over the link. One call at a time.
@MainActor
final class MacCalls: ObservableObject {
    @Published private(set) var active: ActiveCall?
    var send: ([any LinkPayload]) -> Void = { _ in }

    private let voices: any CallVoices
    /// The phone gives up after 15 s, and takes the sound back 5 s after it lost the Mac.
    private let limits: Limits
    private var wait: Task<Void, Never>?

    struct Limits {
        var answer = Duration.seconds(18), ending = Duration.seconds(5), lost = Duration.seconds(6), note = Duration.seconds(6)
        var gone = Duration.milliseconds(400)
    }

    init(voices: any CallVoices = MacVoices(),
         limits: Limits = Limits()) {
        (self.voices, self.limits) = (voices, limits)
    }

    func answer(_ call: IncomingCallItem) {
        guard active == nil || active?.isOver == true else { return }
        active = ActiveCall(call: call)
        after(limits.answer) { $0.fail() }
        Task {
            let mayListen = await voices.mayListen()
            // The caller may have given up while macOS asked.
            guard active?.call.key == call.key, active?.phase == .connecting else { return }
            guard mayListen else { return note(.noMicrophone) }
            send([AnswerCall(key: call.key)])
        }
    }

    func hangUp() {
        guard let active, !active.isOver else { return end() }
        voices.stop()
        self.active?.phase = .ending
        send([HangUpCall(key: active.call.key)])
        after(limits.ending) { $0.end() }
    }

    func toggleMute() {
        guard active != nil else { return }
        active?.isMuted.toggle()
        voices.isMuted = active?.isMuted ?? false
    }

    func received(_ phase: CallPhase) {
        guard let active, active.phase != .ending || phase == .ended else { return }
        switch phase {
        case .connecting: break
        case .talking:
            wait?.cancel()
            // It comes again after a new connection.
            guard active.phase == .connecting else { return }
            talk()
        case .ended: end()
        case .failed: fail()
        }
    }

    private func talk() {
        do {
            try voices.start { [weak self] pcm in
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.send([MacVoice(pcm: pcm)]) } }
            }
            voices.isMuted = active?.isMuted ?? false
            active?.phase = .talking(since: Date())
        } catch {
            fail()
        }
    }

    func heard(_ pcm: Data) {
        guard case .talking = active?.phase else { return }
        voices.play(pcm)
    }

    /// The call's notification went away. The app may have taken a new one for the same call: `goesOn` tells it a moment
    /// later. The phone's own word comes seconds after the end, when its sound has changed over.
    func removed(_ key: String, goesOn: @escaping @MainActor () -> Bool) {
        guard let active, active.call.key == key else { return }
        switch active.phase {
        case .noMicrophone: end()
        case .talking, .ending: after(limits.gone) { if !goesOn() { $0.end() } }
        case .connecting, .failed: break
        }
    }

    func connected() {
        guard let active, !active.isOver, active.phase != .ending else { return }
        send([AnswerCall(key: active.call.key)])
    }

    func disconnected() {
        guard let active, !active.isOver else { return }
        after(limits.lost) { $0.fail() }
    }

    /// The call may go on, on the phone.
    private func fail() { note(.failed) }

    private func note(_ phase: ActiveCall.Phase) {
        voices.stop()
        active?.phase = phase
        after(limits.note) { $0.end() }
    }

    func end() {
        wait?.cancel()
        voices.stop()
        active = nil
    }

    private func after(_ time: Duration, _ then: @escaping @MainActor (MacCalls) -> Void) {
        wait?.cancel()
        wait = Task { [weak self] in
            try? await Task.sleep(for: time)
            guard !Task.isCancelled, let self else { return }
            then(self)
        }
    }
}

extension ActiveCall {
    /// Only its last words still stand there.
    var isOver: Bool { phase == .failed || phase == .noMicrophone }
}
