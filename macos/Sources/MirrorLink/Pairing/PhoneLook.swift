import Foundation

/// What the phone looks like, as the helper's `look` tells it over the cable. The Mac draws its window and
/// the connect screen from it before the phone answers.
public struct PhoneLook: Codable, Equatable, Sendable {
    /// Corner radius of the screen, in dp.
    public var corner: Double?
    /// Where the camera is, in dp from the top left corner.
    public var hole: Hole?
    /// JPEG, cut to the screen's shape. Nil for a live wallpaper.
    public var wallpaper: Data?

    public struct Hole: Codable, Equatable, Sendable {
        public var x, y, width, height: Double

        public init(x: Double, y: Double, width: Double, height: Double) {
            (self.x, self.y, self.width, self.height) = (x, y, width, height)
        }
    }

    private static let largestWallpaper = 4 * 1024 * 1024
    /// Base64 takes a third more, and the rest of the line is short.
    private static let longestOutput = largestWallpaper / 3 * 4 + 64 * 1024

    private struct Fields: Decodable {
        var dpi: Int?
        var corner: Int?
        /// Left, top, right and bottom, in pixels.
        var hole: [Int]?
        var wallpaper: String?
        var error: String?
    }

    public init(corner: Double? = nil, hole: Hole? = nil, wallpaper: Data? = nil) {
        (self.corner, self.hole, self.wallpaper) = (corner, hole, wallpaper)
    }

    /// One line of JSON, described in helper/README.md. A part with an impossible value is left out: the
    /// window works without each of them.
    init(output: String) throws(PairingFailure) {
        guard output.utf8.count <= Self.longestOutput else {
            throw .badAnswer(expected: "at most \(Self.longestOutput) bytes", actual: "\(output.utf8.count) bytes")
        }
        guard let line = output.split(whereSeparator: \.isNewline).last(where: { $0.hasPrefix("{") }),
              let fields = try? JSONDecoder().decode(Fields.self, from: Data(line.utf8)) else {
            throw .badAnswer(expected: "one line of JSON about the screen", actual: "\(output.utf8.count) bytes of something else")
        }
        if let error = fields.error { throw .helper(String(error.prefix(300))) }
        guard let dpi = fields.dpi, (72...1000).contains(dpi) else {
            throw .badAnswer(expected: "a density from 72 to 1000", actual: fields.dpi.map(String.init) ?? "none")
        }
        func dp(_ pixels: Int) -> Double { Double(pixels) * 160 / Double(dpi) }
        if let pixels = fields.corner, (0...1000).contains(pixels) { corner = dp(pixels) }
        if let hole = fields.hole, hole.count == 4, hole.allSatisfy({ (0...10_000).contains($0) }), hole[2] > hole[0], hole[3] > hole[1] {
            self.hole = Hole(x: dp(hole[0]), y: dp(hole[1]), width: dp(hole[2] - hole[0]), height: dp(hole[3] - hole[1]))
        }
        if let data = fields.wallpaper.flatMap({ Data(base64Encoded: $0) }), !data.isEmpty, data.count <= Self.largestWallpaper {
            wallpaper = data
        }
    }
}
