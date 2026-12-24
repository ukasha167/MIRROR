import CommonCrypto
import CryptoKit
import Foundation
@testable import MirrorLink

/// Packs a key and its certificate as PKCS #12 (RFC 7292), the only public way to a `SecIdentity`
/// without a keychain. The result stays inside this process, so the old ciphers that Apple's reader
/// needs protect nothing here and the password is random and used once.
///
/// ```text
/// PFX: version 3, content, MAC
///   content: certificate bag, encrypted key bag
/// ```
/// Both bags carry the same local key id. The reader pairs a key with its certificate by it.
enum PKCS12 {
    enum Failure: Error, Equatable { case encryption(status: CCCryptorStatus) }

    static func pack(key: P256.Signing.PrivateKey, certificate: Data, password: String) throws -> Data {
        let salt = Data((0..<8).map { _ in UInt8.random(in: .min ... .max) })
        let data = DER.object(1, 2, 840, 113549, 1, 7, 1)
        let keyID = DER.set(DER.sequence(DER.object(1, 2, 840, 113549, 1, 9, 21), DER.set(DER.octets(Data([1])))))

        let certificateBag = DER.sequence(
            DER.object(1, 2, 840, 113549, 1, 12, 10, 1, 3),
            DER.tagged(0, DER.sequence(DER.object(1, 2, 840, 113549, 1, 9, 22, 1), DER.tagged(0, DER.octets(certificate)))),
            keyID
        )
        let encryptedKey = DER.sequence(
            // SHA-1 and triple DES, which every macOS can read
            DER.sequence(DER.object(1, 2, 840, 113549, 1, 12, 1, 3), DER.sequence(DER.octets(salt), DER.integer(1))),
            DER.octets(try encrypt(
                key.derRepresentation,
                key: derive(.key, count: 24, password: password, salt: salt),
                iv: derive(.iv, count: 8, password: password, salt: salt)
            ))
        )
        let keyBag = DER.sequence(DER.object(1, 2, 840, 113549, 1, 12, 10, 1, 2), DER.tagged(0, encryptedKey), keyID)

        let bags = DER.sequence(certificateBag, keyBag)
        let content = DER.sequence(DER.sequence(data, DER.tagged(0, DER.octets(bags))))
        let macKey = SymmetricKey(data: derive(.mac, count: 20, password: password, salt: salt))
        let mac = Data(HMAC<Insecure.SHA1>.authenticationCode(for: content, using: macKey))
        let sha1 = DER.sequence(DER.object(1, 3, 14, 3, 2, 26), DER.element(0x05, Data()))
        return DER.sequence(
            DER.integer(3),
            DER.sequence(data, DER.tagged(0, DER.octets(content))),
            DER.sequence(DER.sequence(sha1, DER.octets(mac)), DER.octets(salt), DER.integer(1))
        )
    }

    /// The input block of SHA-1.
    private static let blockSize = 64

    private enum Purpose: UInt8 { case key = 1, iv = 2, mac = 3 }

    /// The key derivation of RFC 7292 appendix B.2 with one round of SHA-1.
    private static func derive(_ purpose: Purpose, count: Int, password: String, salt: Data) -> Data {
        let password = password.utf16.reduce(into: Data()) { $0.append(contentsOf: [UInt8($1 >> 8), UInt8($1 & 0xff)]) }
        let prefix = Data(repeating: purpose.rawValue, count: blockSize)
        var input = [UInt8](fill(salt) + fill(password + Data([0, 0])))
        var out = Data()
        while true {
            let hash = [UInt8](Insecure.SHA1.hash(data: prefix + input))
            out.append(contentsOf: hash)
            if out.count >= count { return out.prefix(count) }
            // Add the hash, repeated to a block, plus 1 to each block of the input.
            for block in stride(from: 0, to: input.count, by: blockSize) {
                var carry = 1
                for index in (0..<blockSize).reversed() {
                    carry += Int(input[block + index]) + Int(hash[index % hash.count])
                    input[block + index] = UInt8(carry & 0xff)
                    carry >>= 8
                }
            }
        }
    }

    /// Repeats `data` up to the next whole block.
    private static func fill(_ data: Data) -> Data {
        Data((0..<(data.count + blockSize - 1) / blockSize * blockSize).map { data[data.startIndex + $0 % data.count] })
    }

    private static func encrypt(_ plain: Data, key: Data, iv: Data) throws -> Data {
        var out = Data(count: plain.count + kCCBlockSize3DES)
        let size = out.count
        var written = 0
        let status = out.withUnsafeMutableBytes { out in
            plain.withUnsafeBytes { plain in
                key.withUnsafeBytes { key in
                    iv.withUnsafeBytes { iv in
                        CCCrypt(
                            CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithm3DES), CCOptions(kCCOptionPKCS7Padding),
                            key.baseAddress, key.count, iv.baseAddress,
                            plain.baseAddress, plain.count, out.baseAddress, size, &written
                        )
                    }
                }
            }
        }
        guard status == kCCSuccess else { throw Failure.encryption(status: status) }
        return out.prefix(written)
    }
}
