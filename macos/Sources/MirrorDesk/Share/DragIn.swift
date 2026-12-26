import CoreGraphics
import Foundation

/// One drag of files from the Mac over the phone's picture. On the phone it is a real drag of Android's: a finger
/// touches the corner, where Mirror's app starts it, and then follows the Mac's pointer. Decides what comes next, and
/// does nothing itself.
struct DragIn: Equatable {
    enum Action: Equatable {
        /// The finger touches the corner.
        case press
        case move(CGPoint)
        case release(CGPoint)
        /// Back to the corner and up, where no app takes the drop.
        case takeBack
        /// An app has the files.
        case accepted
        /// No app took them, so they go to Download.
        case download
    }

    enum Step: Equatable { case ready, started, accepted, refused, failed }

    private enum Phase { case asked, touching, moving, dropped, over }

    let id: UInt32
    private var phase = Phase.asked
    private var last: CGPoint
    private var isDropped = false
    private var hasLeft = false
    private var hasFailed = false

    init(id: UInt32, at point: CGPoint) { (self.id, last) = (id, point) }

    var isOver: Bool { phase == .over }

    mutating func moved(to point: CGPoint) -> [Action] {
        last = point
        return phase == .moving ? [.move(point)] : []
    }

    mutating func left() -> [Action] {
        hasLeft = true
        switch phase {
        case .moving: return end(.takeBack)
        // The answer to the touch is on its way.
        case .touching: return []
        case .asked, .dropped, .over: return end()
        }
    }

    mutating func dropped(at point: CGPoint) -> [Action] {
        (last, isDropped) = (point, true)
        if hasFailed { return end(.download) }
        return phase == .moving ? drop() : []
    }

    mutating func phone(_ step: Step) -> [Action] {
        switch (step, phase) {
        case (.ready, .asked):
            phase = .touching
            return [.press]
        case (.started, .touching):
            phase = .moving
            if hasLeft { return end(.takeBack) }
            return isDropped ? drop() : [.move(last)]
        case (.accepted, .dropped): return end(.accepted)
        case (.refused, .dropped): return end(.download)
        case (.failed, .touching), (.failed, .asked):
            let lift: [Action] = phase == .touching ? [.takeBack] : []
            hasFailed = true
            if isDropped || hasLeft { return lift + (isDropped ? end(.download) : end()) }
            return lift
        // Android ended the drag, for example because the app closed.
        case (.accepted, .moving), (.refused, .moving):
            hasFailed = true
            phase = .touching
            return []
        default: return []
        }
    }

    /// An app opened one of the files. It may wait for the whole file before it says that it takes the drop.
    mutating func wanted() -> [Action] { phase == .dropped ? end(.accepted) : [] }

    /// The phone said nothing for too long after the drop.
    mutating func timedOut() -> [Action] {
        guard isDropped, phase != .over else { return [] }
        return (phase == .touching || phase == .moving ? [.takeBack] : []) + end(.download)
    }

    private mutating func drop() -> [Action] {
        phase = .dropped
        return [.move(last), .release(last)]
    }

    private mutating func end(_ action: Action...) -> [Action] {
        phase = .over
        return action
    }
}
