import Foundation
import Testing

@testable import ElenathCore

/// What "[[" offers, and how fast (review C, finding 3).
@Suite("Link completion")
struct LinkCompletionListTests {
    private let space = SpaceID()

    private func note(_ path: String) -> NoteRef {
        NoteRef(container: .space(space), path: ItemPath(path)!)
    }

    private func list(_ notes: [NoteRef]) -> LinkCompletionList {
        LinkCompletionList(context: LinkContext(catalog: TitleCatalog(notes: notes), spaceNames: [space: "Uni"]))
    }

    @Test("Titles that start with what was typed come first, then those that contain it, in Finder's order")
    func order() {
        let source = note("Today.md")
        let notes = ["Lecture 10.md", "Lecture 2.md", "Old lecture.md", "Bread.md", "Today.md"].map(note)
        let completion = list(notes)
        #expect(
            completion.targets(matching: "lec", from: source, limit: 10) == ["Lecture 2", "Lecture 10", "Old lecture"])
        #expect(
            completion.targets(matching: "", from: source, limit: 10) == [
                "Bread", "Lecture 2", "Lecture 10", "Old lecture",
            ])
        #expect(completion.targets(matching: "lec", from: source, limit: 1) == ["Lecture 2"])
        #expect(completion.targets(matching: "zzz", from: source, limit: 10).isEmpty)
        #expect(completion.targets(matching: "", from: source, limit: 0).isEmpty)
    }

    @Test("Two notes of one title are told apart by their folder")
    func sameTitle() {
        let completion = list([note("Physics/Notes.md"), note("Maths/Notes.md")])
        let targets = completion.targets(matching: "no", from: note("Today.md"), limit: 10)
        #expect(Set(targets) == ["Physics/Notes", "Maths/Notes"])
    }

    @Test("With ten thousand notes, each keystroke takes a few milliseconds of the main thread")
    func fast() {
        let notes = (1...10_000).map { note("Folder \($0 % 50)/Lecture notes \($0).md") }
        let completion = list(notes)
        let source = note("Today.md")
        for partial in ["", "l", "le", "lec", "notes 9", "zzz"] {
            let time = HostileInputTests.bestTime { _ = completion.targets(matching: partial, from: source, limit: 20) }
            #expect(time < .milliseconds(50), "\(partial): \(time)")
        }
    }
}
