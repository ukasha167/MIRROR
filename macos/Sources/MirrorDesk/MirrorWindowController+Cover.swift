import AppKit

/// Nobody sees a covered or minimised window, so the phone sends it no pictures. Sound goes on.
extension MirrorWindowController {
    public func windowDidChangeOcclusionState(_ notification: Notification) {
        if isMain {
            connect?.waves.setInView(window.occlusionState.contains(.visible))
            runClock()
        }
        coverChanged()
    }

    /// Also after the first picture: a pause before it would leave the connect screen waiting.
    func coverChanged() {
        coverWork?.cancel()
        coverWork = nil
        guard isCovered(), hasPicture || !isMain else { return pauseVideo(false) }
        guard !isVideoPaused else { return }
        let work = DispatchWorkItem { [weak self] in self?.pauseVideo(true) }
        coverWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + coverTime, execute: work)
    }

    private func pauseVideo(_ isPaused: Bool) {
        guard !closing, isPaused != isVideoPaused else { return }
        isVideoPaused = isPaused
        session.pauseVideo(isPaused)
    }
}
