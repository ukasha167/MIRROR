import CoreVideo

/// How far a list moved between two pictures of it, from the brightness of their rows.
enum ScrollShift {
    /// The mean brightness of each row, 0 to 255. Reads the middle half of the width, where a list has its text.
    static func rows(of picture: CVPixelBuffer) throws -> [Float] {
        let format = CVPixelBufferGetPixelFormatType(picture)
        guard format == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange || format == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange else {
            throw CheckFailure("the decoder gave pixel format \(format). Expected 8 bit 4:2:0")
        }
        CVPixelBufferLockBaseAddress(picture, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(picture, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddressOfPlane(picture, 0) else { throw CheckFailure("the picture has no brightness plane") }
        let (width, height) = (CVPixelBufferGetWidthOfPlane(picture, 0), CVPixelBufferGetHeightOfPlane(picture, 0))
        let stride = CVPixelBufferGetBytesPerRowOfPlane(picture, 0)
        return (0..<height).map { y in
            let row = UnsafeRawBufferPointer(start: base + y * stride, count: width)[(width / 4)..<(width * 3 / 4)]
            return Float(row.reduce(0) { $0 + Int($1) }) / Float(max(row.count, 1))
        }
    }

    /// The pixels that the list moved up, or nil when the pictures do not match anywhere. Leaves out `header` rows at the
    /// top and `footer` rows at the bottom, which do not scroll.
    static func pixels(from before: [Float], to after: [Float], header: Int, footer: Int, most: Int) -> Int? {
        guard before.count == after.count, before.count > header + footer + 200 else { return nil }
        let end = before.count - footer
        let errors = (0...min(most, end - header - 200)).map { shift in
            let count = end - header - shift
            var error: Float = 0
            for y in header..<(header + count) { error += abs(after[y] - before[y + shift]) }
            return error / Float(count)
        }
        // The right place stands out: elsewhere, text lies on gaps. A list of low contrast has small errors everywhere.
        guard let best = errors.indices.min(by: { errors[$0] < errors[$1] }),
              errors[best] < errors.sorted()[errors.count / 2] * 0.4 else { return nil }
        return best
    }
}
