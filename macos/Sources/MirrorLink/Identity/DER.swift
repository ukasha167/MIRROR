import Foundation

/// Writes the few DER elements that a certificate and a PKCS #12 file need.
///
/// | Bytes  | Field   | Meaning                                                             |
/// | ------ | ------- | ------------------------------------------------------------------- |
/// | 0      | tag     | One of the values below                                             |
/// | 1 on   | length  | One byte below 128, else 0x80 + n and then n bytes, big-endian      |
/// | then   | content | The value, or the elements inside                                   |
enum DER {
    static func element(_ tag: UInt8, _ content: Data) -> Data {
        var out = Data([tag])
        if content.count < 0x80 {
            out.append(UInt8(content.count))
        } else {
            let bytes = withUnsafeBytes(of: UInt32(content.count).bigEndian) { Data($0.drop { $0 == 0 }) }
            out.append(0x80 | UInt8(bytes.count))
            out.append(bytes)
        }
        return out + content
    }

    static func sequence(_ parts: Data...) -> Data { element(0x30, joined(parts)) }
    static func set(_ parts: Data...) -> Data { element(0x31, joined(parts)) }
    /// `[number]` around `parts`.
    static func tagged(_ number: UInt8, _ parts: Data...) -> Data { element(0xa0 | number, joined(parts)) }
    static func octets(_ content: Data) -> Data { element(0x04, content) }
    /// The first content byte says that no bit at the end is unused.
    static func bits(_ content: Data) -> Data { element(0x03, Data([0]) + content) }
    static func utf8(_ text: String) -> Data { element(0x0c, Data(text.utf8)) }
    static func integer(_ value: UInt8) -> Data { positiveInteger(Data([value])) }

    /// `magnitude` is big-endian and unsigned. A leading zero keeps the number positive.
    static func positiveInteger(_ magnitude: Data) -> Data {
        let short = Data(magnitude.drop { $0 == 0 })
        let needsZero = short.first.map { $0 >= 0x80 } ?? true
        return element(0x02, needsZero ? Data([0]) + short : short)
    }

    /// `YYYYMMDDHHMMSSZ`.
    static func generalizedTime(_ text: String) -> Data { element(0x18, Data(text.utf8)) }

    static func object(_ numbers: UInt32...) -> Data {
        var content = Data([UInt8(numbers[0] * 40 + numbers[1])])
        for number in numbers.dropFirst(2) {
            var groups = [UInt8(number & 0x7f)]
            var rest = number >> 7
            while rest > 0 {
                groups.append(UInt8(rest & 0x7f) | 0x80)
                rest >>= 7
            }
            content.append(contentsOf: groups.reversed())
        }
        return element(0x06, content)
    }

    private static func joined(_ parts: [Data]) -> Data {
        parts.reduce(into: Data()) { $0.append($1) }
    }
}
