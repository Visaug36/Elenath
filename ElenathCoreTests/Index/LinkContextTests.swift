import Foundation
import Testing

@testable import ElenathCore

/// The line "Linked from" shows for a link (review C, finding 2: a line of thousands of links took minutes to
/// index, since each link copied the whole line).
@Suite("Link context")
struct LinkContextTests {
    private func record(_ text: String) -> NoteRecord {
        NoteRecord(path: ItemPath("Links.md")!, data: Data(text.utf8), info: nil, timeZone: .gmt)
    }

    @Test("A short line is shown whole, without the spaces at its ends")
    func shortLine() {
        let note = record("# Week 1\n\n  See [[Lecture 7]] for torque.  \nNext line.\n")
        #expect(note.links.map(\.context) == ["See [[Lecture 7]] for torque."])
    }

    @Test("A long line shows the part around the link, never more than the context's length")
    func longLine() {
        let before = String(repeating: "word ", count: 200)
        let after = String(repeating: " more", count: 200)
        let note = record(before + "[[Lecture 7]]" + after)
        let context = try? #require(note.links.first?.context)
        #expect(context?.contains("[[Lecture 7]]") == true)
        #expect((context.map { ($0 as NSString).length } ?? .max) <= NoteRecord.contextLength)
        // A link right at the start of a long line shows the line's start.
        let first = record("[[Lecture 7]]" + after)
        #expect(first.links.first?.context.hasPrefix("[[Lecture 7]] more") == true)
    }

    @Test("A line of thousands of links is indexed in time that grows with its length")
    func manyLinksOnOneLine() {
        HostileInputTests.expectLinear(
            "a line of links", size: 4_000, make: { String(repeating: "[[Lecture 7]] and ", count: $0) }
        ) { text in
            _ = record(text)
        }
        #expect(record(String(repeating: "[[Lecture 7]] and ", count: 100)).links.count == 100)
    }
}
