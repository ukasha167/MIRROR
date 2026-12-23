// Lowest-cost video path measured on 2026-12-24: 0.1 to 0.2% of one M1 core on a still picture, 3.9 to 5.8% while scrolling.
// Usage: floor <forwarded port> <width> <height>. Needs scrcpy-server 4.1 running with audio=false control=false.
import AppKit
import AVFoundation
import CoreMedia
import VideoToolbox

// Blocking socket thread, hardware decode, decoded surface set as the layer contents. No audio, no input.
let port = UInt16(CommandLine.arguments[1])!
let w = Double(CommandLine.arguments[2])!, h = Double(CommandLine.arguments[3])!
nonisolated(unsafe) let layer = CALayer()
layer.contentsGravity = .resizeAspect; layer.isOpaque = true
nonisolated(unsafe) var session: VTDecompressionSession?
func makeSession(_ f: CMFormatDescription) {
    let attrs = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
    VTDecompressionSessionCreate(allocator: nil, formatDescription: f, decoderSpecification: nil, imageBufferAttributes: attrs, outputCallback: nil, decompressionSessionOut: &session)
    if let session { VTSessionSetProperty(session, key: kVTDecompressionPropertyKey_RealTime, value: kCFBooleanTrue) }
}
nonisolated(unsafe) var frames = 0

func readFully(_ fd: Int32, _ p: UnsafeMutableRawPointer, _ n: Int) -> Bool {
    var got = 0
    while got < n { let r = recv(fd, p + got, n - got, MSG_WAITALL); if r <= 0 { return false }; got += r }
    return true
}
func be32(_ p: UnsafeRawPointer, _ o: Int) -> UInt32 { p.loadUnaligned(fromByteOffset: o, as: UInt32.self).bigEndian }

/// Rewrites Annex B start codes as lengths in place. Every NAL here uses a 4-byte start code.
func nalOffsets(_ p: UnsafeMutableRawPointer, _ n: Int) -> [Int] {
    var out: [Int] = [], from = 0
    let code: [UInt8] = [0, 0, 0, 1]
    // MediaCodec puts parameter sets and slice headers first; slices are found with memmem.
    while from < n - 4, let hit = memmem(p + from, n - from, code, 4) { let o = p.distance(to: hit); out.append(o); from = o + 4 }
    return out
}
func stream() {
    let fd = socket(AF_INET, SOCK_STREAM, 0)
    var a = sockaddr_in(); a.sin_family = sa_family_t(AF_INET); a.sin_port = port.bigEndian; a.sin_addr.s_addr = inet_addr("127.0.0.1")
    let ok = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, 16) } }
    guard ok == 0 else { print("connect failed"); exit(1) }
    let head = UnsafeMutableRawPointer.allocate(byteCount: 80, alignment: 16)
    guard readFully(fd, head, 69) else { print("no header"); exit(1) }
    var format: CMFormatDescription?
    while readFully(fd, head, 12) {
        let flags = head.load(as: UInt8.self)
        if flags & 0x80 != 0 { continue }               // session packet: size change
        let n = Int(be32(head, 8))
        let buf = malloc(n)!
        guard readFully(fd, buf, n) else { return }
        let offs = nalOffsets(buf, n)
        if flags & 0x40 != 0 {                           // config: VPS, SPS, PPS
            var ptrs: [UnsafePointer<UInt8>] = [], sizes: [Int] = []
            for (i, o) in offs.enumerated() {
                ptrs.append(UnsafePointer((buf + o + 4).assumingMemoryBound(to: UInt8.self)))
                sizes.append((i + 1 < offs.count ? offs[i + 1] : n) - o - 4)
            }
            CMVideoFormatDescriptionCreateFromHEVCParameterSets(allocator: nil, parameterSetCount: ptrs.count,
                parameterSetPointers: ptrs, parameterSetSizes: sizes, nalUnitHeaderLength: 4, extensions: nil, formatDescriptionOut: &format)
            free(buf); if let format { makeSession(format) }; continue
        }
        for (i, o) in offs.enumerated() {
            let len = UInt32((i + 1 < offs.count ? offs[i + 1] : n) - o - 4)
            (buf + o).storeBytes(of: len.bigEndian, as: UInt32.self)
        }
        var block: CMBlockBuffer?, sample: CMSampleBuffer?, size = n
        CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: buf, blockLength: n, blockAllocator: kCFAllocatorMalloc,
            customBlockSource: nil, offsetToData: 0, dataLength: n, flags: 0, blockBufferOut: &block)
        guard let block, let format else { continue }
        CMSampleBufferCreateReady(allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1,
            sampleTimingEntryCount: 0, sampleTimingArray: nil, sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &sample)
        guard let sample else { continue }
        guard let session else { continue }
        VTDecompressionSessionDecodeFrame(session, sampleBuffer: sample, flags: [._EnableAsynchronousDecompression, ._1xRealTimePlayback], infoFlagsOut: nil) { _, _, image, _, _ in
            guard let image, let surface = CVPixelBufferGetIOSurface(image)?.takeUnretainedValue() else { return }
            CATransaction.begin(); CATransaction.setDisableActions(true)
            layer.contents = surface
            CATransaction.commit(); CATransaction.flush()
        }
        frames += 1
    }
}
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let win = NSWindow(contentRect: NSRect(x: 200, y: 150, width: w / 1.5, height: h / 1.5), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
let view = NSView(); view.wantsLayer = true; view.layer = layer; win.contentView = view
win.title = "floor test"; win.makeKeyAndOrderFront(nil); app.activate()
let t = Thread { stream() }; t.qualityOfService = .userInteractive; t.start()
signal(SIGTERM, SIG_IGN)
let src = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
src.setEventHandler { print("frames \(frames)"); exit(0) }; src.resume()
app.run()
