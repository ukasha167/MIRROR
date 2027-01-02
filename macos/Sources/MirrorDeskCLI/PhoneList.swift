import CoreMedia
import Foundation
import MirrorLink
import MirrorRenderer

/// A list on the phone, over the link, for `scroll-check`.
final class PhoneList: ScrollSource, @unchecked Sendable {
    let size: CGSize
    private let inputs: AsyncStream<(TrackpadStep, [Data])>.Continuation
    private let sender: Task<Void, Never>

    init(_ session: LinkSession, size: CGSize) {
        self.size = size
        let (steps, inputs) = AsyncStream<(TrackpadStep, [Data])>.makeStream()
        self.inputs = inputs
        // One task sends them, as in `LinkWindowSession`, so they keep their order.
        sender = Task(priority: .userInitiated) { for await (step, old) in steps { try? await session.trackpad(step, old: old) } }
    }

    func trackpad(_ step: TrackpadStep, old: [Data]) { inputs.yield((step, old)) }

    deinit { inputs.finish() }
}
