import Foundation
import MirrorLink

/// The text field in use on the phone, as the Mac's text input sees it: the text around the caret, the selection
/// and the marked text. Positions count UTF-16 units from the start of the part that the phone sent.
///
/// The Mac's own changes count at once. The phone answers each with the number of the last one it has done, so
/// an answer from before the last change is left out.
struct PhoneText {
    /// The phone drops what it cannot type within a second. After this time its answer counts, whatever its number.
    static let patience = 1.5
    /// One message stays far under the limit of a `string`.
    static let longestPart = 4_000

    private(set) var kind = TextKind.none
    private(set) var text = NSMutableString()
    private(set) var selection = NSRange(location: 0, length: 0)
    private(set) var marked: NSRange?
    private(set) var caret: TextCaret?
    private var field: UInt32 = 0
    private var sequence: UInt32 = 0
    private var sentAt = -Double.infinity

    var isActive: Bool { kind != .none }

    /// True when the marked text is over, and the Mac's input method has to hear it.
    mutating func received(_ news: TextField, now: Double) -> Bool {
        let wasMarked = marked != nil
        let isNew = news.field != field || news.kind != kind
        guard isNew || news.sequence == sequence || now - sentAt > Self.patience else { return false }
        if isNew { caret = nil }
        field = news.field
        kind = news.kind
        text = NSMutableString(string: news.text)
        // The numbers come from an app.
        let start = min(Int(news.selectionStart), text.length)
        selection = NSRange(location: start, length: max(0, min(Int(news.selectionEnd), text.length) - start))
        if isNew || !news.marked {
            marked = nil
        } else if let old = marked, NSMaxRange(old) > text.length {
            marked = nil
        }
        return wasMarked && marked == nil
    }

    mutating func received(_ news: TextCaret) {
        if isActive, news.field == field { caret = news }
    }

    /// Everything that is typed, in parts that fit a message.
    mutating func insert(_ new: String, replacing range: NSRange, now: Double) -> [EditText] {
        var parts = Self.parts(new)
        let (before, length) = replace(range, with: new)
        selection = NSRange(location: selection.location, length: 0)
        marked = nil
        let first = edit(.insert, parts.removeFirst(), before, length, now: now)
        return [first] + parts.map { edit(.insert, $0, 0, 0, now: now) }
    }

    /// `inside` is the selection in the new marked text.
    mutating func mark(_ new: String, inside: NSRange, replacing range: NSRange, now: Double) -> EditText {
        let (before, length) = replace(range, with: new)
        let end = selection.location
        let size = (new as NSString).length
        marked = size == 0 ? nil : NSRange(location: end - size, length: size)
        let at = inside.location == NSNotFound ? size : min(max(0, inside.location), size)
        selection = NSRange(location: end - size + at, length: max(0, min(inside.length, size - at)))
        return edit(.mark, new, before, length, caret: at, now: now)
    }

    /// The marked text stays as it is. Nil when there is none.
    mutating func unmark(now: Double) -> EditText? {
        guard let marked else { return nil }
        selection = NSRange(location: NSMaxRange(marked), length: 0)
        self.marked = nil
        return edit(.unmark, "", 0, 0, now: now)
    }

    mutating func press(_ key: Int32, modifiers: Int32, now: Double) -> PressKey {
        sent(now)
        return PressKey(sequence: sequence, key: UInt16(clamping: key), modifiers: UInt32(bitPattern: modifiers))
    }

    /// Puts the text into this copy, with the caret after it. The result says what the phone has to take away
    /// first: `length` units, from `before` units left of the caret. It replaces marked and selected text by itself.
    private mutating func replace(_ range: NSRange, with new: String) -> (before: Int, length: Int) {
        var target = marked ?? selection
        var before = 0, length = 0
        if marked == nil, range.location != NSNotFound, range.length > 0, range != selection,
           range.location < selection.location, NSMaxRange(range) <= text.length,
           selection.location - range.location <= Int(UInt16.max) {
            target = range
            before = selection.location - range.location
            length = range.length
        }
        let old = selection.location
        text.replaceCharacters(in: target, with: new)
        let size = (new as NSString).length
        // A word further left: the caret stays where it was in the text.
        let end = length < before && marked == nil ? old + size - length : target.location + size
        selection = NSRange(location: end, length: 0)
        return (before, length)
    }

    private mutating func edit(_ action: TextAction, _ text: String, _ before: Int, _ length: Int, caret: Int? = nil, now: Double) -> EditText {
        sent(now)
        return EditText(sequence: sequence, action: action, before: UInt16(clamping: before), length: UInt16(clamping: length),
                        text: text, caret: UInt16(clamping: caret ?? (text as NSString).length))
    }

    private mutating func sent(_ now: Double) {
        sequence &+= 1
        sentAt = now
    }

    /// Never cuts a character in two.
    static func parts(_ text: String) -> [String] {
        var parts = [""]
        var size = 0
        for character in text {
            let units = character.utf16.count
            if size > 0, size + units > longestPart {
                parts.append("")
                size = 0
            }
            parts[parts.count - 1].append(character)
            size += units
        }
        return parts
    }
}
