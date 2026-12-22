import Foundation
import Testing

@testable import ElenathCore

@Suite("The candidates' tokenizer")
struct WordPieceTokenizerTests {
    /// `Fixtures/Tokenizer`, read from the source tree: the core's tests have no resources.
    static let fixtures = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Fixtures/Tokenizer", directoryHint: .isDirectory)

    /// What Hugging Face's tokenizer gives for each text (`scripts/embedding/tokenizer-reference.py`).
    struct Reference: Decodable {
        struct Case: Decodable {
            var text: String
            var ids: [Int32]
        }

        var tokenizers: String
        var cases: [Case]
    }

    static let tokenizer = Result {
        try WordPieceTokenizer(
            vocabulary: String(contentsOf: fixtures.appending(path: "vocab.txt"), encoding: .utf8))
    }

    static let reference = Result {
        try JSONDecoder().decode(Reference.self, from: Data(contentsOf: fixtures.appending(path: "reference.json")))
    }

    @Test("Every text gives the reference's ids")
    func matchesReference() throws {
        let tokenizer = try Self.tokenizer.get()
        let reference = try Self.reference.get()
        #expect(reference.tokenizers == "0.23.3")
        #expect(reference.cases.count >= 50)
        for (number, test) in reference.cases.enumerated() {
            #expect(tokenizer.ids(for: test.text, maximumLength: 100_000) == test.ids, "text \(number)")
        }
    }

    @Test("A text is cut to the model's length by its last pieces, keeping [CLS] and [SEP]")
    func truncation() throws {
        let tokenizer = try Self.tokenizer.get()
        for test in try Self.reference.get().cases {
            let pieces = test.ids.dropFirst().dropLast()
            for length in [2, 3, 8, 128, 256, 512] {
                let expected = [tokenizer.classID] + pieces.prefix(length - 2) + [tokenizer.separatorID]
                #expect(tokenizer.ids(for: test.text, maximumLength: length) == expected, "\(length)")
            }
        }
        // The long text has more than 512 pieces, so the cut matters.
        #expect(try Self.reference.get().cases.contains { $0.ids.count > 512 })
    }

    @Test("The special pieces have BERT's ids, and a vocabulary without one is refused")
    func specialPieces() throws {
        let tokenizer = try Self.tokenizer.get()
        #expect(tokenizer.paddingID == 0)
        #expect(tokenizer.unknownID == 100)
        #expect(tokenizer.classID == 101)
        #expect(tokenizer.separatorID == 102)
        #expect(throws: WordPieceTokenizer.LoadError.missingPiece("[CLS]")) {
            try WordPieceTokenizer(vocabulary: "[PAD]\n[UNK]\n[SEP]\n")
        }
    }

    @Test("A vocabulary's lines may end in a return and newline, and its last needs no newline")
    func lineEndings() throws {
        let tokenizer = try WordPieceTokenizer(vocabulary: "[PAD]\r\n[UNK]\r\n[CLS]\r\n[SEP]\r\nhello\r\n##s")
        #expect(tokenizer.ids(for: "Hellos hello", maximumLength: 16) == [2, 4, 5, 4, 3])
        #expect(tokenizer.ids(for: "Hello world", maximumLength: 16) == [2, 4, 1, 3])
    }

    @Test("It normalizes as the reference does: by scalar, with Unicode as of 8.0")
    func normalizing() {
        let cases: [(String, String)] = [
            ("ΟΔΟΣ", "οδοσ"),  // one scalar at a time: never a final ς
            ("İstanbul", "istanbul"),
            ("Ångström \u{212B}", "angstrom a"),
            ("a\u{0085}b a\u{000B}b a\u{200B}b a\u{E000}b", "ab ab ab ab"),  // removed, not spaced
            ("a\u{2028}b\u{00A0}c\u{3000}d", "a b c d"),
            ("a\u{2B920}b a\u{2B820}b", "a \u{2B920} b a\u{2B820}b"),
            ("\u{F900}", " \u{8C48} "),  // spaced, then decomposed
            ("\u{11938} \u{0897}\u{0301}", "\u{11938} \u{0897}"),  // newer than 8.0: kept as they are
            ("a\u{1734}b a\u{A9BD}b", "ab a\u{A9BD}b"),  // the categories they had in 8.0
            ("\u{0378}", "\u{0378}"),  // unassigned: kept
        ]
        for (text, normalized) in cases {
            #expect(WordPieceTokenizer.normalized(text) == normalized, "\(text.debugDescription)")
        }
    }

    @Test("Words split at whitespace and punctuation; other symbols stay in their word")
    func words() {
        #expect(
            WordPieceTokenizer.words(in: "a$b €5 great🥰 o’brien a\u{166D}b a\u{2E5D}b")
                == ["a", "$", "b", "€5", "great🥰", "o", "’", "brien", "a", "\u{166D}", "b", "a\u{2E5D}b"])
    }

    @Test("Tokenizing a thousand passages takes a moment, not the model's time")
    func speed() throws {
        let tokenizer = try Self.tokenizer.get()
        let passages = RetrievalBenchmark.timingPassages()
        let clock = ContinuousClock()
        let start = clock.now
        let total = passages.reduce(0) { $0 + tokenizer.ids(for: $1, maximumLength: 512).count }
        let elapsed = clock.now - start
        #expect(total > passages.count * 100)
        #expect(elapsed < .seconds(20), "\(elapsed)")
    }
}
