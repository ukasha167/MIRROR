import CoreVideo

/// The brightness of a picture at a grid of points. Two of them tell whether a layout moved between two
/// pictures. It reads about 3000 bytes, so it is cheap enough for each picture while a blur waits.
package struct PictureSample: Equatable {
    private static let columns = 48, rows = 64
    /// Video compression alone changes a point by less than this.
    private static let step = 20
    /// Black is 16.
    private static let nearlyBlack = 24
    private static let pointerPoints = 12
    /// White is 235.
    private static let middleGrey = 125
    /// About as high as the bars.
    private static let topRows = 3, bottomRows = 2
    /// An app that keeps the space free has one colour there, or nearly.
    private static let leastMixed = 0.2

    private let points: [UInt8]

    /// Nil for a picture in a format that the decoder does not make.
    package init?(_ picture: CVPixelBuffer) {
        guard CVPixelBufferGetPixelFormatType(picture) == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
              CVPixelBufferLockBaseAddress(picture, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(picture, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddressOfPlane(picture, 0) else { return nil }
        let (width, height) = (CVPixelBufferGetWidthOfPlane(picture, 0), CVPixelBufferGetHeightOfPlane(picture, 0))
        let bytes = CVPixelBufferGetBytesPerRowOfPlane(picture, 0)
        guard width > 0, height > 0, bytes >= width else { return nil }
        var points: [UInt8] = []
        points.reserveCapacity(Self.columns * Self.rows)
        for row in 0..<Self.rows {
            // The middle of each field, so always inside the picture.
            let line = base + (2 * row + 1) * height / (2 * Self.rows) * bytes
            for column in 0..<Self.columns {
                points.append(line.load(fromByteOffset: (2 * column + 1) * width / (2 * Self.columns), as: UInt8.self))
            }
        }
        self.points = points
    }

    /// Black but for a few points. A new display shows that until its first app has drawn, with the pointer on it.
    package var isEmpty: Bool { points.count { $0 > Self.nearlyBlack } * 20 < points.count }

    /// Black but for the pointer, which covers few points.
    private var isBlack: Bool { points.count { $0 > Self.nearlyBlack } <= Self.pointerPoints }

    /// `old`: a brightness in the middle keeps what it was, so that the letters do not flicker.
    func glance(after old: PictureGlance?) -> PictureGlance {
        func isLight(_ part: ArraySlice<UInt8>, _ was: Bool?) -> Bool {
            let mean = part.reduce(0) { $0 + Int($1) } / max(1, part.count)
            return mean > (was == true ? Self.middleGrey - Self.step : Self.middleGrey + Self.step)
        }
        let top = points.prefix(Self.topRows * Self.columns)
        let topIsLight = isLight(top, old?.topIsLight)
        // The part of the edge that is as bright as the letters on it.
        let lost = Double(top.count { topIsLight ? $0 < Self.middleGrey - Self.step : $0 > Self.middleGrey + Self.step }) / Double(max(1, top.count))
        return PictureGlance(isBlack: isBlack, topIsLight: topIsLight, bottomIsLight: isLight(points.suffix(Self.bottomRows * Self.columns), old?.bottomIsLight),
                             topIsMixed: lost > (old?.topIsMixed == true ? Self.leastMixed / 2 : Self.leastMixed))
    }

    /// The part of the points that changed, 0 to 1.
    package func change(from old: PictureSample) -> Double {
        let changed = zip(points, old.points).count { abs(Int($0) - Int($1)) > Self.step }
        return Double(changed) / Double(points.count)
    }
}

/// Tells when the phone's apps have found their places on a display of a new size. Android moves everything
/// there in about 0.2 s, and small parts for 0.2 s more. Measured on the phone, large moves change 5% to 50%
/// of the points from one picture to the next.
struct LayoutRest {
    private static let largeChange = 0.05
    /// One calm picture may also be a repeated one.
    private static let calmPictures = 2
    /// A film never comes to rest.
    static let limit = 0.4

    private let start: Double
    private var last: PictureSample?
    private var calm = 0

    /// `picture`: the first one in the new size.
    init(_ picture: CVPixelBuffer, at time: Double) { (start, last) = (time, PictureSample(picture)) }

    /// Takes the next picture. True: nothing large moves any more.
    mutating func came(_ picture: CVPixelBuffer, at time: Double) -> Bool {
        guard let sample = PictureSample(picture), let old = last else { return true }
        last = sample
        calm = sample.change(from: old) < Self.largeChange ? calm + 1 : 0
        return calm >= Self.calmPictures || time - start >= Self.limit
    }
}
