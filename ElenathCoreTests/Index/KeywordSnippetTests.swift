import Foundation
import Testing

@testable import ElenathCore

/// Snippets for results found by words, made from bounded text (review C, finding 1: SQLite's `snippet()` took
/// seconds over a big note).
@Suite("Keyword snippets")
struct KeywordSnippetTests {
    private func marked(_ snippet: MarkedText) -> [String] {
        snippet.marks.map { (snippet.text as NSString).substring(with: $0) }
    }

    @Test("Whole words are marked, and the last word of the search as the start of a word")
    func wordsAndPrefix() {
        let snippet = KeywordSnippet.make(
            of: "Torque turns a wheel. Tor is not a word here; torques are.", words: ["wheel", "tor"])
        #expect(snippet.text.hasPrefix("Torque turns a wheel."))
        #expect(marked(snippet) == ["Torque", "wheel", "Tor", "torques"])
        // Not the last word: whole words only.
        let whole = KeywordSnippet.make(of: "Torque and tor.", words: ["tor", "and"])
        #expect(marked(whole) == ["and", "tor"])
        // One letter matches a whole word only, as in the full-text query.
        #expect(marked(KeywordSnippet.make(of: "a b ab ba", words: ["b"])) == ["b"])
    }

    @Test("Case, diacritics, a word made of several and text without spaces")
    func foldingAndPhrases() {
        #expect(marked(KeywordSnippet.make(of: "Le CAFÉ du coin", words: ["cafe"])) == ["CAFÉ"])
        #expect(marked(KeywordSnippet.make(of: "Le cafe\u{301} du coin", words: ["café"])) == ["cafe\u{301}"])
        #expect(
            marked(KeywordSnippet.make(of: "I don't know, don and t", words: ["don't", "know"])) == ["don't", "know"])
        // In Japanese a whole sentence is one word: the search word inside it is marked.
        #expect(marked(KeywordSnippet.make(of: "今日は東京大学へ行く", words: ["東京"])) == ["東京"])
    }

    @Test("The snippet is a stretch around the first match, cut at whole characters, on one line")
    func window() {
        let before = String(repeating: "lorem ipsum ", count: 30)
        let text = before + "the wheel\nturns 😀 " + String(repeating: "dolor sit ", count: 40)
        let snippet = KeywordSnippet.make(of: text, words: ["wheel"])
        #expect(snippet.text.hasPrefix("…"))
        #expect(snippet.text.hasSuffix("…"))
        #expect(!snippet.text.contains("\n"))
        #expect(marked(snippet) == ["wheel"])
        #expect((snippet.text as NSString).length <= KeywordSnippet.before + KeywordSnippet.after + 2)
        // No split surrogate pair anywhere.
        #expect(snippet.text.utf16.count == String(decoding: Array(snippet.text.utf16), as: UTF16.self).utf16.count)
        #expect(!snippet.text.unicodeScalars.contains { $0 == "\u{FFFD}" })
    }

    @Test("A text whose words match only further on, or not at all, shows its start without marks")
    func noMatchInReach() {
        let far = String(repeating: "x ", count: KeywordSnippet.scanLength) + "wheel"
        let snippet = KeywordSnippet.make(of: far, words: ["wheel"])
        #expect(snippet.marks.isEmpty)
        #expect(snippet.text.hasPrefix("x x"))
        #expect(KeywordSnippet.make(of: "", words: ["wheel"]) == MarkedText(text: ""))
        #expect(KeywordSnippet.make(of: "Only the title matched.", words: ["lecture"]).marks.isEmpty)
    }

    @Test("Two letters over a big note or text file take time that grows with its size, not its square")
    func linearOverBigRows() async throws {
        var best: [Int: Duration] = [:]
        for size in [65_536, 1_048_576] {
            let fixture = try await LibraryFixture()
            defer { fixture.remove() }
            _ = try await fixture.space("Uni")
            let text = String(repeating: "the theory then ", count: size / 16)
            try fixture.write("# Long\n\n" + text, to: "Uni/Long.md")
            try fixture.write(text, to: "Uni/Attachments/Transcript.txt")
            for number in 1...20 {
                try fixture.write("Note \(number) on the theme.\n", to: "Uni/Note \(number).md")
            }
            let indexer = fixture.indexer()
            await indexer.refreshAll()
            await indexer.readAllFiles()
            let retrieval = fixture.retrieval()
            let query = SearchQuery(text: "th", limit: 60)
            let warm = try await retrieval.search(query, from: .everywhere)
            #expect(warm.contains { $0.title == "Long" })
            #expect(warm.contains { $0.title == "Transcript.txt" })
            #expect(warm.first { $0.title == "Long" }?.snippet.marks.isEmpty == false)
            let clock = ContinuousClock()
            var times: [Duration] = []
            for _ in 0..<3 {
                let start = clock.now
                _ = try await retrieval.search(query, from: .everywhere)
                times.append(clock.now - start)
            }
            best[size] = times.min()
        }
        let small = try #require(best[65_536])
        let large = try #require(best[1_048_576])
        #expect(large < .seconds(5), "\(large) for 1 MB")
        // Linear work takes about 16 times as long; quadratic, 256 times.
        #expect(large < .milliseconds(100) || large < small * 40, "\(small) for 64 KB, \(large) for 1 MB")
    }
}
