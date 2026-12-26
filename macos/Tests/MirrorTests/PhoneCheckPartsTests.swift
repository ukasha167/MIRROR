import Testing
@testable import MirrorDeskCLI

@Suite("Parts of the checks on a phone")
struct PhoneCheckPartsTests {
    @Test("The error names the first key that is missing, doubled or swapped")
    func difference() {
        let sent = (0..<40).map(TypeCheck.key).joined()
        #expect(sent.hasPrefix("abcdef") && sent.hasSuffix("9abcde"))
        var lost = sent
        lost.remove(at: lost.index(lost.startIndex, offsetBy: 2))
        #expect(TypeCheck.difference(sent, lost).contains("sent 40 keys, 39 arrived. From key 3 on: expected \"cdefghijklmn\", got \"defghijklmno\""))
        #expect(TypeCheck.difference(sent, "").contains("0 arrived. From key 1 on"))
    }

    @Test("Two pictures of the same screen are close, and another size is another screen")
    func pictures() {
        #expect(BackCheck.difference([10, 20], [11, 19]) == 1)
        #expect(BackCheck.difference([10, 20], [10]) == 255 && BackCheck.difference([], []) == 255)
    }
}
