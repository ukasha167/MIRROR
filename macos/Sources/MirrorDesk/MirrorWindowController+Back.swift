import AppKit
import CoreVideo
import MirrorLink
import MirrorRenderer

/// What the window knows about the swipe back that goes on, and about the screens it may lead to.
struct BackState {
    enum Look {
        /// The Mac has a picture of the previous screen, and the phone has not said yet whether Back leads there.
        case asked(since: Double)
        case arrow, preview
    }

    var history = ScreenHistory<CVPixelBuffer>()
    /// The steps for the app on the phone. Nil: the swipe is not for it, or there is none.
    var steps: BackSteps?
    var look = Look.arrow
    /// Where the fingers were last.
    var last: (fromLeft: Bool, distance: CGFloat, y: CGFloat, goesBack: Bool)?
    /// The fingers left before the phone said where Back leads.
    var isLate = false
    /// The swipe ended, and the phone has not said yet whether it went back.
    var waits = false
    /// Takes the pictures away even when the phone says nothing.
    var uncover: DispatchWorkItem?
}

/// The swipe back from an edge. An app that animates its own way back follows it on the phone. Between two screens of
/// other apps the Mac draws both. Everywhere else there is Android's arrow.
extension MirrorWindowController {
    /// Without an answer in this time the arrow comes. In seconds.
    private static let longestQuestion = 0.12
    /// Android plays its own way back under the pictures.
    private static let settling = 0.45
    private static let longestWait = 1.5

    private var now: Double { ProcessInfo.processInfo.systemUptime }

    func backSwipe(_ swipe: BackSwipe) {
        switch swipe {
        case .moved(let fromLeft, let distance, let y, let goesBack):
            if back.steps == nil, appFollowsBack { beginBack() }
            back.last = (fromLeft, distance, y, goesBack)
            if let step = back.steps?.moved(fromLeft: fromLeft, distance: distance, y: y, goesBack: goesBack) {
                session.trackpad(.back(step), old: [])
            }
            drawBack()
        case .ended(let goesBack):
            let last = back.steps?.ended(goesBack: goesBack)
            back.steps = nil
            endLook(goesBack: goesBack)
            guard let last else {
                if goesBack { send(.back) }
                return
            }
            back.waits = goesBack
            if goesBack { uncover(after: Self.longestWait) }
            session.trackpad(.back(last), old: goesBack ? ScrcpyControlEncoder.tapKeycode(ScrcpyControlEncoder.AndroidKeyCode.back.rawValue) : [])
        }
    }

    /// The app in front gets the swipe. An older helper could not go back on a hidden screen with it.
    private var appFollowsBack: Bool {
        (status == .live || status == .weak) && isDesk && !isOnMacHome && !screen.isHidden
    }

    private func beginBack() {
        uncoverNow()
        back.isLate = false
        back.steps = BackSteps(view: surface.bounds.size, display: surface.videoSize, density: CGFloat(surface.density?() ?? 420))
        back.look = previousPicture == nil || surface.reducesMotion() ? .arrow : .asked(since: now)
    }

    /// Nil when it was never seen, or in another size of the window.
    private var previousPicture: CVPixelBuffer? {
        guard let task = screen.front?.task, let before = back.history.previous(of: task), let shown = surface.frames.shown,
              CVPixelBufferGetWidth(before) == CVPixelBufferGetWidth(shown),
              CVPixelBufferGetHeight(before) == CVPixelBufferGetHeight(shown) else { return nil }
        return before
    }

    private func drawBack() {
        guard let last = back.last else { return }
        if case .asked(let since) = back.look, now - since > Self.longestQuestion { back.look = .arrow }
        switch back.look {
        case .asked: break
        case .preview: overlay?.preview.follow(last.distance, at: now)
        case .arrow:
            guard overlay?.arrow.follow(fromLeft: last.fromLeft, distance: last.distance, y: last.y, goesBack: last.goesBack) == true else { return }
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
    }

    private func endLook(goesBack: Bool) {
        switch back.look {
        case .asked: back.isLate = goesBack
        case .preview: overlay?.preview.end(goesBack: goesBack, at: now)
        case .arrow: overlay?.arrow.leave(goesBack: goesBack)
        }
        if !back.isLate { (back.look, back.last) = (.arrow, nil) }
    }

    /// The phone's answer to the first step.
    func backLeads(_ target: BackTarget) {
        guard case .asked = back.look, let last = back.last else { return }
        let isLate = back.isLate
        back.isLate = false
        guard target.previousScreen, target.task == screen.front?.task, let before = previousPicture, let shown = surface.frames.shown,
              overlay?.preview.begin(now: shown, before: before, fromLeft: last.fromLeft) == true else {
            back.look = .arrow
            if isLate { back.last = nil } else { drawBack() }
            return
        }
        back.look = .preview
        drawBack()
        // A quick swipe: the pictures play the rest of it.
        if isLate { endLook(goesBack: true) }
    }

    /// The phone's answer to the last step.
    func backAnswered(_ answer: BackResult) {
        back.waits = false
        // Android found no way back that it can animate. The key goes its own way.
        if answer.outcome != .done { send(.back) }
        uncover(after: Self.settling)
    }

    private func uncover(after seconds: Double) {
        back.uncover?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.uncoverNow() }
        back.uncover = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func uncoverNow() {
        back.uncover?.cancel()
        back.uncover = nil
        overlay?.preview.uncover()
    }

    /// Before each click, key and scroll. The user must see what they work on, and what they open now will lie on
    /// what is on screen.
    func inputCame() {
        onUserActivity()
        uncoverNow()
        if let task = screen.front?.task, task != 0, !screen.isHidden, let picture = surface.frames.shown { back.history.pressed(task, picture) }
    }

    /// Another session starts.
    func forgetBack() {
        back.uncover?.cancel()
        back = BackState()
        overlay?.preview.clear()
    }
}
