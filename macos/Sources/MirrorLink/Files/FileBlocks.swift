import CryptoKit
import Foundation

/// Reads one file of the Mac in blocks. For one thread at a time.
final class FileBlocks: @unchecked Sendable {
    static let hashSize = 32

    private let handle: FileHandle
    private let size: UInt64

    init(_ file: FileManifest.File) throws {
        handle = try FileHandle(forReadingFrom: file.source)
        size = file.size
    }

    deinit { try? handle.close() }

    var count: Int { Int((size + FileUpload.block - 1) / FileUpload.block) }

    /// Nil when the file has become shorter.
    func read(_ index: Int) throws -> (data: Data, hash: Data)? {
        let start = UInt64(index) * FileUpload.block
        let length = Int(min(FileUpload.block, size - start))
        try handle.seek(toOffset: start)
        guard let data = try handle.read(upToCount: length), data.count == length else { return nil }
        return (data, Data(SHA256.hash(data: data)))
    }

    /// How many blocks from the start are the same in `hashes`, which came from the phone.
    func matching(_ hashes: Data) throws -> Int {
        let held = [UInt8](hashes)
        var index = 0
        while index < min(count, held.count / Self.hashSize) {
            let expected = held[index * Self.hashSize ..< (index + 1) * Self.hashSize]
            let isSame = try autoreleasepool { try read(index)?.hash.elementsEqual(expected) ?? false }
            if !isSame { break }
            index += 1
        }
        return index
    }
}
