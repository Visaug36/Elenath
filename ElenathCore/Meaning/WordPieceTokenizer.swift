import Foundation

/// BERT's uncased WordPiece tokenizer, as Hugging Face's `tokenizers` (0.23.3) reads it for the four candidate
/// embedding models: their `tokenizer.json` files share the normalizer, the pre-tokenizer, the WordPiece model and
/// the vocabulary, so one tokenizer serves them all (docs/ARCHITECTURE.md, "The candidates' tokenizer").
/// `WordPieceTokenizerTests` holds it to the reference's ids for a fixed set of texts.
///
/// Text is data: "[SEP]" written in a note is read as its characters, never as the token.
struct WordPieceTokenizer: Sendable {
    enum LoadError: Error, Equatable {
        /// A piece the tokenizer needs ("[CLS]", "[SEP]", "[UNK]", "[PAD]") isn't in the vocabulary.
        case missingPiece(String)
    }

    /// Before the text's pieces.
    let classID: Int32
    /// After them.
    let separatorID: Int32
    /// For a word no pieces make up.
    let unknownID: Int32
    /// What fills a shorter text's place in a batch.
    let paddingID: Int32

    /// A word longer than this, in Unicode scalars after normalizing, is one unknown piece.
    static let maximumWordLength = 100

    private let pieces: [String: Int32]
    /// The longest piece in Unicode scalars, "##" left out: no longer match is looked for.
    private let longestPiece: Int

    /// `vocabulary` holds one piece a line, its id its line number from 0 (`vocab.txt`).
    init(vocabulary: String) throws {
        var pieces: [String: Int32] = [:]
        var longest = 0
        var line = String.UnicodeScalarView()
        var id: Int32 = 0
        func add() {
            if line.last == "\r" {
                line.removeLast()
            }
            let piece = String(line)
            pieces[piece] = id
            longest = max(longest, line.count - (piece.hasPrefix("##") ? 2 : 0))
            id += 1
            line = String.UnicodeScalarView()
        }
        for scalar in vocabulary.unicodeScalars {
            if scalar == "\n" {
                add()
            } else {
                line.append(scalar)
            }
        }
        if !line.isEmpty {
            add()
        }
        func required(_ piece: String) throws -> Int32 {
            guard let id = pieces[piece] else { throw LoadError.missingPiece(piece) }
            return id
        }
        classID = try required("[CLS]")
        separatorID = try required("[SEP]")
        unknownID = try required("[UNK]")
        paddingID = try required("[PAD]")
        self.pieces = pieces
        longestPiece = longest
    }

    /// `[CLS]`, the text's pieces and `[SEP]`: at most `maximumLength` ids (2 or more), pieces at the end left out
    /// when the text is longer.
    func ids(for text: String, maximumLength: Int) -> [Int32] {
        precondition(maximumLength >= 2, "a text needs room for [CLS] and [SEP]")
        let room = maximumLength - 2
        var ids: [Int32] = [classID]
        for word in Self.words(in: Self.normalized(text)) {
            guard ids.count - 1 < room else { break }
            appendPieces(of: Array(word.unicodeScalars), to: &ids)
        }
        if ids.count - 1 > room {
            ids.removeLast(ids.count - 1 - room)
        }
        ids.append(separatorID)
        return ids
    }

    /// The word's pieces, longest first and "##" after the first; one unknown piece for a word that is too long or
    /// has a part no piece matches.
    private func appendPieces(of word: [Unicode.Scalar], to ids: inout [Int32]) {
        guard word.count <= Self.maximumWordLength else {
            ids.append(unknownID)
            return
        }
        var found: [Int32] = []
        var start = 0
        while start < word.count {
            var end = min(word.count, start + longestPiece)
            var match: Int32?
            while end > start {
                var candidate = start > 0 ? "##" : ""
                candidate.unicodeScalars.append(contentsOf: word[start..<end])
                if let id = pieces[candidate] {
                    match = id
                    break
                }
                end -= 1
            }
            guard let match else {
                ids.append(unknownID)
                return
            }
            found.append(match)
            start = end
        }
        ids.append(contentsOf: found)
    }

    // MARK: - Normalizing

    /// The text as the reference's BERT normalizer leaves it: controls, formats and private use removed and
    /// whitespace made a space; Chinese characters spaced; decomposed, without nonspacing marks; lowercased one
    /// scalar at a time. Unicode as of 8.0 decides what is what (`category(of:)`).
    static func normalized(_ text: String) -> String {
        var cleaned = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x09, 0x0A, 0x0D, 0x20:
                cleaned.append(" ")
            case 0x00..<0x20, 0x7F, 0xFFFD:
                continue
            case 0x21..<0x7F:
                cleaned.append(scalar)
            default:
                if isRemoved(scalar) {
                    continue
                } else if scalar.properties.isWhitespace {
                    cleaned.append(" ")
                } else if isChinese(scalar) {
                    cleaned.append(" ")
                    cleaned.append(scalar)
                    cleaned.append(" ")
                } else {
                    cleaned.append(scalar)
                }
            }
        }
        // Decomposed as Unicode 8.0 would: a scalar assigned later isn't, and ends a run.
        var normalized = String.UnicodeScalarView()
        var run = String.UnicodeScalarView()
        var runIsASCII = true
        func endRun() {
            guard !run.isEmpty else { return }
            let decomposed = runIsASCII ? run : String(run).decomposedStringWithCanonicalMapping.unicodeScalars
            for scalar in decomposed where scalar.isASCII || category(of: scalar) != .nonspacingMark {
                appendLowercased(scalar, to: &normalized)
            }
            run = String.UnicodeScalarView()
            runIsASCII = true
        }
        for scalar in cleaned {
            if scalar.isASCII || isInUnicode8(scalar) {
                run.append(scalar)
                runIsASCII = runIsASCII && scalar.isASCII
            } else {
                endRun()
                appendLowercased(scalar, to: &normalized)
            }
        }
        endRun()
        return String(normalized)
    }

    /// The normalized text's words: split at whitespace, each punctuation mark a word of its own.
    static func words(in normalized: String) -> [String] {
        var words: [String] = []
        var word = String.UnicodeScalarView()
        func endWord() {
            if !word.isEmpty {
                words.append(String(word))
                word = String.UnicodeScalarView()
            }
        }
        for scalar in normalized.unicodeScalars {
            if scalar.properties.isWhitespace {
                endWord()
            } else if isPunctuation(scalar) {
                endWord()
                words.append(String(scalar))
            } else {
                word.append(scalar)
            }
        }
        endWord()
        return words
    }

    private static func appendLowercased(_ scalar: Unicode.Scalar, to text: inout String.UnicodeScalarView) {
        if scalar.isASCII {
            let value = scalar.value
            text.append((0x41...0x5A).contains(value) ? Unicode.Scalar(UInt8(value + 0x20)) : scalar)
        } else {
            text.append(contentsOf: scalar.properties.lowercaseMapping.unicodeScalars)
        }
    }

    // MARK: - Unicode as the reference reads it

    /// Removed before anything else: controls (but tab, newline and return), formats and private use.
    private static func isRemoved(_ scalar: Unicode.Scalar) -> Bool {
        switch category(of: scalar) {
        case .control, .format, .privateUse, .surrogate: true
        default: false
        }
    }

    /// ASCII's punctuation, symbols such as "$" and "+" included, and Unicode's.
    private static func isPunctuation(_ scalar: Unicode.Scalar) -> Bool {
        if scalar.isASCII {
            let value = scalar.value
            return (0x21...0x2F).contains(value) || (0x3A...0x40).contains(value) || (0x5B...0x60).contains(value)
                || (0x7B...0x7E).contains(value)
        }
        switch category(of: scalar) {
        case .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation, .initialPunctuation,
            .finalPunctuation, .otherPunctuation:
            return true
        default:
            return false
        }
    }

    /// The blocks of Chinese characters the reference spaces. The sixth starts at U+2B920 there, not at U+2B820 as
    /// in Google's original.
    private static func isChinese(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x4E00...0x9FFF, 0x3400...0x4DBF, 0x20000...0x2A6DF, 0x2A700...0x2B73F, 0x2B740...0x2B81F,
            0x2B920...0x2CEAF, 0xF900...0xFAFF, 0x2F800...0x2FA1F:
            true
        default:
            false
        }
    }

    /// The scalar's general category in the reference's Unicode 8.0 tables: nil for a scalar assigned later, and
    /// the old category for the few that changed since.
    static func category(of scalar: Unicode.Scalar) -> Unicode.GeneralCategory? {
        if let old = changedSinceUnicode8[scalar.value] {
            return old
        }
        return isInUnicode8(scalar) ? scalar.properties.generalCategory : nil
    }

    /// Whether the scalar was assigned by Unicode 8.0.
    private static func isInUnicode8(_ scalar: Unicode.Scalar) -> Bool {
        guard let age = scalar.properties.age else { return false }
        return (age.major, age.minor) <= (8, 0)
    }

    /// Scalars whose general category changed between Unicode 8.0 and Swift's, with the one they had: found by
    /// comparing the reference with Swift's data over every assigned scalar.
    private static let changedSinceUnicode8: [UInt32: Unicode.GeneralCategory] = [
        0x1734: .nonspacingMark,  // HANUNOO SIGN PAMUDPOD
        0x1171E: .nonspacingMark,  // AHOM CONSONANT SIGN MEDIAL RA
        0x1885: .otherLetter,  // MONGOLIAN LETTER ALI GALI BALUDA
        0x1886: .otherLetter,  // MONGOLIAN LETTER ALI GALI THREE BALUDA
        0xA9BD: .spacingMark,  // JAVANESE CONSONANT SIGN KERET
        0x111C9: .otherPunctuation,  // SHARADA SANDHI MARK
        0x166D: .otherPunctuation,  // CANADIAN SYLLABICS CHI SIGN
    ]
}
