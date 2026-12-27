import Foundation
import Testing
@testable import MirrorDesk
@testable import MirrorWords

/// Every text in the sources is in the catalog, in every language, and nothing else is.
@Suite("String catalog")
struct WordsTests {
    private struct Catalog: Decodable {
        struct Unit: Decodable { let value: String }
        struct Form: Decodable { let stringUnit: Unit }
        struct Plural: Decodable { let plural: [String: Form] }
        struct Text: Decodable {
            let stringUnit: Unit?
            let variations: Plural?
            var all: [String] { (stringUnit.map { [$0.value] } ?? []) + (variations?.plural.values.map(\.stringUnit.value) ?? []) }
        }
        struct Entry: Decodable { let localizations: [String: Text] }
        let strings: [String: Entry]
    }

    private static let sources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")

    private static func catalog() throws -> Catalog {
        try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: sources.appendingPathComponent("MirrorWords/Resources/Localizable.xcstrings")))
    }

    @Test("Every text in the code has its entry, and every entry its text")
    func complete() throws {
        var used: Set<String> = []
        for case let file as URL in try #require(FileManager.default.enumerator(at: Self.sources, includingPropertiesForKeys: nil)) where file.pathExtension == "swift" {
            var reader = SourceReader(try String(contentsOf: file, encoding: .utf8))
            used.formUnion(reader.keys())
        }
        let known = Set(try Self.catalog().strings.keys.map(SourceReader.withoutTypes))
        #expect(used.count > 300)
        #expect(used.subtracting(known).sorted() == [], "in the code, not in the catalog")
        #expect(known.subtracting(used).sorted() == [], "in the catalog, not in the code")
    }

    /// A wrong type in a text reads memory that is no text, so each translation has to take the same values.
    @Test("Urdu takes the same values as English")
    func values() throws {
        func values(_ text: String) -> [String] {
            text.matches(of: /%(?:(\d)\$)?(@|lld)/).enumerated().map { "\($1.1.map(String.init) ?? "\($0 + 1)")\($1.2)" }.sorted()
        }
        for (key, entry) in try Self.catalog().strings {
            let urdu = try #require(entry.localizations["ur"], "\(key)")
            for text in urdu.all + (entry.localizations["en"]?.all ?? []) { #expect(values(text) == values(key), "\(key)") }
        }
    }

    @Test("A text comes in the language that is asked for, with its plural")
    func finds() {
        #expect(words("Cancel") == "Cancel")
        #expect(CopyChip.Kind.files(1).title == "1 file copied" && CopyChip.Kind.files(3).title == "3 files copied")
        Words.$language.withValue("ur") {
            #expect(words("Cancel") == "منسوخ کریں")
            let name = "a.jpg"
            #expect(words("\(name) is in Download").contains("a.jpg"))
            // Digits and a mark of direction may stand around a number.
            #expect(CopyChip.Kind.files(3).title.contains("فائلیں") && CopyChip.Kind.files(1).title.contains("فائل "))
        }
    }

    @Test("An Urdu sentence that begins with a Latin word starts at the right")
    func direction() {
        Words.$language.withValue("ur") {
            #expect(words("macOS blocks Mirror").hasPrefix("\u{200F}macOS"))
            #expect(words("Wi-Fi") == "Wi-Fi")
        }
        #expect(words("macOS blocks Mirror") == "macOS blocks Mirror")
    }

    /// The types come from the compiler, not from the text: a wrong %lld in the catalog shows up as English here.
    @Test("Numbers find their entry")
    func numbers() {
        let whole = 3, name = "a"
        Words.$language.withValue("ur") {
            for text in [words("and \(whole) more"), words("\(whole)%, charging"), words("Mirror, \(name): \(whole)%"), words("\(whole) percent"),
                         words(" (+\(whole) more)"), words("\(whole) of \(whole)")] {
                #expect(text.contains { ("\u{0600}"..."\u{06FF}").contains($0) }, "\(text)")
            }
        }
    }
}

/// Reads the keys in `words("...")` out of Swift source. A value in the text becomes "%".
private struct SourceReader {
    private let text: [Character]
    private var place = 0
    private var found: Set<String> = []

    init(_ source: String) { text = Array(source) }

    static func withoutTypes(_ key: String) -> String {
        key.replacing("%%", with: "\u{1}").replacing("%lld", with: "%").replacing("%@", with: "%").replacing("\u{1}", with: "%%")
    }

    mutating func keys() -> Set<String> {
        while place < text.count {
            if starts("//") { while place < text.count, text[place] != "\n" { place += 1 } }
            else if starts("#\"") { place += 2; while place < text.count, !starts("\"#") { place += 1 }; place += 2 }
            else if text[place] == "\"" { literal() }
            else { place += 1 }
        }
        return found
    }

    private func starts(_ part: String) -> Bool { text[place...].starts(with: part) }

    private mutating func literal() {
        let isKey = String(text[max(0, place - 6)..<place]) == "words("
        let quote = starts("\"\"\"") ? "\"\"\"" : "\""
        var key = "", hasValues = false
        place += quote.count
        while place < text.count, !starts(quote) {
            if starts("\\(") {
                (key, hasValues) = (key + "\u{2}", true)
                place += 2
                value()
            } else if text[place] == "\\" {
                key.append(text[place + 1] == "n" ? "\n" : text[place + 1])
                place += 2
            } else {
                key.append(text[place])
                place += 1
            }
        }
        place += quote.count
        guard isKey else { return }
        if quote.count == 3 {
            let lines = key.split(separator: "\n", omittingEmptySubsequences: false).dropFirst(), indent = lines.last?.count ?? 0
            key = lines.dropLast().map { $0.dropFirst(indent) }.joined(separator: "\n")
        }
        if hasValues { key = key.replacing("%", with: "%%") }
        found.insert(key.replacing("\u{2}", with: "%"))
    }

    private mutating func value() {
        var depth = 1
        while depth > 0, place < text.count {
            if text[place] == "\"" { literal(); continue }
            depth += text[place] == "(" ? 1 : text[place] == ")" ? -1 : 0
            place += 1
        }
    }
}
