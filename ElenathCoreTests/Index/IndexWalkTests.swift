import ElenathCore
import Foundation
import Testing

/// What the index walks into (review B, findings 8 and 9).
@Suite("The index's walk")
struct IndexWalkTests {
    @Test("A document package is one file, in attachments and in folders: what is inside it is never indexed")
    func packages() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let uni = try await fixture.space("Uni")
        try fixture.write("<keynote/>", to: "Uni/Attachments/Slides.key/Index.xml")
        try fixture.write("Torque and inertia, inside the package.", to: "Uni/Attachments/Slides.key/Notes.txt")
        try fixture.write("{\\rtf1 inertia}", to: "Uni/Physics/Report.rtfd/TXT.rtf")
        try fixture.write(
            "# Inside\n\nA note inside a package isn't a note.\n", to: "Uni/Physics/Report.rtfd/Inside.md")
        try fixture.write("Torque.\n", to: "Uni/Physics/Lecture 7.md")

        let listing = try await fixture.catalog.listing(of: ItemPath("Physics")!, in: .space(uni.id))
        #expect(listing.folders.isEmpty)
        #expect(listing.files.map(\.path.description) == ["Physics/Report.rtfd"])
        #expect(listing.notes.map(\.path.description) == ["Physics/Lecture 7.md"])
        let attachments = try await fixture.catalog.attachmentFiles(in: ItemPath("Attachments")!, of: .space(uni.id))
        #expect(attachments.map(\.path.description) == ["Attachments/Slides.key"])

        let indexer = fixture.indexer()
        await indexer.refreshAll()
        await indexer.readAllFiles()
        let retrieval = fixture.retrieval()
        let found = try await retrieval.search(SearchQuery(text: "inside"), from: .everywhere).map(\.title)
        #expect(found.isEmpty)
        let byName = try await retrieval.search(SearchQuery(text: "slides"), from: .everywhere).map(\.title)
        #expect(byName == ["Slides.key"])
    }

    @Test("A folder that can't be listed is skipped: the rest of the space is indexed, and what was known of it stays")
    func unlistableFolders() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        _ = try await fixture.space("Uni")
        try fixture.write("Torque in the open.\n", to: "Uni/Lecture 7.md")
        try fixture.write("Inertia behind a lock.\n", to: "Uni/Locked/Lecture 8.md")
        try fixture.write(FakeTextExtractor.picture("A ladder"), to: "Uni/Locked/Attachments/Ladder.png")
        let locks = UnlistableFileSystem(base: fixture.fileSystem)
        let catalog = LibraryCatalog(
            root: fixture.root, safetyDirectory: fixture.safety, fileSystem: locks, timeSource: fixture.clock)
        _ = try await catalog.open()
        let indexer = Indexer(
            catalog: catalog, indexDirectory: fixture.indexDirectory, fileSystem: locks,
            timeZone: { LibraryFixture.timeZone })
        await indexer.refreshAll()
        let retrieval = fixture.retrieval()
        #expect(
            try await retrieval.search(SearchQuery(text: "inertia"), from: .everywhere).map(\.title) == ["Lecture 8"])

        // Then the folder can't be read, and a note is added beside it.
        locks.forbid("Locked")
        locks.forbid("Attachments")
        try fixture.write("Angular momentum.\n", to: "Uni/Lecture 9.md")
        await indexer.refreshAll()
        #expect(
            try await retrieval.search(SearchQuery(text: "angular"), from: .everywhere).map(\.title) == ["Lecture 9"])
        #expect(
            try await retrieval.search(SearchQuery(text: "inertia"), from: .everywhere).map(\.title) == ["Lecture 8"])
        #expect(
            try await retrieval.search(SearchQuery(text: "ladder"), from: .everywhere).map(\.title) == ["Ladder.png"])
    }
}
