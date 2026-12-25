import CoreImage
import CoreVideo

/// How apps looked when they left the window, for their next start and for the App Switcher. In memory only, and only
/// while the window lives: pictures of apps are never saved.
@MainActor
final class PictureShelf {
    private static let most = 12
    private static let context = CIContext(options: [.cacheIntermediates: false])
    private var pictures: [String: CGImage] = [:]
    /// The oldest first.
    private var order: [String] = []

    subscript(app: String) -> CGImage? { pictures[app] }

    /// Half as wide and high: it shows for a moment, and mostly in motion.
    func keep(_ picture: CVPixelBuffer, of app: String) {
        guard !app.isEmpty else { return }
        nonisolated(unsafe) let picture = picture
        Task { [weak self] in
            let small = await Task.detached(priority: .utility) { () -> CGImage? in
                let half = CIImage(cvPixelBuffer: picture).transformed(by: CGAffineTransform(scaleX: 0.5, y: 0.5))
                return await Self.context.createCGImage(half, from: half.extent.integral)
            }.value
            if let small { self?.put(small, app) }
        }
    }

    private func put(_ picture: CGImage, _ app: String) {
        order.removeAll { $0 == app }
        order.append(app)
        pictures[app] = picture
        while order.count > Self.most { pictures[order.removeFirst()] = nil }
    }

    func clear() { (pictures, order) = ([:], []) }
}
