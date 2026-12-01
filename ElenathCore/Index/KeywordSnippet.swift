import Foundation

/// Snippets for results found by their words, made from a bounded stretch of text (docs/ARCHITECTURE.md,
/// "Search"): the stretch around the first place the search's words match, as the full-text index matches them,
/// with each match in it marked.
///
/// SQLite's own `snippet()` takes time that grows with the square of a row's matches, and SQLite works it out for
/// every row it sorts: two letters typed over a 1 MB note took seconds. Here only the first `scanLength` units
/// of a text are looked through, once, so a snippet costs the same for any size of note.
enum KeywordSnippet {
    /// How much of a text is looked through for the first match, in UTF-16 units. A text whose words match only
    /// further on (or only in its title or tags) shows its start.
    static let scanLength = 32_768
    /// How far the snippet reaches before and after the start of the first match, in UTF-16 units.
    static let before = 40
    static let after = 140

    /// The snippet of `text` for a search of `words`: the last word matches the start of a word when it has more
    /// than one character, as in the full-text query (`SearchTerms.fullTextQuery`).
    static func make(of text: String, words: [String]) -> MarkedText {
        let matcher = WordMatcher(words: words)
        let whole = text as NSString
        let scanEnd = boundary(in: whole, near: min(whole.length, scanLength))
        var words: [Word] = []
        var first: NSRange?
        WordMatcher.forEachWord(in: text) { range, folded in
            guard let start = first?.location else {
                // Looking for the first match, as far as `scanLength`.
                guard range.location < scanEnd else { return false }
                words.append(Word(range: range, folded: folded))
                first = matcher.match(endingAt: words.count - 1, in: words)
                return true
            }
            // Then on to the end of the snippet it makes, for the matches to mark there.
            guard range.location <= start + after else { return false }
            words.append(Word(range: range, folded: folded))
            return true
        }
        guard let first else {
            return clipped(whole, NSRange(location: 0, length: boundary(in: whole, near: before + after)), marks: [])
        }
        let start = boundary(in: whole, near: max(first.location - before, 0))
        let end = boundary(in: whole, near: min(first.location + after, whole.length))
        let window = NSRange(location: start, length: end - start)
        var marks: [NSRange] = []
        for index in words.indices {
            guard let match = matcher.match(endingAt: index, in: words),
                match.location >= window.location, NSMaxRange(match) <= NSMaxRange(window)
            else { continue }
            if let last = marks.last, NSMaxRange(last) > match.location {
                continue
            }
            marks.append(match)
        }
        return clipped(whole, window, marks: marks)
    }

    fileprivate struct Word {
        var range: NSRange
        var folded: String
    }

    /// `range` of `text` on one line (line breaks and tabs become spaces), without the spaces at its ends, with
    /// "…" where it cuts the text, and `marks` (ranges of `text`) moved to match.
    private static func clipped(_ text: NSString, _ range: NSRange, marks: [NSRange]) -> MarkedText {
        var units = Array(text.substring(with: range).utf16)
        for index in units.indices where units[index] == 0x0A || units[index] == 0x0D || units[index] == 0x09 {
            units[index] = 0x20
        }
        var leading = 0
        while leading < units.count, units[leading] == 0x20 {
            leading += 1
        }
        var trailing = units.count
        while trailing > leading, units[trailing - 1] == 0x20 {
            trailing -= 1
        }
        let prefix = range.location > 0 ? "…" : ""
        let suffix = NSMaxRange(range) < text.length ? "…" : ""
        let body = String(decoding: units[leading..<trailing], as: UTF16.self)
        let shift = (prefix as NSString).length - leading - range.location
        let kept = marks.compactMap { mark -> NSRange? in
            let location = mark.location + shift
            guard location >= (prefix as NSString).length,
                location + mark.length <= (prefix as NSString).length + (trailing - leading)
            else { return nil }
            return NSRange(location: location, length: mark.length)
        }
        return MarkedText(text: prefix + body + suffix, marks: kept)
    }

    /// `location` moved back to the start of the character it falls in, so a cut never splits one.
    private static func boundary(in text: NSString, near location: Int) -> Int {
        guard location > 0, location < text.length else { return min(max(location, 0), text.length) }
        return text.rangeOfComposedCharacterSequence(at: location).location
    }
}

/// The words of a search, matched the way the index's tokenizer matches them (`unicode61 remove_diacritics 2`):
/// a word is a run of letters, digits and private-use characters (with the marks on them), compared without case
/// and diacritics; each search word is the run of words it is made of ("don't" is "don" then "t"); the last search
/// word's last word matches the start of a word. In a script written without spaces a whole run of text is one
/// word, so there a search word matches anywhere inside one.
struct WordMatcher {
    private let phrases: [[String]]
    private let unspaced: [Bool]
    private let lastIsPrefix: Bool

    init(words: [String]) {
        var phrases: [[String]] = []
        var unspaced: [Bool] = []
        for word in words {
            var parts: [String] = []
            WordMatcher.forEachWord(in: word) { _, folded in
                parts.append(folded)
                return true
            }
            guard !parts.isEmpty else { continue }
            phrases.append(parts)
            unspaced.append(word.unicodeScalars.contains { $0.value >= 0x2E80 })
        }
        self.phrases = phrases
        self.unspaced = unspaced
        lastIsPrefix = (words.last?.unicodeScalars.count ?? 0) > 1 && !phrases.isEmpty
    }

    /// The range of a search word that ends with word `index` of `words`, the first search word's if several do.
    fileprivate func match(endingAt index: Int, in words: [KeywordSnippet.Word]) -> NSRange? {
        for (number, phrase) in phrases.enumerated() where phrase.count <= index + 1 {
            let first = index + 1 - phrase.count
            let isLast = number == phrases.count - 1
            var matches = true
            for (offset, part) in phrase.enumerated() {
                let word = words[first + offset]
                if unspaced[number] {
                    // Inside a run of text written without spaces: the search word itself is marked.
                    guard phrase.count == 1, let inner = word.folded.range(of: part) else {
                        matches = false
                        break
                    }
                    let before = word.folded[..<inner.lowerBound].utf16.count
                    return NSRange(location: word.range.location + before, length: part.utf16.count)
                }
                let isPrefix = isLast && lastIsPrefix && offset == phrase.count - 1
                if isPrefix ? !word.folded.hasPrefix(part) : word.folded != part {
                    matches = false
                    break
                }
            }
            if matches {
                let start = words[first].range.location
                return NSRange(location: start, length: NSMaxRange(words[index].range) - start)
            }
        }
        return nil
    }

    /// Calls `visit` with each word of `text` that starts before `limit` (in UTF-16 units) and its folded form,
    /// in order, until `visit` returns false.
    static func forEachWord(in text: String, limit: Int = .max, _ visit: (NSRange, String) -> Bool) {
        var offset = 0
        var start: Int?
        var scalars = String.UnicodeScalarView()
        func finish() -> Bool {
            guard let begin = start else { return true }
            start = nil
            let folded = String(scalars).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            scalars = String.UnicodeScalarView()
            return visit(NSRange(location: begin, length: offset - begin), folded)
        }
        for scalar in text.unicodeScalars {
            if isWordScalar(scalar) || (start != nil && isMark(scalar)) {
                if start == nil {
                    guard offset < limit else { break }
                    start = offset
                }
                scalars.append(scalar)
            } else if !finish() {
                return
            }
            offset += scalar.utf16.count
        }
        _ = finish()
    }

    /// Letters, digits and private-use characters: the tokenizer's default categories ("L* N* Co").
    private static func isWordScalar(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .decimalNumber,
            .letterNumber, .otherNumber, .privateUse:
            true
        default:
            false
        }
    }

    /// A combining mark: part of the word it follows (a diacritic the tokenizer takes away).
    private static func isMark(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .nonspacingMark, .spacingMark, .enclosingMark: true
        default: false
        }
    }
}
