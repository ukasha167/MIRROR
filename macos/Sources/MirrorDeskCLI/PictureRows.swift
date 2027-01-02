import Accelerate
import CoreVideo

/// The brightness of a picture's rows, in four strips beside each other. Two of them tell how far a list moved.
struct PictureRows: Sendable {
    static let strips = 4

    /// One strip after the other, each from top to bottom, 0 to 255.
    let values: [Float]
    let height: Int
    /// The mean difference between neighbours in a row. A soft picture has less.
    let detail: Float

    init(values: [Float], height: Int, detail: Float = 0) { (self.values, self.height, self.detail) = (values, height, detail) }

    init(_ picture: CVPixelBuffer) throws {
        let format = CVPixelBufferGetPixelFormatType(picture)
        guard format == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange || format == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange else {
            throw CheckFailure("the decoder gave pixel format \(format). Expected 8 bit 4:2:0")
        }
        CVPixelBufferLockBaseAddress(picture, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(picture, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddressOfPlane(picture, 0) else { throw CheckFailure("the picture has no brightness plane") }
        let (width, height) = (CVPixelBufferGetWidthOfPlane(picture, 0), CVPixelBufferGetHeightOfPlane(picture, 0))
        let stride = CVPixelBufferGetBytesPerRowOfPlane(picture, 0)
        let strip = width / Self.strips
        guard strip > 1 else { throw CheckFailure("the picture is \(width) pixels wide. Expected more than \(Self.strips * 2)") }
        var values = [Float](repeating: 0, count: height * Self.strips)
        var (row, steps) = ([Float](repeating: 0, count: width), [Float](repeating: 0, count: width))
        var (detail, looked): (Float, Float) = (0, 0)
        for y in 0..<height {
            vDSP_vfltu8((base + y * stride).assumingMemoryBound(to: UInt8.self), 1, &row, 1, vDSP_Length(width))
            row.withUnsafeBufferPointer { row in
                for s in 0..<Self.strips { vDSP_meanv(row.baseAddress! + s * strip, 1, &values[s * height + y], vDSP_Length(strip)) }
            }
            guard y % 16 == 0 else { continue }
            row.withUnsafeBufferPointer { vDSP_vsub($0.baseAddress!, 1, $0.baseAddress! + 1, 1, &steps, 1, vDSP_Length(width - 1)) }
            var sum: Float = 0
            vDSP_meamgv(steps, 1, &sum, vDSP_Length(width - 1))
            (detail, looked) = (detail + sum, looked + 1)
        }
        self.init(values: values, height: height, detail: detail / max(looked, 1))
    }

    /// Rows that never scroll: the bar at the top and the one at the bottom.
    struct Edges: Sendable {
        var header = 420
        var footer = 100
    }

    /// How many pixels the content moved down since `before`. Nil when it fits nowhere. Of two places that fit as well, as in
    /// a list of equal lines, it takes the one that is closer to `expected`.
    func moved(since before: PictureRows, _ edges: Edges = Edges(), expected: Int = 0, most: Int = 500) -> Int? {
        guard before.height == height, before.values.count == values.count else { return nil }
        let room = height - edges.header - edges.footer
        let most = min(most, room / 2)
        guard most > 0 else { return nil }
        func error(_ shift: Int) -> Float {
            let count = room - abs(shift)
            var sum: Float = 0
            for s in 0..<Self.strips {
                let top = s * height + edges.header
                var part: Float = 0
                values.withUnsafeBufferPointer { now in
                    before.values.withUnsafeBufferPointer { old in
                        vDSP_distancesq(now.baseAddress! + top + max(shift, 0), 1, old.baseAddress! + top + max(-shift, 0), 1, &part, vDSP_Length(count))
                    }
                }
                sum += part
            }
            return sum / Float(count * Self.strips)
        }
        let errors = (-most...most).map(error)
        guard let least = errors.min() else { return nil }
        // Compression alone gives a small error. Elsewhere text lies on gaps.
        let usual = errors.sorted()[errors.count / 2]
        guard usual > 1 else { return 0 }
        guard least < usual * 0.25 else { return nil }
        let fits = errors.indices.filter { errors[$0] <= least * 1.5 + 0.02 * usual }.map { $0 - most }
        // Neighbours of the best place fit nearly as well, so each group of them counts once, with its own best.
        var groups: [[Int]] = []
        for shift in fits { if let last = groups.last?.last, shift - last <= 2 { groups[groups.count - 1].append(shift) } else { groups.append([shift]) } }
        let best = groups.compactMap { group in group.min { errors[$0 + most] < errors[$1 + most] } }
        return best.min { abs($0 - expected) < abs($1 - expected) }
    }
}
