import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import MirrorDesk
@testable import MirrorLink

/// What the Mac keeps about the look of the phone. All of it comes from outside.
@Suite("Saved phone")
struct PhoneLookTests {
    private func jpeg(_ width: Int, _ height: Int) throws -> Data {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(red: 0.8, green: 0.3, blue: 0.2, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let data = NSMutableData()
        let file = try #require(CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil))
        CGImageDestinationAddImage(file, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(file))
        return data as Data
    }

    @Test("The helper's line, in dp")
    func line() throws {
        let look = try PhoneLook(output: "WARNING: linker\n{\"dpi\":420,\"corner\":50,\"hole\":[490,0,599,108],\"wallpaper\":\"AQID\"}\n")
        #expect(abs((look.corner ?? 0) - 19.05) < 0.01 && look.wallpaper == Data([1, 2, 3]))
        #expect(abs((look.hole?.x ?? 0) - 186.67) < 0.01 && look.hole?.y == 0)
        #expect(try PhoneLook(output: "{\"dpi\":320}") == PhoneLook())
    }

    @Test("Impossible parts are left out, an impossible line is an error", arguments: [
        "\"corner\":-4", "\"corner\":90000", "\"hole\":[1,2]", "\"hole\":[9,0,5,10]", "\"hole\":[0,0,99999,10]", "\"wallpaper\":\"***\"", "\"wallpaper\":\"\"",
    ])
    func hostile(part: String) throws {
        #expect(try PhoneLook(output: "{\"dpi\":420,\(part)}") == PhoneLook())
        for line in ["", "Killed", "{\(part)}", "{\"dpi\":0}", "{\"dpi\":99999}", "{\"error\":\"no\"}", "{\"dpi\":\"420\"}"] {
            #expect(throws: PairingFailure.self) { try PhoneLook(output: line) }
        }
    }

    @Test("Saved, loaded, replaced and forgotten")
    func store() throws {
        let store = SavedLook(folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { store.forget() }
        #expect(store.load() == nil)
        let look = SavedPhone(name: "Pixel", screen: CGSize(width: 457, height: 990), look: PhoneLook(
            corner: 19, hole: .init(x: 1, y: 2, width: 3, height: 4), wallpaper: try jpeg(54, 117)))
        try store.save(look)
        #expect(store.load() == look && store.load()?.look.picture()?.width == 54)
        let live = SavedPhone(name: "Pixel", look: PhoneLook(corner: 19))
        try store.save(live)
        #expect(store.load() == live, "the old wallpaper must not stay behind a live one")
        store.forget()
        #expect(store.load() == nil && !FileManager.default.fileExists(atPath: store.folder.path))
    }

    @Test("A wallpaper is at most 1200 pixels high, and only a JPEG is one")
    func picture() throws {
        #expect(PhoneLook(wallpaper: try jpeg(1000, 2400)).picture()?.height == 1200)
        #expect(PhoneLook(wallpaper: Data("GIF89a".utf8)).picture() == nil && PhoneLook().picture() == nil)
    }

    @Test("The phone lost its pairing")
    func unpaired() {
        #expect(throws: PairingFailure.unpaired) {
            try HelperAnswer(output: "{\"error\":\"No Mac is paired. Expected its certificate in /data/local/tmp/mirror-helper/mac.crt.\"}")
        }
    }

    @Test("A phone without USB debugging is one that only charges. A disk or a keyboard of the same maker is not", arguments: [
        (0x18d1, [[6, 1, 1]], true), (0x18d1, [[6, 1, 1], [0xff, 0x42, 1]], false), (0x18d1, [], true),
        (0x04e8, [[8, 6, 0x62]], false), (0x0b05, [[3, 1, 1]], false), (0x05ac, [[6, 1, 1]], false),
    ] as [(Int, [[Int]], Bool)])
    func charging(vendor: Int, interfaces: [[Int]], isPhone: Bool) {
        let device = UsbPhones.Device(vendor: vendor, interfaces: interfaces)
        #expect(device.isChargingPhone == isPhone)
        #expect(device.offersDebugging == interfaces.contains([0xff, 0x42, 1]))
    }
}
